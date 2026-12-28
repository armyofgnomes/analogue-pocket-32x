# Architecture notes

Background on what we're emulating, what the Pocket gives us, and how the two map together.
Numbers marked **(verify)** come from memory or secondary sources. Confirm them against a
datasheet or a fit report before relying on them.

## 1. What a 32X system is

A playable 32X core is really **Genesis + 32X**. The 32X plugs into the Genesis
cartridge slot, uses the Genesis 68000 as a co-processor, and mixes its video over the
Genesis VDP output.

### Genesis / Mega Drive base

| Block | Detail |
|---|---|
| Master clock (MCLK) | 53.693175 MHz NTSC, 53.203424 MHz PAL |
| Main CPU | Motorola 68000 @ MCLK/7 (about 7.67 MHz), 64 KB work RAM |
| Sound CPU | Zilog Z80 @ MCLK/15 (about 3.58 MHz), 8 KB RAM |
| VDP | Yamaha/Sega 315-5313: 64 KB VRAM, 64×9-bit CRAM, 40×10-bit VSRAM, H32 (256 px) / H40 (320 px) modes, 224/240 lines |
| Audio | YM2612 FM + SN76489 PSG (inside the VDP) |
| I/O | 2 controller ports (3/6-button pads), region/version register, TMSS |

### 32X add-on

| Block | Detail |
|---|---|
| CPUs | 2× Hitachi SH-2 (SH7604), master + slave, @ MCLK×3/7 (about 23.01 MHz NTSC). Each has a 4 KB cache, DMA controller, divider, FRT, WDT, SCI, interrupt controller |
| SDRAM | 256 KB, shared by both SH-2s |
| Framebuffer | 2× 128 KB (double-buffered, swapped by the VDP), plus overwrite image window |
| 32X VDP | 320×224/240. Modes: packed pixel (8 bpp via palette), direct color (15 bpp), run-length. 256-entry ×16-bit palette (CRAM). Priority bit for compositing with the Genesis VDP |
| Audio | 2-channel PWM, mixed with Genesis audio |
| Boot ROMs | 68K-side 32X BIOS (256 B), master SH-2 BIOS (2 KB), slave SH-2 BIOS (1 KB). Copyrighted, so the user supplies them |
| 68K interface | Adapter control registers, communication ports, 68K↔SH-2 FIFO (DREQ), ROM banking (68K sees cart through 0x880000/0x900000 windows), SH-2s see cart at 0x02000000 |
| Cartridge | 32X ROMs up to 4 MB. Some carry battery SRAM or EEPROM |

## 2. What the Pocket provides

| Resource | Pocket (Cyclone V **5CEBA4F23C8**) | MiSTer DE10-Nano (5CSEBA6) for comparison |
|---|---|---|
| Logic | 18,480 ALMs (~49K LE) | ~41,910 ALMs (~110K LE) |
| Block RAM | 308× M10K = 3,153,920 bits (~385 KB) | ~5,570 Kbit (~680 KB) |
| DSP | 66 blocks | 112 blocks |
| External RAM | 64 MB SDRAM, 16-bit (`dram_*`)<br>2× 16 MB PSRAM / CellularRAM, 16-bit (`cram0_*`, `cram1_*`) **(verify sizes)**<br>256 KB async SRAM, 16-bit (`sram_*`, 17 addr bits) | 32/64/128 MB SDRAM add-on + 1 GB DDR3 via HPS |
| Clock in | 74.25 MHz (`clk_74a`, `clk_74b`) | 50 MHz |
| Video out | 24-bit RGB + DE/HS/VS to Analogue's scaler, fixed scaler modes defined in `video.json` | HDMI scaler |
| Audio out | I2S DAC, 48 kHz (`audio_mclk`/`audio_lrck`/`audio_dac`) | |
| Host | APF bridge (SPI-derived, `clk_74a` domain) for file loading, saves, settings, controllers | HPS/ARM |

The template's `core_top.v` already has every one of these ports and ties them off.

## 3. Starting point: which upstream code to build on

There's **no existing Pocket 32X core** as of 2026-09. Useful upstream code:

