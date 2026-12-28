//
// 32X SDRAM front end: the SH-2 side of the 32X's 256 KB SDRAM, on one port of sdram.sv
// (REQ-MEM-03). Plays the role of MiSTer's ddram.sv in the default MiSTer build.
//
// The SH-2 bus controller treats this area as SDRAM. It only honors WAIT on the first beat of a
// read (TRCAS); the other beats of a burst (a 16-byte cache-line fill is 8 beats) follow one per
// SH-2 cycle. A write honors WAIT on its first beat (TRAS); the second beat of a 32-bit write
// follows without looking at WAIT (bank-active mode, patch 0014). sdram.sv takes several cycles to
// open a row, so:
//   - Reads go through a 16-byte line buffer. A miss holds WAIT while the line (8 words) is fetched
//     with one sdram.sv line read, the missed word first and then wrapping, the order of the SH-2's
//     burst. WAIT ends when that word is in: the rest arrive two per clk_sys cycle, faster than the
//     burst uses them. Every beat is served from the buffer, combinationally.
//   - Writes go into a queue, waiting only when it is full (a beat that can have a second one waits
//     for two free entries) or a line is still coming in. Each beat (WE rising, or address/byte
//     enables changing while WE is held) is one entry. A write that hits the line buffer also
//     updates it. The queue drains to SDRAM ahead of line fills, so a fill sees every earlier write.
//     Consecutive entries in the same SDRAM row go out as one stream, a word per clk_sys cycle
//     with a single row activation (patch 0013): one access per word made the SH-2's writes run at
//     less than half of a real 32X's speed (sim/sh2_mem).
// Without this, burst beats after the first returned stale data (full-system sim: the slave SH-2
// read its code as d116d116, e000e000, ... and crashed right after the BIOS handed over).
//
// Address mapping inside the port's SDRAM bank (bank 2; no other port uses it): sdram.sv takes the
// row from word address bits [13:1] and the column from [22:14], so a 32X word address w is placed
// as row = w[17:10], column = w[9:1]. A 16-byte line is then 8 consecutive columns of one row.
//
// All logic runs on clk_sys, the SH-2 bus clock.
//

module s32x_sdram_front
(
	input             clk,
	input             reset,

	// SH-2 side (32X.sv SDR_*)
	input      [17:1] a,
	input      [15:0] d,          // write data
	input             cs,
	input             rd,
	input       [1:0] we,         // byte write enables [1] = upper
	output     [15:0] q,          // read data
	output            wait_o,

	// sdram.sv port
	output reg [24:1] p_addr,
	output reg        p_rd,
	output reg  [1:0] p_wr,
	output reg [15:0] p_din,
	output reg        p_line,       // this read is a line read (8 words into p_dout_line)
	input     [127:0] p_dout_line,  // word 0 in [127:112]
	input       [7:0] p_line_v,     // words of p_dout_line that are in, [0] = word 0
	output reg        p_wseq,       // this write is a stream of words in one row
	output            p_wlast,      // the word on p_addr/p_din/p_wr is the stream's last
	input             p_wnext,      // that word is taken at this clock edge

	output reg        overflow    // sticky: a write was lost (the SH-2 didn't wait on a full queue)
);

function automatic [24:1] sdr_addr(input [17:1] w);
	sdr_addr = {2'b10, w[9:1], 5'b00000, w[17:10]};   // bank 2, column w[9:1], row w[17:10]
endfunction

// Line buffer
reg  [17:4] lb_tag = 0;
reg   [7:0] lb_v = 0;                    // words present
reg  [15:0] lb_data [8];
reg         filling = 0;

wire        r_req = cs & rd;
wire        hit   = (lb_tag == a[17:4]) && lb_v[a[3:1]];
assign      q     = lb_data[a[3:1]];

// Write queue
localparam  QW = 3;
reg  [17:1] wq_a [1<<QW];
reg  [15:0] wq_d [1<<QW];
reg   [1:0] wq_we[1<<QW];
reg  [(1<<QW)-1:0] wq_same = 0;          // entry is in the same SDRAM row as the one before it
reg  [QW-1:0] wq_head = 0, wq_tail = 0;
reg  [QW:0]   wq_count = 0;

