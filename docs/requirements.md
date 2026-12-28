# Requirements and milestone plan

What has to be true for a working Sega 32X core on the Analogue Pocket, grouped by area and
sequenced into milestones. Background and rationale: `architecture.md`.

**Status legend:** `TODO` · `WIP` · `DONE` · `BLOCKED` · `DROPPED`
**Priority:** **P0** = required for a first playable release · **P1** = required for a
quality 1.0 · **P2** = nice to have
**Verify with:** `HW` = owner tests on a Pocket · `SIM` = simulation/lint · `FIT` = Quartus
report · `DOC` = document review

Update the status column in the same commit that completes a requirement.

---

## Milestones

| Milestone | Goal | Exit criteria |
|---|---|---|
| **M0: Tooling & feasibility** ✅ 2026-09-28 | Know whether it fits, and have a repeatable build | REQ-TOOL-01..04 done. REQ-ARCH-03 fit report reviewed. Go/no-go on REQ-ARCH-01 |
| **M1: Pipeline proven on hardware** ✅ 2026-09-28 | Build from source → Pocket, end to end | Modified template (e.g. solid color of our choosing) built by us, loads on a Pocket |
| **M2: Genesis on Pocket** ✅ 2026-09-28 | The Genesis half of the system runs, from the S32X codebase with 32X disabled | Several Genesis games boot and play with sound and input |
| **M3: 32X memory subsystem** ✅ 2026-09-28 (memory; BIOS verified in M4, loaded from the SD card since v0.4.0) | Framebuffers, 32X SDRAM and BIOS live in Pocket memory | Memory test patterns pass on HW. BIOS present (embedded is fine) |
| **M4: 32X boots** ✅ 2026-09-29 (commercial games boot and play: Kolibri, Doom, Pitfall, Virtua Fighter, Spider-Man, Primal Rage) | Both SH-2s run BIOS code | 32X BIOS/security screen shown. A simple 32X homebrew/test ROM runs |
| **M5: Games playable** (in progress: most titles tested play: Kolibri, Doom, Chaotix, NBA Jam TE, Pitfall, Primal Rage, Spider-Man, Virtua Fighter, Mortal Kombat II and a wider set; no known open issues since After Burner's weapon sounds were fixed in 66bccc4; `docs/game-matrix.md` lists the library, with several owned games still to try) | Commercial 32X library playable | Test-matrix games (REQ-QA-03) boot and play with correct video/audio |
| **M6: Polish** (mostly done: saves, settings, dock, icon, display modes done; PAL parked; owner's hardware checks pending) | Saves, settings, PAL, dock, accuracy fixes | P1 requirements done |
| **M7: Release (optional)** (BIOS runtime-loaded since v0.4.0; first public release v0.4.3) | Public release, only if BIOS is runtime-loaded | REQ-APF-03b and REQ-DIST-* done |

---

## 1. Tooling (TOOL)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-TOOL-01 | P0 | Pick and record a Quartus Prime Lite version. The project compiles cleanly with it (`docs/architecture.md` §5 notes version) | FIT | DONE |
| REQ-TOOL-02 | P0 | Script to bit-reverse `ap_core.rbf` → `bitstream.rbf_r` (e.g. `tools/reverse_bits.py`) | SIM | DONE |
| REQ-TOOL-03 | P0 | Script to assemble an SD-card-ready package (`Cores/`, `Platforms/`, `Assets/` layout) from repo files + built bitstream | HW | DONE |
| REQ-TOOL-04 | P1 | Simulation setup for core logic (Verilator and/or GHDL + Icarus/ModelSim for mixed VHDL/Verilog), runnable in Claude's container | SIM | DONE |
| REQ-TOOL-05 | P1 | Build-ID and version stamping (template's `build_id_gen.tcl`) surfaced in `core.json` versions/release notes | DOC | DONE: the template's `build_id_gen.tcl` stamps every bitstream with its build date/time; releases are identified by the `core.json` version, the annotated tag and the build fingerprint `tools/release.sh` checks. A build ID in the version string isn't needed |
| REQ-TOOL-06 | P2 | CI build (GitHub Actions with a Quartus container) producing the `.rbf_r` and zip artifact | FIT | TODO (deferred by the owner, 2026-09-30). Findings: Intel/Altera's Quartus installers return 403 to scripted downloads (login required), so GitHub-hosted runners would need a community Quartus Docker image (a different version than our 25.1std, so fit/timing may differ) (~30-45 min per build). Alternatives: a self-hosted runner on the owner's PC (same Quartus, unlimited), or no CI and a GitHub Release per hardware-verified build. Meanwhile every hardware-verified build is a GitHub release |

## 2. Legal and provenance (LEGAL)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-LEGAL-01 | P0 | Choose a project license compatible with imported GPL code (GPLv3 likely) and add `LICENSE` | DOC | DONE |
| REQ-LEGAL-02 | P0 | Every imported third-party directory keeps its license and records upstream URL + commit | DOC | DONE: `rtl/agg23/` keeps its MIT `LICENSE` and records URL + commit in its README; S32X_MiSTer is a pinned submodule (URL + commit in `.gitmodules` and git), modified only through `rtl/patches/` |
| REQ-LEGAL-03 | P0 | No copyrighted BIOS/ROM data committed to git. Strip upstream `mdbios.mif` / `shbios.mif` from imported code. Local BIOS goes in a gitignored `bios/` dir. A bitstream with embedded BIOS is fine for **personal use** but must never be published | DOC | DONE |
| REQ-LEGAL-04 | P1 | Credits/attribution in `README.md` and `info.txt` (srg320, Jorge Cwik/fx68k, Jose Tejada/jt12/jt89, T80 authors, Genesis core authors, Pocket port authors referenced) | DOC | DONE: README Credits section (srg320/MiSTer, Gregory Estrade/Sorgelig's Genesis core, fx68k, JT12/JT89, T80, SDRAM controller, Soltan_G42's filters, Kitrinx, agg23, openFPGA-Genesis, Analogue template, Altera IP, fonts), a short credits line in `info.txt`, and `NOTICE.txt` (per-component licenses with the full BSD/MIT notices) shipped with `LICENSE.txt` in the release's core folder, as the BSD and MIT licenses require for the synthesized form. Reviewed 2026-10-02 |

## 3. Architecture decisions (ARCH)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-ARCH-01 | P0 | Decide the base: port S32X_MiSTer system logic (recommended) vs. openFPGA-Genesis + graft 32X. Record the decision and rationale | DOC | DONE |
| REQ-ARCH-02 | P0 | Finalize memory map for cart ROM, 32X SDRAM, framebuffers, save RAM, BIOS (proposal in `architecture.md` §4), including a bandwidth budget per memory | DOC | DONE |
| REQ-ARCH-03 | P0 | **Fit experiment:** synthesize the S32X system logic (no MiSTer `sys/`) for 5CEBA4F23C8 with framebuffers stubbed out of BRAM. Record ALM / M10K / DSP / PLL usage and Fmax | FIT | DONE |
| REQ-ARCH-04 | P0 | If REQ-ARCH-03 is over budget: a reduction plan with estimated savings per item, executed until fit with ≥ ~10% ALM headroom for routing | FIT | DONE |
| REQ-ARCH-05 | P0 | Clock plan: PLL outputs for MCLK (NTSC), memory clock, video clock (+90°), 12.288 MHz audio; CDC points listed | FIT | DONE: as built in `pll_core.v` and `architecture.md` §5 (MCLK 53.69, SDRAM 2× MCLK, video MCLK/2 + 90° copy; audio MCLK from `clk_74a` in `sound_i2s`), with the CDC points listed there |
| REQ-ARCH-06 | P1 | PAL MCLK (53.203424 MHz) support: second PLL config or dynamic reconfiguration | HW | TODO (parked): the core PLL is reconfigurable (f4811b3) and PAL needs only a different fractional division, but Altera's reconfiguration controller costs 561 ALMs once driven (99 % full, setup missed). Options (a minimal DPRIO writer, or a second fixed PLL with clock switching) in `experiments/pal_reconfig/README.md`. Until then PAL games run on the NTSC MCLK, ~1 % fast |

## 4. APF integration and packaging (APF)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-APF-01 | P0 | `core.json`: real metadata (author, shortname, description, version, URL), `platform_ids` set to our platform, correct framework flags | HW | DONE: author, shortname, description, version (0.3.0), URL and `platform_ids: ["32x"]`, dock supported; verified in the Pocket's core info screen |
| REQ-APF-02 | P0 | Platform definition: `dist/platforms/<id>.json` (category "Console", name "32X", manufacturer Sega, year 1994) and platform image `.bin`. Replace the `ex_platform` placeholders | HW | DONE: `dist/platforms/32x.json` (Console, 32X, Sega, 1994); the banner `_images/32x.bin` replaced the template's "open fpga" image (`tools/gen_images.py`); the core shows up under its own 32X platform |
| REQ-APF-03 | P0 | `data.json` cartridge ROM slot (`.32x`, also `.bin`/`.md`/`.gen` for plain Genesis) | HW | DONE |
| REQ-APF-03a | P0 | BIOS available to the core. **Phase 1 (acceptable end state for personal use):** embedded at build time from gitignored `bios/` files. Build fails clearly if they're missing | FIT | DONE |
| REQ-APF-03b | P2 | BIOS loaded at runtime from data slots instead (68K, master SH-2, slave SH-2 in `Assets/<platform>/common/`), with a visible error if missing. Needed only if the core is ever shared publicly | HW | DONE (a4a7723 bitstream, b75db8d data.json): optional data slots 20-22 (`32X_G_BIOS.BIN`, `32X_M_BIOS.BIN`, `32X_S_BIOS.BIN`, `Assets/32x/common/`) loaded through patch 0011's BIOS load port; no BIOS in the bitstream. A 32X game started with a file missing shows the core's "32X BIOS FILE MISSING" screen (each file green/red; patch 0012 exports ADEN); Genesis games run without the BIOS. All verified on hardware. (Required slots were tried first: with a file missing the Pocket opens a file browser instead of starting the game.) |
| REQ-APF-04 | P0 | Bridge-driven loading: data-slot writes land in the correct external memory / BRAM, with core held in reset until loading completes (`dataslot_allcomplete`) | HW | DONE |
| REQ-APF-05 | P0 | Replace template `icon.bin` and `info.txt` with project-specific content | HW | DONE (ae38617): `info.txt` is project-specific; icon ("32X") and platform banner generated by `tools/gen_images.py`, correct orientation on hardware |
| REQ-APF-06 | P1 | `interact.json` settings: region (auto/US/EU/JP), 6-button pad toggle, audio options (FM chip variant, lowpass), video options (border, composite blending), reset. Values wired through the bridge | HW | DONE (41a7a8e, 0d77882): `interact.json` has reset, region (auto/US/JP/EU; a change resets the game), 6-button pad (a change resets the game), audio filter (Model 1/Model 2/minimal/none), FM chip (YM2612/YM3438), HiFi PCM, composite blend and high sprite limit, written over the bridge to registers in `core_top.v`. All verified on hardware. Border left out: it changes the active picture size, which the fixed scaler modes can't follow |
| REQ-APF-07 | P1 | Optional Genesis TMSS BIOS slot (off by default) | HW | TODO |
| REQ-APF-08 | P2 | Sleep/wake and save states (`sleep_supported`, Pocket "Memories"). Large state: 256 KB SDRAM + 256 KB framebuffer + Genesis state, and every internal register of both CPUs, both VDPs and the SH-2 peripherals (upstream has no save-state support). **Optional research item, last:** owner's priority order (2026-09-29) is M5, then saves (REQ-SAVE-01/02), then the remaining requirements | HW | DROPPED for 32X games (not feasible, measured 2026-09-30): upstream has no save-state support, and capturing the ~8,800–16,000 register bits costs 0.66–0.76 ALM per bit (synthetic measurement), 4,400–12,000 ALMs against ~1,460 free. The only plausible path is a Genesis-only variant bitstream. Details: `experiments/memories/README.md` (branch `explore/memories`) |

## 5. Clocking and reset (CLK)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-CLK-01 | P0 | New PLL(s) replacing the template's `mf_pllbase` per REQ-ARCH-05. Lock is used in reset | FIT | DONE |
| REQ-CLK-02 | P0 | Clock-enable generator for 68K (/7), Z80 (/15), SH-2 (×3/7), VDP and FM, matching MiSTer's `CEGen` | SIM | DONE: upstream's clock enables (`CEGen` and the per-CPU enables in `gen`/`S32X`) run unchanged on MCLK; game, music and in-game clock speeds are normal on hardware |
| REQ-CLK-03 | P0 | All bridge ↔ core crossings synchronized. Timing analysis shows no unconstrained paths. SDC updated | FIT | DONE: internal crossings synchronized (`architecture.md` §5), PLL clocks asynchronous to `clk_74a`, and the timing report shows 0 unconstrained clocks, ports and paths. Pin groups timed by design (SDRAM, SRAM, APF bridge, video, audio) are explicit exceptions in `core_constraints.sdc` with the reason for each; `tools/check_io_regs.py` fails the build unless all 74 SDRAM/SRAM pin registers are in their I/O cells; `tools/build.sh` also fails on SDC constraints that match nothing |
| REQ-CLK-04 | P0 | Positive setup/hold slack on all corners in the final build | FIT | DONE: every build committed since M4 meets setup and hold in all four corners (latest: 0d77882, setup +0.744 ns, hold +0.117 ns); a build with negative slack is not shipped |

## 6. Memory subsystem (MEM)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-MEM-01 | P0 | SDRAM controller for the Pocket's 64 MB SDRAM, multi-port: cart ROM (68K + SH-2 + Z80 bank), loader writes, and (if chosen) 32X SDRAM + save RAM, with bounded latency | HW | DONE |
| REQ-MEM-02 | P0 | Framebuffer storage in external memory (SRAM proposed) supporting 32X VDP scanout, SH-2 reads/writes, and VDP auto-fill, with FB swap semantics | HW | DONE |
| REQ-MEM-03 | P0 | 32X SDRAM (256 KB) in external memory with wait-state behavior close to real hardware | HW | DONE: `s32x_sdram_front.sv` (line buffer + write queue, SDRAM line reads and write streams; a cache-line miss holds the SH-2 for ~9 MCLK). Games that were broken by SDRAM timing (Doom, Kolibri, Chaotix) play; finer wait-state accuracy is tracked in REQ-S32X-08 |
| REQ-MEM-04 | P0 | BIOS images in BRAM (initialized at build time, or loaded from data slots per REQ-APF-03b). Correct mapping at SH-2 0x00000000 and 68K vector area | SIM | DONE |
| REQ-MEM-05 | P0 | Genesis internal RAMs (68K 64 KB, Z80 8 KB, VRAM 64 KB, CRAM, VSRAM) in BRAM | FIT | DONE |
| REQ-MEM-06 | P1 | Memory self-test mode (debug build) that exercises each external RAM and reports pass/fail on screen | HW | DONE |

## 7. Genesis base system (GEN), milestone M2

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-GEN-01 | P0 | 68000 (fx68k), Z80 (T80), VDP, YM2612 (jt12), PSG (jt89) integrated from the chosen base | HW | DONE |
| REQ-GEN-02 | P0 | Plain Genesis/Mega Drive ROMs boot and play (non-32X carts pass through when 32X is disabled) | HW | DONE |
| REQ-GEN-03 | P0 | Region/version register from header auto-detect + override | HW | DONE: header auto-detect (US > JP > EU) plus the Region setting; verified on hardware with Mystic Defender |
| REQ-GEN-04 | P1 | Cart mappers needed by 32X carts and common Genesis carts (SSF2 banking at minimum). EEPROM carts as in base core | HW | WIP: upstream `cart.sv` mappers (SSF2 banking, EEPROM, Realtec, SF-00x) with MiSTer's per-game quirk table. EEPROM verified on hardware (NBA Jam TE, Wily Wars); SSF2 banking not yet tested (Super Street Fighter II) |

## 8. 32X hardware (S32X), milestones M3–M5

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-S32X-01 | P0 | Two SH7604 instances (master/slave) with caches, DMAC, DIVU, MULT, FRT, INTC, WDT as needed by games | HW | DONE: upstream SH-2 cores, all peripherals enabled (patch 0005's UBC disable was reverted: games use UBC registers as scratch RAM); both CPUs run the BIOS and games |
| REQ-S32X-02 | P0 | 68K-side interface: adapter control, interrupt control, bank set, DREQ FIFO, comm ports, SEGA TV register, 68K ROM windows at 0x880000 / 0x900000 | HW | DONE: upstream 68K-side interface; 32X games boot, run and use comm ports and banking on hardware |
| REQ-S32X-03 | P0 | SH-2-side system registers: interrupt mask, standby, H-count, DREQ, comm ports, PWM regs, SH-2 view of cart at 0x02000000 | HW | DONE: upstream SH-2-side registers; verified by games on hardware |
| REQ-S32X-04 | P0 | 32X VDP: packed-pixel, direct-color and run-length modes. Line table. Shift. Auto-fill. FB swap at VBlank. 256-color palette | HW | DONE: upstream 32X VDP with framebuffers in the async SRAM (`fb_sram.sv`, patches 0004/0006), proven against MiSTer's BRAM framebuffers by `sim/vdp`; games display correctly on hardware |
| REQ-S32X-05 | P0 | Video compositing with Genesis VDP using 32X priority bit and "32X layer enable" semantics | HW | DONE: upstream compositing; 32X and Genesis layers combine correctly in the games tested, including H32 (66c93b5) |
| REQ-S32X-06 | P0 | PWM audio (2 ch) with cycle register and FIFO/timer interrupt | HW | DONE (66bccc4): PWM audio plays in games, including After Burner Complete's weapon sounds (fixed by restoring the SH-2 UBC, whose BARA register the game uses to hold its PWM sample index; see `docs/m4-debug-notes.md`). A scan of 22 ROMs found UBC registers also used by Tempo, SCI by Brutal Unleashed, Cosmic Carnage and Virtua Racing Deluxe, WDT by Star Wars Arcade and WWF WrestleMania, so none of these peripherals can be trimmed |
| REQ-S32X-07 | P0 | BIOS boot flow completes: security check, "SEGA" / 32X startup, handoff to game | HW | DONE: the BIOS boots (SEGA screen, security check, handoff) for every 32X game tested since 69fe0ef |
| REQ-S32X-08 | P1 | Correct cycle timing / wait states for SH-2 accesses to cart, SDRAM, FB, VDP registers (the timing-sensitive games in REQ-QA-03 behave) | HW | WIP: SDRAM, framebuffer and cart access timing are close enough for the games tested (Virtua Fighter's speed confirmed); SH-2 memory speed is compared with a real 32X's `32xspd` figures in `sim/sh2_mem`: SDRAM writes were at 44% (issue #1, Chaotix's Marina Madness slows down), 88% with patches 0013/0014 (confirmed on hardware with `32xspd`), but Marina Madness still slows down; cart reads (~130%) and framebuffer writes (166%) are faster than real. REQ-QA-03's timing-sensitive titles not yet all checked |
| REQ-S32X-09 | P1 | Running 32X ROMs with no BIOS present, via HLE boot, is **out of scope**. Documented, not implemented | DOC | DONE (documented): listed under out of scope. Revisit together with REQ-APF-03b if the BIOS must be kept out of the bitstream |

## 9. Video output (VID)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-VID-01 | P0 | `video.json` scaler modes for H40 (320) and H32 (256) × 224, plus 240-line variants; runtime slot selection | HW | WIP: H32/H40 × 224 slots verified on hardware (32X and Genesis, both widths); the 240-line (V30, PAL) slots are defined but not yet seen on hardware |
| REQ-VID-02 | P0 | Stable video timing to the Pocket scaler with no tearing/rolling on H32↔H40 or interlace changes | HW | WIP: stable output with H32↔H40 changes (Wily Wars, Primal Rage) and a per-frame locked resolution; interlace not yet tested (REQ-VID-04) |
| REQ-VID-03 | P0 | Correct color: Genesis 9-bit → 24-bit LUT, 32X 15-bit → 24-bit | HW | DONE: upstream Genesis 9-bit LUT and 32X 15-bit expansion; colors correct on hardware |
| REQ-VID-04 | P1 | Interlace mode 2 (e.g. Sonic 2 2P) handled sensibly | HW | TODO |
| REQ-VID-05 | P1 | Dock output verified (HDMI via Analogue Dock), correct aspect ratio | HW | DONE: Dock output over HDMI verified, aspect ratio correct |
| REQ-VID-06 | P2 | Optional border/overscan and composite-blend options | HW | DONE: composite blend setting (upstream `cofi`), verified on hardware; border not planned (see REQ-APF-06) |

## 10. Audio (AUD)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-AUD-01 | P0 | YM2612 + PSG + PWM mixed with sane relative levels and no clipping | HW | DONE: upstream mixer (FM, PSG, PWM); levels sane with no clipping in the games tested |
| REQ-AUD-02 | P0 | Resampled/delivered as 48 kHz I2S to the Pocket (`audio_mclk` 12.288 MHz) without pops, drift or underrun | HW | DONE: agg23 `sound_i2s` at 48 kHz, audio MCLK from `clk_74a`; no pops or drift in play so far. Long-run drift is covered by the soak test (REQ-QA-06) |
| REQ-AUD-03 | P1 | Low-pass filter option (Model 1/Model 2 style) | HW | DONE: Audio Filter setting (REQ-APF-06), verified on hardware |

## 11. Input (INP)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-INP-01 | P0 | Pocket controls → Genesis 3-button pad (A/B/C/Start) via `input.json` mapping | HW | DONE |
| REQ-INP-02 | P0 | 6-button pad (X/Y/Z/Mode) with correct TH-toggle protocol. Toggle for games that break with 6-button | HW | DONE (0d77882): upstream pad protocol, 6-Button Pad setting (off by default; X/Y/Z/Mode on Pocket L/X/R/Select). Verified with the pad test program and games that enable 6-button mode in their options |
| REQ-INP-03 | P1 | Player 2 via Dock controllers | HW | DONE: controller 2 (`cont2_key`) drives the Genesis port 2 pad; verified with a second controller on the Dock |
| REQ-INP-04 | P2 | 3-4 players via Dock controllers: Sega Team Player / EA 4-Way Play multitap (upstream implements both; tied off today). 32X games: NBA Jam TE and WWF Raw (NFL Quarterback Club unconfirmed), plus many Genesis games | HW | TODO (only on request: niche, owner's call 2026-09-30) |

## 12. Saves (SAVE)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-SAVE-01 | P1 | Battery-backed SRAM / EEPROM carts saved to SD via APF save slot (nonvolatile data slot), loaded on start | HW | DONE (74ec94c): data slot 10 (`.sav`, 64 KB, MiSTer layout), cart SRAM and EEPROM storage in a dual-clock BRAM (`s32x_save_ram.sv`, patch 0010) served straight to the bridge. SRAM saves reload on hardware (Chaotix, Sonic 3); an EEPROM save file is written (Wily Wars), EEPROM reload still to confirm |
| REQ-SAVE-02 | P1 | Saves survive power-off and core switch. No corruption on quick power cycles | HW | WIP: saves survive quitting and relaunching; full power-off and quick power cycles still to test |

## 13. Quality and testing (QA)

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-QA-01 | P0 | Hardware test protocol followed per `hardware-testing.md`; results logged in `docs/test-log.md` | DOC | DONE (ongoing): every hardware test has a row in `docs/test-log.md` |
| REQ-QA-02 | P0 | Every release build tested on **at least two different Pockets** (catches marginal timing) | HW | WIP: 46478c1 verified on a second Pocket (B); earlier builds were tested on one |
| REQ-QA-03 | P0 | Game test matrix covering the 32X library, especially titles known to stress SH-2 timing, dual-CPU sync, PWM and all VDP modes (e.g. Virtua Racing Deluxe, Star Wars Arcade, Doom, Knuckles' Chaotix, Kolibri, Virtua Fighter, Metal Head, Tempo, Mortal Kombat II, Spider-Man: Web of Fire, Shadow Squadron, After Burner Complete, Space Harrier, NBA Jam TE, FIFA 96). Use the MiSTer "Game list.xlsx" for known-issue cross-reference | HW | WIP: `docs/game-matrix.md` lists the 32X library with per-game status (10 play on hardware, i.e. every title reported so far; 12 owned ROMs not yet reported; 12 untested) and the features each game exercises. The library list is from memory: to be checked against MiSTer's game list |
| REQ-QA-04 | P1 | Genesis regression set (a handful of Genesis games) still passes after 32X work | HW | DONE: fixed regression set in `docs/hardware-testing.md` (Kolibri, Doom, Chaotix save, After Burner PWM, Virtua Fighter, Sonic 3, Wily Wars), checked on every bitstream change |
| REQ-QA-05 | P1 | Homebrew/test ROMs for 32X VDP modes, PWM, comm ports used as automated-ish checks in sim and on HW | SIM/HW | DONE (simulation part): `sim/regress/run.sh` runs the pad test program (Genesis path, 6-button protocol, both pad modes) and Kolibri's 32X BIOS boot (68K + SH-2 read signatures) in parallel in ~20 minutes and compares with `sim/regress/golden.txt`. 32X-specific test ROMs (VDP modes, PWM, comm ports) aren't written: they'd need our own 32X security/startup code |
| REQ-QA-06 | P1 | 30-minute soak test with no hangs, audio drift or video loss, in handheld and docked mode | HW | TODO |

## 14. Distribution (DIST)

Public release is optional; the owner hasn't decided. REQ-APF-03b is done (no BIOS in the
bitstream), so publishing needs these plus a look at the upstream licensing (architecture.md §3).

| ID | Pri | Requirement | Verify | Status |
|---|---|---|---|---|
| REQ-DIST-01 | P1 | Release zip matching the Pocket SD-card layout, installable by unzip-to-root | HW | DONE: `tools/package.py --zip` makes the unzip-to-root SD tree; `tools/release.sh` publishes it as a GitHub release per hardware-verified tag (first public release v0.4.3) |
| REQ-DIST-02 | P1 | `README.md` rewritten: features, install, BIOS filenames and placement, known issues, credits | DOC | DONE: README covers status, install, BIOS names and placement, settings, known issues and limits, building, simulation, how the core was made, credits and license |
| REQ-DIST-03 | P1 | `updaters.json` / inventory-compatible metadata so the core shows up in community updaters (e.g. pocket_updater, openFPGA Library) | DOC | TODO |
| REQ-DIST-04 | P1 | Semantic versioning and release notes per release | DOC | DONE: semantic versions in `core.json` and annotated tags, release notes from the tag message, and `CHANGELOG.md` |

---

## Explicitly out of scope (for now)

- Mega CD + 32X combo (32X CD games): measured not feasible (2026-09-30). The Sega CD block alone
  needs 5,079 ALMs (~1,460 free) and 2.83 Mbit of block RAM, which doesn't fit the device even on
  its own; see `experiments/segacd32x/README.md`.
- Physical cartridge adapter support (the Pocket's cart slot can't take Genesis carts without
  a custom adapter).
- Link cable / multiplayer between Pockets.
- HLE BIOS replacement (REQ-S32X-09).
- Public distribution is optional (see §14).