| Project | Why it matters |
|---|---|
| **MiSTer-devel/S32X_MiSTer** (srg320) | Full, working Genesis + 32X, including an SH7604 implementation (`rtl/SH/SH7604`), the 32X interface/VDP/PWM (`rtl/32X`), fx68k, and its own Genesis (`rtl/GEN`). **The primary base.** |
| srg320/SH | Standalone SH-2 core repo (also used in the Saturn core). Newer fixes may land here first |
| sockitfpga/S32X_Sockit | Port of S32X_MiSTer to a different Cyclone V board. Shows which MiSTer-framework dependencies have to be cut |
| opengateware/openFPGA-Genesis (ericlewis) | Working Pocket Genesis core. Reference for APF glue: data slots, H32/H40 video, audio, input, saves |
| neutralinsomniac/openfpga-megacd | Pocket Genesis + Mega CD. Proves a *bigger* Sega add-on fits and runs on Pocket; good reference for memory-controller sharing |

**Recommendation:** port S32X_MiSTer's system logic (Genesis + 32X, which are already
timing-matched to each other), and borrow the Pocket-side plumbing patterns from
openFPGA-Genesis and openfpga-megacd. Decision tracked as REQ-ARCH-01.

**Decision (REQ-ARCH-01, 2026-09-28): port S32X_MiSTer.** The owner approved it after the M0 fit
results (§4). Rationale:
- Genesis and 32X in S32X_MiSTer are already timing-matched to each other. Grafting a 32X onto
  openFPGA-Genesis would mean re-deriving that bus timing by hand.
- The fit experiment shows the S32X_MiSTer system logic fits the Pocket at 85 % ALMs after
  accuracy-neutral or audio-only trims, with timing met (+1.3 ns).
- Its Genesis VDP keeps a single VRAM copy, so block RAM stays at ~41 %. openFPGA-Genesis uses
  97 % of M10K, which would leave no room for 32X caches, palette and FIFOs.
- openFPGA-Genesis and openfpga-megacd remain the reference for the APF plumbing (loaders,
  bridge, I2S, video modes), which we reimplement or borrow around S32X_MiSTer's `gen`.