wire        w_req = cs & (|we);
reg         w_prev = 0;
reg         w_held = 0;
reg  [18:0] w_key = 0;                   // the last entry's address and byte enables
wire [18:0] w_cur = {a, we};
wire        w_new = w_req && (!w_prev || w_cur != w_key);
// A beat on an even word may be followed by its second half, which can't wait: keep room for it.
wire        w_room = a[1] ? (wq_count != 4'd8) : (wq_count < 4'd7);
wire        w_take = w_new && w_room && !filling;

assign      wait_o = (r_req & ~hit) | (w_new & ~w_take);

// Port driver
localparam PS_IDLE = 2'd0, PS_WRITE = 2'd1, PS_READ = 2'd2;
reg   [1:0] ps = PS_IDLE;

wire        wq_pop  = (ps == PS_WRITE) && p_wnext;
wire [QW-1:0] wq_head1 = wq_head + 1'd1;
wire [QW-1:0] wq_rp    = (ps == PS_WRITE) ? wq_head1 : wq_head;   // next entry to present
// Stable between clk_sys edges, so sdram.sv (sampling in mid cycle) and this module (at p_wnext)
// see the same value. An entry that arrives later starts a new stream.
assign      p_wlast = !(wq_count > 4'd1 && wq_same[wq_head1]);

always @(posedge clk) begin
	if (reset) begin
		lb_v       <= 0;
		filling    <= 0;
		wq_head    <= 0;
		wq_tail    <= 0;
		wq_count   <= 0;
		w_prev     <= 0;
		w_held     <= 0;
		ps         <= PS_IDLE;
		p_rd       <= 0;
		p_wr       <= 0;
		p_line     <= 0;
		p_wseq     <= 0;
		overflow   <= 0;
	end
	else begin
		// Capture writes. A beat that has to wait keeps w_new set (its key isn't recorded).
		if (!w_new || w_take) w_prev <= w_req;
		w_held <= w_new & ~w_take;
		if (w_held && !w_req) overflow <= 1;               // a held beat went away untaken
		if (w_take) begin
			w_key <= w_cur;
			wq_a[wq_tail]    <= a;
			wq_d[wq_tail]    <= d;
			wq_we[wq_tail]   <= we;
			wq_same[wq_tail] <= (a[17:10] == w_key[18:11]);
			wq_tail          <= wq_tail + 1'd1;
			if (lb_tag == a[17:4]) begin
				if (we[1]) lb_data[a[3:1]][15:8] <= d[15:8];
				if (we[0]) lb_data[a[3:1]][7:0]  <= d[7:0];
			end
		end
		wq_count <= wq_count + w_take - wq_pop;

		// One SDRAM access at a time: queued writes first, then a line fill
		case (ps)
			PS_IDLE:
				if (wq_count != 0) begin
					p_addr <= sdr_addr(wq_a[wq_rp]);
					p_din  <= wq_d[wq_rp];
					p_wr   <= wq_we[wq_rp];
					p_wseq <= 1;
					p_line <= 0;
					ps     <= PS_WRITE;
				end
				else if (r_req && !hit) begin
					p_addr  <= sdr_addr(a);
					p_rd    <= 1;
					p_wseq  <= 0;
					p_line  <= 1;
					lb_tag  <= a[17:4];
					lb_v    <= 0;
					filling <= 1;
					ps      <= PS_READ;
				end
			PS_WRITE:
				if (p_wnext) begin
					wq_head <= wq_head1;
					p_addr  <= sdr_addr(wq_a[wq_rp]);
					p_din   <= wq_d[wq_rp];
					p_wr    <= p_wlast ? 2'b00 : wq_we[wq_rp];
					if (p_wlast) ps <= PS_IDLE;
				end
			PS_READ: begin
				// p_line_v is already clear of the previous line: sdram.sv clears it one clk_sys
				// cycle after p_rd goes low, before this state can be entered again
				for (int i = 0; i < 8; i++)
					if (p_line_v[i] && !lb_v[i]) lb_data[i] <= p_dout_line[127 - 16*i -: 16];
				lb_v <= p_line_v;
				if (&p_line_v) begin
					p_rd    <= 0;
					filling <= 0;
					ps      <= PS_IDLE;
				end
			end
			default: ps <= PS_IDLE;
		endcase
	end
end

endmodule
