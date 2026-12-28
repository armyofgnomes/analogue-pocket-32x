// SH-2 memory speed against a real 32X (REQ-S32X-08): the upstream 32X (both SH-2s, interface, VDP)
// with our memory controllers runs the memory loops of the 32xspd benchmark (make_prog.py) and
// prints SH-2 cycles per 16-byte loop next to the real console's, which come from a photo of 32xspd
// on hardware (jsgroth/jgenesis issue #493): cycles = 23.01 MHz * 16 bytes / measured rate.
// Takes about 35 s:
//   VLOG_DEFS="-suppress 2244,2388" sim/run.sh sh2_mem
//   with VSIM_ARGS="-suppress 7063,7061,10000,2685,2718,3015 -voptargs=+initreg+0 [+ideal_sdram]"
// SH2_SLAVE=read|write|mix (environment) has the slave use the SDRAM at the same time; the real 32X's
// figures are for an idle slave.
// PASS only means every loop ran; the speeds are for reading, not checked.
// No 68K or Genesis: the adapter control register is forced, the 68K bus is idle.
`timescale 1ns/1ps

module tb_sh2_mem;

localparam real T_SYS = 18.624;
localparam real T_SH2 = T_SYS * 7.0 / 3.0;
localparam int  N = 256;                      // loops per test, as in make_prog.py

reg clk_sys = 0, clk_ram = 0;
always #(T_SYS/2) clk_sys = ~clk_sys;
always #(T_SYS/4) clk_ram = ~clk_ram;
reg rst_n = 0, init = 1;
int marks = 0;                                 // test start/end marks seen

// Genesis side: VCLK every 7 MCLK and H40 video timing (as in sim/vdp)
int hc = 0, vc = 0;
reg vclk = 0, EDCLK = 0, HSYNC_N = 1, VSYNC_N = 1;
always @(posedge clk_sys) begin
	static int vdiv = 0, ed = 0;
	vdiv <= (vdiv == 6) ? 0 : vdiv + 1;
	vclk <= (vdiv == 6);
	hc <= (hc == 3419) ? 0 : hc + 1;
	if (hc == 3419) vc <= (vc == 261) ? 0 : vc + 1;
	HSYNC_N <= !(hc < 320);
	VSYNC_N <= !(vc >= 232 && vc < 235);
	ed <= (ed == 3) ? 0 : ed + 1;
	EDCLK <= ed < 2;
end

// Mid clk_ram edge in the clk_sys cycle, as in s32x_system.sv
reg sys_tog = 0, tog_n = 0, tog_p = 0, ram_mid = 0;
always @(posedge clk_sys) sys_tog <= ~sys_tog;
always @(negedge clk_ram) tog_n <= sys_tog;
always @(posedge clk_ram) tog_p <= tog_n;
always @(posedge clk_ram) ram_mid <= ~(tog_n ^ tog_p);

reg         bios_we = 0;
reg  [12:1] bios_a = 0;
reg  [15:0] bios_d = 0;
wire [23:1] CA;
wire        CCE0_N, CCAS0_N;
wire [17:1] SDR_A;
wire [15:0] SDR_DI, SDR_DO;
wire        SDR_CS, SDR_RD, SDR_WAIT;
wire  [1:0] SDR_WE;
wire [15:0] FB0_A, FB0_DI, FB0_DO, FB1_A, FB1_DI, FB1_DO;
wire  [1:0] FB0_WE, FB1_WE;
wire        FB0_RD, FB1_RD, FB_FS;
wire [24:1] p_addr; wire p_rd, p_line; wire [1:0] p_wr; wire [15:0] p_din; wire [127:0] line;
wire [7:0] line_v; wire wseq, wlast, wnext;
wire [15:0] rom_q;
wire        busy0, busy1, overflow;

S32X #(.USE_ROM_WAIT(1), .USE_ASYNC_FB(1)) s32x (
	.CLK(clk_sys), .RST_N(rst_n), .BIOS_WE(bios_we), .BIOS_A(bios_a), .BIOS_D(bios_d), .ADEN(),
	.VCLK(vclk), .VA(23'd0), .VDI(16'd0), .VDO(), .AS_N(1'b1), .DTACK_N(), .LWR_N(1'b1), .UWR_N(1'b1),
	.CE0_N(1'b1), .CAS0_N(1'b1), .CAS2_N(1'b1), .ASEL_N(1'b1), .VRES_N(1'b1), .MRES_N(1'b1), .CART_N(1'b0),
	.EDCLK(EDCLK), .VSYNC_N(VSYNC_N), .HSYNC_N(HSYNC_N), .YS_N(1'b1), .PAL(1'b0),
	.CA(CA), .CDI(rom_q), .CDO(), .CASEL_N(), .CLWR_N(), .CUWR_N(), .CCE0_N(CCE0_N), .CCAS0_N(CCAS0_N), .CCAS2_N(),
	.ROM_WAIT(busy1),
	.SDR_A(SDR_A), .SDR_DI(SDR_DI), .SDR_DO(SDR_DO), .SDR_CS(SDR_CS), .SDR_WE(SDR_WE), .SDR_RD(SDR_RD), .SDR_WAIT(SDR_WAIT),
	.FB0_A(FB0_A), .FB0_DI(FB0_DI), .FB0_DO(FB0_DO), .FB0_WE(FB0_WE), .FB0_RD(FB0_RD),
	.FB1_A(FB1_A), .FB1_DI(FB1_DI), .FB1_DO(FB1_DO), .FB1_WE(FB1_WE), .FB1_RD(FB1_RD), .FB_FS(FB_FS),
	.DOT_CE(), .R(), .G(), .B(), .HS_N(), .VS_N(), .YSO_N(), .HBL(), .PWM_L(), .PWM_R(), .DBG_CA()
);

// +ideal_sdram: the 32X SDRAM as a zero-wait RAM, which leaves only the SH-2 bus controller's own
// cycles: the difference to a normal run is what our SDRAM path costs.
bit ideal;
initial ideal = $test$plusargs("ideal_sdram");
wire [15:0] front_q;
wire        front_wait;
reg  [15:0] ideal_mem [0:131071];
initial for (int i = 0; i < 131072; i++) ideal_mem[i] = 0;
always @(posedge clk_sys) begin
	if (SDR_CS && SDR_WE[1]) ideal_mem[SDR_A][15:8] <= SDR_DO[15:8];
	if (SDR_CS && SDR_WE[0]) ideal_mem[SDR_A][7:0]  <= SDR_DO[7:0];
end
assign SDR_DI   = ideal ? ideal_mem[SDR_A] : front_q;
assign SDR_WAIT = ideal ? 1'b0 : front_wait;

s32x_sdram_front front (
	.clk(clk_sys), .reset(~rst_n), .a(SDR_A), .d(SDR_DO), .cs(SDR_CS), .rd(SDR_RD), .we(SDR_WE),
	.q(front_q), .wait_o(front_wait),
	.p_addr(p_addr), .p_rd(p_rd), .p_wr(p_wr), .p_din(p_din), .p_line(p_line), .p_dout_line(line), .p_line_v(line_v),
	.p_wseq(wseq), .p_wlast(wlast), .p_wnext(wnext),
	.overflow(overflow)
);

wire [15:0] SDRAM_DQ; wire [12:0] SDRAM_A; wire [1:0] SDRAM_BA;
wire SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS, SDRAM_CLK, SDRAM_CKE;
sdram sdram (
	.SDRAM_DQ(SDRAM_DQ), .SDRAM_A(SDRAM_A), .SDRAM_DQML(SDRAM_DQML), .SDRAM_DQMH(SDRAM_DQMH),
	.SDRAM_BA(SDRAM_BA), .SDRAM_nCS(), .SDRAM_nWE(SDRAM_nWE), .SDRAM_nRAS(SDRAM_nRAS),
	.SDRAM_nCAS(SDRAM_nCAS), .SDRAM_CLK(SDRAM_CLK), .SDRAM_CKE(SDRAM_CKE),
	.init(init), .clk(clk_ram), .mid(ram_mid),
	.addr0(p_addr), .rd0(p_rd), .wr0(p_wr), .din0(p_din), .dout0(), .busy0(busy0), .line0(p_line), .dout0_line(line),
	.line_v0(line_v), .wseq0(wseq), .wlast0(wlast), .wnext0(wnext),
	.addr1({1'b0, CA}), .rd1(~CCE0_N & ~CCAS0_N), .wr1(2'b00), .din1(16'd0), .dout1(rom_q), .busy1(busy1),
	.addr2(24'd0), .rd2(1'b0), .wr2(2'b00), .din2(16'd0), .dout2(), .busy2(),
	.addr3(24'd0), .rd3(1'b0), .wr3(2'b00), .din3(16'd0), .dout3(), .busy3()
);
sdram_model chip (
	.clk(SDRAM_CLK), .cke(SDRAM_CKE), .a(SDRAM_A), .ba(SDRAM_BA), .dq(SDRAM_DQ),
	.dqm({SDRAM_DQMH, SDRAM_DQML}), .ras_n(SDRAM_nRAS), .cas_n(SDRAM_nCAS), .we_n(SDRAM_nWE)
);

wire [16:0] SRAM_A; wire [15:0] SRAM_DQ; wire SRAM_OE_N, SRAM_WE_N, SRAM_UB_N, SRAM_LB_N;
fb_sram fb_sram (
	.clk_ram(clk_ram), .reset(init),
	.FB0_A(FB0_A), .FB0_DO(FB0_DO), .FB0_WE(FB0_WE), .FB0_RD(FB0_RD), .FB0_DI(FB0_DI),
	.FB1_A(FB1_A), .FB1_DO(FB1_DO), .FB1_WE(FB1_WE), .FB1_RD(FB1_RD), .FB1_DI(FB1_DI),
	.FB_FS(FB_FS), .sys_tog(sys_tog), .cfg_rd(4'd4), .cfg_we(4'd2), .cfg_half(1'b0),
	.sram_a(SRAM_A), .sram_dq(SRAM_DQ), .sram_oe_n(SRAM_OE_N), .sram_we_n(SRAM_WE_N),
	.sram_ub_n(SRAM_UB_N), .sram_lb_n(SRAM_LB_N)
);
assign SRAM_DQ = SRAM_OE_N ? 16'hZZZZ : 16'h0000;

reg [15:0] prog [0:1535];
initial begin
	$readmemh("prog.hex", prog);
	repeat (20) @(posedge clk_sys);
	init = 0;
	for (int i = 0; i < 1536; i++) begin
		@(posedge clk_sys); bios_a <= 12'(i); bios_d <= prog[i]; bios_we <= 1;
	end
	@(posedge clk_sys); bios_we <= 0;
	#50us;                                     // SDRAM initialization
	rst_n = 1;
	repeat (100) @(posedge clk_sys);
	force s32x.s32x_if.ADCR = 16'h8083;        // FM, REN, RES, ADEN
	forever begin                              // watchdog: every test must finish within 10 ms
		static int seen = -1;
		#(10ms);
		if (seen == marks) begin
			$display("FAIL: stuck after %0d marks: PC=%08h A=%07h BS_N=%b CS0-3_N=%b%b%b%b RD_N=%b WAIT_N=%b (SDRAM %b) BREQ_N=%b BACK_N=%b RES_N=%b",
			         marks, s32x.MSH.core.PC, s32x.SHA, s32x.SHBS_N, s32x.SHCS0M_N, s32x.SHCS1_N, s32x.SHCS2_N, s32x.SHCS3_N,
			         s32x.SHRD_N, s32x.SHWAIT_N, SDR_WAIT, s32x.SHBREQ_N, s32x.SHBACK_N, s32x.SHRES_N);
			$finish;
		end
		seen = marks;
	end
end

string  name [1:11] = '{"cached read", "SDRAM read", "ROM read", "sparse SDRAM read", "sparse ROM read",
                        "sparse SDRAM uncached", "sparse ROM uncached", "SDRAM write", "VRAM write",
                        "SDRAM-VRAM copy", "ROM-VRAM copy"};
real    kbs  [1:11] = '{31840, 16304, 4704, 6992, 1328, 7008, 4800, 26608, 8752, 7728, 3552};
realtime t0;
int     s_cyc = 0, s0;                         // slave's SDRAM bus cycles (32-bit writes and line reads)
reg     bs_d = 1;
always @(posedge clk_sys) begin
	bs_d <= s32x.SHBS_N;
	if (bs_d && !s32x.SHBS_N && !s32x.SHBACK_N && !s32x.SHCS3_N && (s32x.SHRD_WR_N || !s32x.SHA[1])) s_cyc++;
	if (bs_d && !s32x.SHBS_N && s32x.SHBACK_N && !s32x.SHCS0M_N && !s32x.SHRD_WR_N && {s32x.SHA[15:1], 1'b0} == 16'h4028) begin
		automatic bit [7:0] m = s32x.SHDO[7:0];
		marks++;
		if (m == 8'h7F) begin
			if (overflow && !ideal) $display("FAIL: SDRAM write queue overflow");
			else $display("PASS");
			$finish;
		end
		else if (m >= 1 && m <= 11) begin t0 = $realtime; s0 = s_cyc; end
		else if (m >= 8'h41 && m <= 8'h4B) begin
			automatic int  i = m - 8'h40;
			automatic real c = ($realtime - t0) / T_SH2 / N, h = 23.01e6 * 16 / 1024 / kbs[i];
			$display("%-22s core %6.1f   real 32X %6.1f cycles/loop   speed %4.0f%%   slave SDRAM accesses/loop %0.1f", name[i], c, h, 100.0 * h / c, 1.0 * (s_cyc - s0) / N);
		end
	end
end
endmodule