**Licensing (checked 2026-09-28, reviewed 2026-10-02):** S32X_MiSTer has **no top-level
LICENSE**. fx68k, jt12/jt89 and `sdram.sv` are GPL-3.0-or-later; `gen.sv`/`gen_io.sv`,
multitap/Team Player and T80 are BSD-style (their notices must accompany the bitstream); the
audio filters are MIT; `cofi.sv`/`cheatcodes.sv`/`EEPROM_STM95.sv` (Kitrinx) carry no license;
the BIOS ROM, FIFO and palette wrappers are Altera megafunctions; and the SH-2 and 32X sources
have no license header (srg320's standalone SH repo has none either). `NOTICE.txt` lists them
all and ships in the release's core folder. Decision: this repo is **GPL-3.0** (REQ-LEGAL-01), and S32X_MiSTer is included
as a **git submodule with build-time patches** rather than copied in, so we don't redistribute
code without a stated license (REQ-LEGAL-02). A distributed bitstream still contains all of it,
which is something to weigh before any public release (the BIOS, by contrast, is no longer in the
bitstream: REQ-APF-03b).

## 4. The central problem: memory and logic budget

How the MiSTer 32X core uses memory, from `S32X.sv`:

- **Cart ROM + cart SRAM:** SDRAM.
- **32X SDRAM (256 KB):** DDR3 by default, SDRAM optionally.
- **32X framebuffers (2×128 KB):** **block RAM** (`spram` instances), or a second SDRAM
  board with `DUAL_SDRAM`.
- **BIOS ROMs:** baked into the bitstream as `mdbios.mif` / `shbios.mif`. We did the same at
  first (from gitignored local files); since v0.4.0 the core loads them from the SD card through
  data slots instead (REQ-APF-03b), so the bitstream carries no BIOS.

On the Pocket, the framebuffers alone (2 Mbit) would use two-thirds of all block RAM, before
Genesis VRAM (512 Kbit), 68K RAM (512 Kbit), caches and line buffers. So **the framebuffers
must move to external memory**, and the 32X SDRAM has to go somewhere other than DDR3.

### Memory map (REQ-ARCH-02, decided 2026-09-28)

| Contents | Size | Home | Controller / port |
|---|---|---|---|
| Cart ROM | ≤ 4 MB (32 MB addressable) | SDRAM 0x0000000– | upstream `sdram.sv` port 1 (68K or 32X cart side), port 3 loader writes |
| 32X SDRAM | 256 KB | SDRAM bank 2 | `sdram.sv` port 0 through `s32x_sdram_front.sv` (line buffer for burst reads, write queue; line reads by patch 0008, write streams by patch 0013) |
| Cart save RAM + EEPROM | ≤ 32 KB (64 KB file) | BRAM (`s32x_save_ram.sv`) | Dual-clock: console on port A, APF save slot on port B (REQ-SAVE-01). Was planned for SDRAM port 2 |
| 32X framebuffers | 2 × 128 KB | **Async SRAM**: FB0 at words 0x00000–0x0FFFF, FB1 at 0x10000–0x1FFFF | `fb_sram.sv` (new, M3) |
| Genesis VRAM, 68K/Z80 RAM, CRAM, VSRAM | ~136 KB | BRAM | upstream, as today |
| 32X BIOS, SH-2 caches, palette, FIFOs | small | BRAM / MLAB | BIOS loaded from the SD card (data slots, patch 0011) |
| PSRAM (2 × 16 MB) | | unused | spare, e.g. fallback for 32X SDRAM if SDRAM bandwidth is short |

**Framebuffer bandwidth.** The 32X VDP (`VDP.sv`) has no wait input on its FB ports, so the
controller must meet fixed deadlines. From the VDP source, all in MCLK (53.69 MHz) cycles:

| Access | Rate | Deadline |
|---|---|---|
| Display read (front buffer) | ≤ 1 word per dot: every 8 cycles in H40, every 10 in H32 | The address is registered at a dot enable and the data is used at the next one, so **≥ 8 cycles** |
| SH-2 FIFO write (back buffer) | ≤ 1 per 6 cycles | `FB_WR` holds address and data for **6 cycles** |
| SH-2 read (back buffer) | occasional | `FB_RD` held, data taken after **7 cycles** |
| Auto-fill write (back buffer) | 1 word per 3 SH-2 clock enables (~7 cycles) | WE held for the whole ~7-cycle step in `USE_ASYNC_FB` mode |

Worst case is one display read plus one draw access per ~6–8 cycles, under half of one
16-bit async SRAM at 37 ns per access (4 × 107 MHz cycles). `fb_sram.sv` arbitrates both
framebuffers onto the one SRAM: a display read is issued when the display address changes, a
draw access when requested, with worst-case latency ≈ 2 accesses ≈ 4 MCLK plus sync. This must
be proven in simulation against the deadlines above (REQ-MEM-02) before hardware.

**Simulation result (2026-09-28, `sim/fb_sram`):** 2 M MCLK cycles per seed, cycle-accurate VDP
traffic (display reads in H32/H40, 6-cycle FIFO writes, SH-2 reads, held-WE fill, frequent buffer
swaps, relaxed and saturated phases), 10 ns SRAM model with write-timing and contention checks.
All reads and writes meet their deadlines on every seed tried. Worst measured latency: SH-2 read
**2.75 MCLK** (deadline 6), display **4.75** (deadline 8). Still passes with every deadline
tightened by 3 MCLK. The draw buffer comes from the VDP's `FS` bit (patch 0004). A heuristic
that inferred it from the RD levels hit 5.75/6 in simulation right after a buffer swap.

**Hardware result (2026-09-28, memtest sweeps, see `docs/test-log.md`):** the Pocket's SRAM needs
**more than 28 ns for reads**. 32.6 ns works and production uses 37.2 ns (4 clk_ram cycles),
so there's at least 4.6 ns of margin. Writes work with an 18.6 ns WE pulse (production), not
with 9.3 ns. With registers in the I/O cells and event-driven arbitration, the production timing meets the VDP deadlines on hardware with a 6-cycle hold
and with a 5-cycle hold (one cycle tighter than the VDP). Simulation at 37 ns reads: worst SH-2
read 3.75/6 MCLK, display 5.75/8. 5-cycle (46.6 ns) reads would not meet the display deadline
without further work (e.g. display prefetch).

The upstream core is used with `USE_ASYNC_FB=1`, which keeps display RD permanently asserted and
fill WE held for the whole step, so the controller never has to catch single-cycle strobes.

**Differential simulation (2026-09-29, `sim/vdp`):** two copies of the upstream VDP get the same
SH-2 bus traffic and Genesis sync: MiSTer's configuration (`USE_ASYNC_FB=0`, 1-cycle block-RAM
framebuffers) as the reference, ours (`USE_ASYNC_FB=1`, `fb_sram.sv`, 35 ns SRAM model) as the
device under test. Every pixel, bus read and write must match. It found three problems that
`sim/fb_sram` (which models the VDP rather than running it) could not:
- Draw writes took priority over the display read and could abort it. During an auto-fill's
  back-to-back writes, the display read then landed after its dot, giving about one wrong dot
  per few frames. The arbitration is now SH-2 read, then display read, then writes, and only
  an SH-2 read may abort a display read.
- When the SH-2 starts an auto-fill while FIFO pixel writes are still draining, the fill takes
  over the VDP's draw address mux. With block RAM the write has already landed in its first
  cycle; with SRAM it was cut short. Upstream also drops FIFO entries that drain during a fill.
  Patch 0006 starts the fill only after the FIFO is idle and keeps the FIFO from draining during
  a fill.
- `FEN` didn't cover the cycles between the `AFDR` write and the fill starting, so software
  polling `FEN` could reprogram a fill that hadn't run yet. Patch 0006 includes the pending fill
  in `FEN`, as on real hardware.

With these fixes, 30 frames of random traffic in every bitmap mode (H40, several seeds)
match exactly. The same build also moved `fb_sram`'s request sampling to the clk_ram edge in mid clk_sys
cycle only (the edge coinciding with the clk_sys edge re-sampled old values under a zero-margin
hold check, which failed by 5 ps in the fast corner). `sim/fb_sram` worst latencies are now
SH-2 read 4.25/6 MCLK and display 6.25/8. Patch 0007 does the same for `sdram.sv`'s four request
ports, whose clk_sys → clk_ram hold failed by 0.36 ns in one placement. The earlier 3.75/5.75 figures came from the bench
driving requests at the clock edge, which let the coincident edge see them too early.

### Logic budget

The Pocket has **roughly 44% of the ALMs** of the MiSTer target. The Genesis alone fits on the
Pocket comfortably, and Genesis + Mega CD also fits. Two SH-2s plus the 32X VDP is the unknown.
**The first engineering task is a synthesis-only experiment** (REQ-ARCH-03): compile the
S32X_MiSTer system logic (no MiSTer `sys/` framework) targeting 5CEBA4F23C8 and read the
resource report. If it doesn't fit, options include:

- Trim MiSTer-only features (cheats, COFI, extra video filters, dual-SDRAM paths).
- Share one divider/multiplier between SH-2s, or trim rarely used SH-2 peripherals (SCI,
  UBC, WDT) where no commercial game needs them. (Later found: games use all three, the UBC
  registers as scratch RAM; see REQ-S32X-06. None can be trimmed.)
- Convert register-heavy structures to MLAB/M10K.
- As a last resort, time-multiplex a single SH-2 datapath between master and slave. This is
  high risk for accuracy.

### Fit experiment results (REQ-ARCH-03, 2026-09-28)

Setup: `experiments/fit_s32x/` (`run.sh` fetches S32X_MiSTer at `b438679` and compiles).
The wrapper instantiates `gen` + `S32X` + `CART` as wired in upstream `S32X.sv`, with every
memory bus (cart ROM/SRAM, 32X SDRAM, both framebuffers) on virtual pins, so the
framebuffers aren't in BRAM. Mouse, lightgun, multitap pads 3–5, Game Genie and VDP debug
layers are tied off. Upstream's optimization settings, Quartus 25.1std, 5CEBA4F23C8.

| Resource | Used | Pocket total | % |
|---|---|---|---|
| ALMs needed | 17,377 | 18,480 | **94 %** (fitter reports packing difficulty "High") |
| Registers | 19,410 | | |
| Block RAM | 1,278,832 bits / 171 M10K | 3,153,920 bits / 308 | 41 % / 56 % |
| DSP | 23 | 66 | 35 % |
| Timing @ 53.693 MHz | Met in all corners. Fmax 57.9 MHz, worst setup slack +1.000 ns (slow 0 °C), worst hold +0.101 ns | | |

ALMs by block:

| Block | ALMs | Notes |
|---|---|---|
| SH-2 master (`SH7604:MSH`) | 4,611 | core 1,739 · cache 681 · DIVU 458 · MULT 367 · DMAC 365 · BSC 312 · INTC 145 · UBC 122 · SCI 109 · FRT 91 · WDT 46 |
| SH-2 slave (`SH7604:SSH`) | 4,658 | same breakdown |
| 32X interface (`S32X_IF`) | 634 | |
| 32X VDP | 259 | framebuffers external |
| **32X total** | **10,187** | |
| 68000 (`fx68k`) | 1,881 | |
| YM2612 (`jt12`) | 1,221 | |
| Genesis VDP | 1,209 | |
| Z80 (`T80`) | 954 | |
| Audio mixer/upsampler (`jt12_genmix`) + FM low-pass filters | 675 | |
| Bus arbiter, I/O, PSG, other | ~744 | |
| **Genesis total** | **6,684** | |
| Cart mapper | 222 | |
| Top-level glue + JTAG hub | ~283 | JTAG hub (58) comes from `ENABLE_RUNTIME_MOD` in upstream `bram.vhd`, a MiSTer debug aid |

**Verdict:** the system logic alone fits, but at 94 % it leaves no room for the Pocket side, so
REQ-ARCH-04 is required. Block RAM (41 %) includes 68K RAM, Z80 RAM and VRAM, which are all
on-chip. Cart save RAM (512 Kbit) could also go on-chip (→ ~58 %).

**Pocket-side cost, measured:** openFPGA-Genesis (`0032b2c`) compiled with 25.1std uses 12,375
ALMs in total, of which its Genesis `system` is 11,088. That makes its Pocket plumbing ~1,290
ALMs: bridge command handler 179, ROM/save loaders + unloader 302, lightgun 192, controller
I/O + bridge peripheral 187, I2S 71, single-port SDRAM 56, JTAG hub/cofi/glue ~300. Our core
needs a multi-port SDRAM controller and an SRAM framebuffer controller and can drop the
lightgun, so the planning figure is **~1,300–1,700 ALMs**.

### Reduction experiments (REQ-ARCH-04, 2026-09-28)

Each variant lives in `experiments/fit_s32x/variants/` and is measured against the baseline
(which reproduces exactly: 17,377). Run with e.g.
`experiments/fit_s32x/run.sh area_aggressive+no_debug`.

| Variant | What it does | ALMs | Δ | Setup slack | Decision |
|---|---|---|---|---|---|
| `area_aggressive` | `OPTIMIZATION_MODE "AGGRESSIVE AREA"`, technique AREA, no register duplication | 16,696 | −681 | +1.405 | **Keep** (timing *improved*) |
| `no_genmix` | Replace `jt12_genmix` PSG/FM resampler with a plain registered sum at the same levels | 16,724 | −653 | +0.803 | **Keep**: audio-quality trade-off, verify by ear |
| `no_debug` | SH-2 UBC disabled (`UBC_DISABLE`), no In-System Memory Content Editor hub | 17,162 | −215 | +1.706 | Kept at first; **UBC part reverted 2026-09-30**: After Burner uses the UBC's BARA register as scratch RAM (its PWM sample index), so disabling it silenced its PWM sounds |
| `audio_lite` | Genesis low-pass filters bypassed (`LPF_MODE=11`), no hi-fi PCM interpolation. Also saves 10 DSP | 17,203 | −174 | +1.199 | **Keep**: audio-quality trade-off |
| `area_balanced` | `OPTIMIZATION_MODE BALANCED` | 17,347 | −30 | +1.063 | Drop |
| `no_wdt` | SH-2 watchdog disabled | 17,361 | −16 | +1.489 | Drop: no saving, accuracy risk |
| **Combined keepers** | `area_aggressive+no_debug+audio_lite+no_genmix` | **15,631 (85 %)** | **−1,746** | **+1.324** | Current best |
| Same without `area_aggressive` | | 16,531 | −846 | +1.770 | (area setting is worth ~900 on the trimmed design) |
| + `jt12_shreg` | YM2612 shift registers without parallel reset → RAM | 15,536 | −95 more | +1.010 | Drop: small gain, small reset-behavior risk |
| + `shreg_always` | Force all shift registers to RAM | 15,764 | +133 | +0.708 | Drop |

Looked at and not pursued: moving SH-2 MULT/DIVU into DSP (the 32×32 multiplies are already
DSP, and the divider is a 1-bit/cycle iterative design; sharing its two 65-bit adders might save
~100 ALMs per CPU). SCI stays, because the 32X wires master↔slave SCI together and games can
use it.

**Where this leaves the budget:** 15,631 (system) + ~1,300–1,700 (Pocket side) ≈
**16,900–17,300 ALMs, 92–94 %**. That's a fit, but ~300–700 ALMs short of the ~10 % headroom
target. Remaining candidates, roughly in order of risk:
1. Fitter seed sweep: ±1–2 % variance is typical at this utilization.
2. Share DIVU adders (~200 for both CPUs). SH-2 cache tag RAMs from MLAB/registers into M10K
   (~100–150 per CPU).
3. Keep the Pocket side lean: no lightgun, one shared dcfifo-based loader.
4. Genesis VDP register usage (1,869 registers, the biggest register block) deserves a look.
5. Only then anything that touches CPU accuracy.

**Actual full build (M4, 2026-09-28):** the complete core (Genesis + 32X + Pocket side + fb_sram)
needs **16,647 / 18,480 ALMs (90 %)**, 175 M10K, 17 DSP, with timing met (MCLK Fmax 59.3 MHz,
setup +0.605 ns, hold +0.121 ns). That's with area-first synthesis, upstream's synthesis options,
and the SH-2 UBC disabled (since reverted, see `no_debug`); no audio trims. The first attempt with the Analogue template's
synthesis settings needed 19,963 ALMs (108 %) and didn't fit. The template sets
`MUX_RESTRUCTURE OFF` and lacks upstream's area options, so every block came out 10-30 % larger.

**Current (2026-09-30, UBC restored):** synthesis estimates 17,016 ALMs (92 %); the fitter
reports 17,300–18,100 (94–98 %) depending on how much it spends on timing, with packing difficulty
"High"; 209 of 308 M10K, 23 of 66 DSP, 1 of 4 PLLs. Watch the synthesis estimate
(`tools/build.sh` prints it) for real growth. Memories would need far more than what's left
(`experiments/memories/`).

The headroom target is a guideline for routability and timing. openFPGA-Genesis ships at 67 %,
but plenty of Pocket cores ship above 90 %. Timing at 85 % is +1.3 ns, better than the
baseline's.

## 5. Clocks

- MiSTer uses `clk_sys` = 53.693175 MHz (MCLK) with clock enables for every CPU, and
  `clk_ram` = 107.38635 MHz (2× MCLK) for SDRAM and video.
- Pocket PLLs are fed from 74.25 MHz. We need MCLK (NTSC and ideally PAL), a memory clock,
  12.288 MHz audio MCLK, and a video pixel clock plus 90° phase copy.
- The SH-2 path at MCLK with 3/7 clock enables is the tightest timing path in the MiSTer
  core. Expect timing-closure work on the Pocket's speed grade 8 part.

### As built (REQ-ARCH-05)

| Clock | Frequency | Source | Used by |
|---|---|---|---|
| `clk_74a` | 74.25 MHz | Pocket oscillator | APF bridge, loaders, settings registers, save RAM port B, audio I2S |
| `clk_sys` | 53.693 MHz (MCLK, NTSC) | `pll_core` | Genesis, 32X, cart, clock enables, save RAM port A |
| `clk_ram` | 107.386 MHz (2× MCLK) | `pll_core` | `sdram.sv`, `fb_sram.sv` request sampling |
| `clk_vid` / `clk_vid_90` | 26.847 MHz (MCLK/2), +90° | `pll_core` | Video output to the scaler |
| `audio_mclk` | ~12.288 MHz | `sound_i2s` (from `clk_74a`) | Pocket audio codec |

`clk_sys`, `clk_ram` and `clk_vid` come from one PLL and are timed as related clocks. They are
all declared asynchronous to `clk_74a` in `core_constraints.sdc`. The PLL is a reconfigurable
fractional PLL (`src/fpga/core/pll/`, normal mode, global-clock feedback) with Altera's
reconfiguration controller on `clk_74a`, idle. PAL MCLK (REQ-ARCH-06) would only change its
fractional division, but the driven controller costs 561 ALMs, so it's parked
(`experiments/pal_reconfig/`): PAL games run on the NTSC MCLK, about 1% fast.

Clock-domain crossings:

- `clk_74a` → `clk_sys`: ROM and BIOS loader (agg23 `data_loader`, dual-clock FIFO); `reset_n`,
  PLL lock, `rom_loading`, controller keys and settings through `synch_3` (all quasi-static,
  kept out of block RAM by a QSF assignment); save data through the dual-clock save RAM (the
  console is held in reset while it loads).
- `clk_sys` → `clk_74a`: audio samples into `sound_i2s`; save data read by the bridge from
  the save RAM's second port.
- `clk_sys` ↔ `clk_ram` (2×, same PLL): requests sampled on the clk_ram edge in the middle
  of the clk_sys cycle (patch 0007, `fb_sram.sv`), with a multicycle hold in the SDC. The mid-edge
  enable is registered one edge ahead, so only one flop sees the half-cycle path. SDRAM line-read
  data into the 32X front end has a hold exception (it's copied only after busy falls).
- `clk_sys` → `clk_vid` (MCLK/2, same PLL): pixels latched in clk_sys and flagged with a
  toggle; ordinary synchronous paths.

Pins (REQ-CLK-03): SDRAM, SRAM, APF bridge, video and audio pins are timed by design and declared
as explicit exceptions in `core_constraints.sdc` (reasons there); the build checks that every
SDRAM/SRAM pin register is in its I/O cell (`tools/check_io_regs.py`). The timing report has no
unconstrained paths.

### Toolchain

- **Quartus Prime Lite 25.1std.0 Build 1129** (Linux), with Cyclone V device support only.
  Questa FPGA Starter Edition is installed alongside it for simulation.
- The template was created with 18.1.1. It compiles unchanged in 25.1std, and the template
  IP (`mf_pllbase`) needed no upgrade. Only `LAST_QUARTUS_VERSION` in `ap_core.qsf` changed.
  (The core's own PLL was later regenerated with 25.1std's `ip-generate`.)
- Headless build: `tools/build.sh` (see `CLAUDE.md`).
- Template baseline (2026-09-28, 25.1std): 413 / 18,480 ALMs (2 %), 718 registers, 2 / 308
  M10K, 0 DSP, 1 / 4 PLL, 224 / 224 pins. Timing met in all corners (worst hold slack
  +0.110 ns on `clk_74a`, fast 0 °C corner). No critical warnings.

## 6. Video path

- Output is either Genesis-only, 32X-only, or a composite based on the 32X priority bit. S32X_MiSTer
  already does this mixing digitally.
- The Pocket scaler needs fixed modes in `video.json`: at minimum 320×224 (H40), 256×224
  (H32), and 240-line PAL variants, selected at runtime via the scaler-slot mechanism
  (`video_rgb` bits during `!video_de` at the start of a frame). openFPGA-Genesis already
  handles H32/H40 switching and is the reference. As built, H32/H40 × 224 are verified on
  hardware; the 240-line slots are defined but not yet seen on hardware.
- Pixel clock: keep a fixed video clock and use `video_de`/`video_skip` so H32/H40 changes
  don't need PLL reconfiguration.

## 7. Risk register

| # | Risk | Impact | Mitigation |
|---|---|---|---|
| R1 | Doesn't fit in 18.5K ALMs | Project-blocking | Fits (synthesis ~91 %), but new features need an area budget; see §4 "Current" |
| R2 | Framebuffer bandwidth in SRAM/PSRAM too low | Visual glitches, slowdowns | Bandwidth model from 32X VDP access patterns. Line buffers. Fallbacks in §4 |
| R3 | SH-2 memory latency (non-DDR3) hurts timing-sensitive games | Game bugs | Cycle-accurate wait-state model. Test against the known-sensitive game list |
| R4 | Timing closure at speed grade 8 | Instability across units | Pipeline critical paths. Test on **multiple Pockets** (the owner has several) |
| R5 | GPL obligations | Legal | LICENSE, source availability, attribution (REQ-LEGAL-*) |
| R6 | BIOS handling | Can't publish a bitstream with embedded BIOS | Resolved: loaded from the SD card at runtime (REQ-APF-03b, v0.4.0); BIOS stays out of git |
