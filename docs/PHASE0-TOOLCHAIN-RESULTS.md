# Phase 0: first toolchain test (2026-11-24)

Question from `PLAN.md`: can the open flow (yosys + the GHDL plugin + nextpnr-ecp5) read the PC Engine core's VHDL and map it to the ECP5?
**Answer so far: yes for the tool, with small source fixes needed in two of the five blocks tested.** Synthesis only (no place and route, no
timing, nothing on hardware). LUT counts are yosys estimates, not final.

## Setup used (works)
- Tools: the OSS CAD Suite on the Mac (`/Volumes/External II/tools/oss-cad-suite`, build 2026-08-19): yosys 0.68, GHDL 7.0.0-dev with the
  `ghdl.so` yosys plugin, nextpnr-ecp5 0.11.1, openFPGALoader, verilator, iverilog.
- Needed: `GHDL_PREFIX=<suite>/lib/ghdl` (else "cannot find std library"); GHDL flags `--std=08 -frelaxed -fsynopsys` (the sources use
  `std_logic_unsigned`); **source paths without spaces** (the yosys `ghdl` command splits on spaces, and External II has one in its name),
  so the files were copied to a work folder first.
- Command shape: `yosys -m ghdl -p "ghdl --std=08 -frelaxed -fsynopsys <files> -e <top>; synth_ecp5 -top <top>; stat"`.
- Sources: PCEHeroTN `rtl/` (psg, huc6260, huc6270, dpram, dprom, init_pkg) and `source/mister/cd/` (MiSTer's CD block).

## Results
| block | result | ECP5 cells (synthesis estimate) |
|---|---|---|
| HuC6260 (VCE, video colour encoder) | **synthesises** | 236 LUT4, 152 FF, 2 block RAM (DP16KD), 39 carry |
| MSM5205 (ADPCM decoder, from MiSTer's CD block) | **synthesises** | 385 LUT4, 33 FF, 24 carry |
| HuC6270 (VDC) | **fails in the GHDL front end**: `huc6270.vhd:430`, "literal out of range" with `--std=08`: the integer `SPR_MAX` is assigned 63 but looks declared 0 to 15; older standards then fail at lines 1148 and 1161 ("actual expression must be globally static") | not measured |
| PSG | **fails**: `--std=08`: "multiple assignments for CH" (`psg.vhd:140`), a yosys-GHDL limit on a signal driven from several places; older standards fail on an ambiguous `/=` (line 284) | not measured |
| SCSI, SCSI_FIFO, CD block (`cd.vhd`) | **not tried yet**; see the Altera note below | not measured |

## What it means
1. **The open flow reads real MiSTer-derived VHDL and maps it.** No need to give up on yosys and nextpnr-ecp5, and no need for the Windows-only Diamond just to start.
2. **The two failures are source-level, small and local.** The VDC one looks like a declared range that is too narrow (Quartus and Gowin accept it; GHDL does not).
   The PSG one needs the array-signal assignment restructured. Fix in a PCEHero copy of the files, and keep notes of every change (the originals are GPL).
3. **MiSTer's CD block uses Altera megafunction FIFOs** (`scfifo` from `altera_mf` in `CDDA_FIFO.vhd`, and others in `cd/`). They do not exist for the ECP5, so they
   need a generic replacement before the CD block can be built for ECP5. PCEHeroTN currently uses a `cd_stub`, so this is new work for SeeDee².
4. Fmax and fit are still unknown: next are place and route on the 45F with a real top level.

## Next
- Fix the VDC and PSG sources (smallest edits that GHDL accepts) and synthesise the whole `pce_top` to get a total LUT / RAM figure to compare with the 45F (about 44k LUT, 108 block RAMs, from memory; verify) and the 85F.
- Write the generic FIFO to replace `scfifo`, then try `cd.vhd`.
- Pick the first bring-up top: a test pattern or HDMI colour bars on the Icepi Zero 45F, using the ECP5 PLL and HDMI blocks from MSXHero / snescore.

## Update 2026-11-24, later: the two source fixes, and the next wall
Tried the smallest fixes in a scratch copy (not committed: the files are GPL-licensed MiSTer-derived sources and their licence text has not
been checked here yet; the fixes are described, not stored).
- **VDC:** widening `SPR_MAX` from `0 to MAX_SPRITES-1` to `0 to 63` gets past the "literal out of range" error. (Behaviour should stay the same: the
  literal 63 was already being assigned; the old range only hid it.)
- **PSG:** splitting the channel record into three signals (`CH`, `CS`, `CL`, one per driving process, 70 references renamed by a script) removes the
  "multiple assignments" error.
- **Next wall, for both:** yosys stops with **"no valid mapping found for memory"** (`psg.vt`, the 128 x 24 volume-table ROM; and `HUC6270.sat.ram`, the sprite attribute RAM)
  with every memory-mapping option tried (`-nolutram`, `-nobram`). The VCE, which uses the same `dpram` file, did map to 2 block RAMs, so it is the way
  those two instances are used (24-bit wide ROM, the SAT's port usage and the shared-variable two-process template in `dpram.vhd`), not the toolchain as a whole.
- **Reading:** the memory helper files were written to please Gowin's tool. Making them yosys-friendly is a real but contained job (rewrite the RAM and ROM templates
  in the style yosys recognises: one process per port, no shared variables, 24 bits split into two 12-bit halves or a 36-bit block RAM).
- **Alternative:** Lattice Diamond (Synplify) is more forgiving with VHDL like this, and MiniMig and snescore build with it. It is Windows or Linux only, so it would run on the owner's PC.
  Using it first, and keeping the open flow as a later goal, is a reasonable way to get a bitstream sooner.

## Update 2026-12-02: why the VDC's memories turn into flip-flops (card #5, open flow, on the Mac)
Done on the Mac with the OSS CAD Suite (yosys 0.68 + GHDL plugin, build 2026-08-19). Work copies in `agent-tmp/pcehero-p0/` (not in the repo; sources are GPL, see SOURCES.md). All numbers are yosys synthesis estimates for ECP5.
- **Cause of the earlier "no valid mapping found for memory" errors:** the Gowin-only attributes `syn_ramstyle = block_ram` (in `dpram.vhd`) and `syn_romstyle = block_rom` (in `dprom.vhd`) force a block-RAM mapping that yosys cannot satisfy. Removing the two attribute lines makes both blocks synthesise.
- **PSG** (with the earlier record-split fix): **1,957 LUT4, 1,746 FF, 2 MULT18X18D** (no block RAM; its 128 x 24 table is small).
- **VDC** (with the `SPR_MAX` range fix): synthesises but costs **32,306 to 32,569 LUT4 and 17,587 FF**, which is far too much (the whole Tang core is about 10.5k LUT4). The reason: yosys maps its three small memories (`sat.ram` 256 x 16, `spr_line_buf0` and `spr_line_buf1` 512 x 10) to **flip-flops**, not block RAM.
- **Minimal tests** (a 512 x 10 RAM, on its own): yosys maps it to one `DP16KD` block RAM **only when port A is write-only and port B is read-only** (simple dual-port). If any port both reads and writes, or both ports write, yosys uses flip-flops (about 5,100 FF). Changing the read to read-before-write inside `dpram` did not help.
- **What the VDC does:** `spr_line_buf`: port A writes, port B reads **and** writes (the line clear). The SAT is similar. So the second write port is what breaks the mapping.
- **Next step (card #5):** make each of the three memories a simple dual-port: merge the two write sources into one write port (a mux on address, data and write enable, checked against the original for the same-cycle collision case), keep one read port. Or instantiate the ECP5 `DP16KD` primitive directly (true dual-port) with a simulation model. Then re-run the VDC, then the whole `pce_top`, then nextpnr-ecp5 for the 45F.
- **Practical:** yosys's `ghdl` command breaks on spaces in paths: run from inside a work folder with relative file names. GHDL needs `GHDL_PREFIX=<suite>/lib/ghdl` and `--std=08 -frelaxed -fsynopsys`. Verilator's launcher also fails on the space in "External II" (use a symlink without a space).

## Update 2026-12-02 (later): the whole core fits the 45F in the open flow (card #5)
Mac, OSS CAD Suite (yosys 0.68 + GHDL plugin, nextpnr-ecp5), work folder `agent-tmp/pcehero-p0/`. File list in `docs/phase0-core-file-list.txt` (paths as in the work folder: `src/` and `src/core/`). Top = `pce_top` from `rtl/pce_top_extram.vhd` (VRAM is outside; the CD block is the stub `cd_stub_mist`).
- **Fixes (patches/):** `sdpram.vhd` (new, simple dual-port: one write port, one read port, a read returns the old data); `0003` VDC: SAT and the two sprite line buffers use it (write sources merged: the DMA/render write wins over the clear; a cleared address reads 0 the next cycle, like the old bypass); `0004` CPU microcode: each of the three 2048-entry tables gets its own registered read, picked by a held `SEL` register; `0005` work RAM (8K x 8) simple dual-port, old write-first bypass kept. Why: yosys only maps a RAM to block RAM when one port writes and the other reads, and the microcode read had a reset and a 3-way select around it.
- **Yosys `synth_ecp5` of `pce_top`:** before 0004/0005: 120,245 LUT4, 72,060 FF, 5 DP16KD (work RAM and microcode had become flip-flops). After: **10,275 LUT4, 6,510 FF, 21 DP16KD, 2 MULT18X18D**. VDC alone: 6,545 LUT4, 3,575 FF, 3 DP16KD (was about 32,300 LUT4).
- **nextpnr-ecp5** (`--um5g-45k --package CABGA256 --speed 8 --freq 43 --out-of-context --seed 1`): 11,867 of 43,848 logic cells (27%), 6,510 FF (14%), 21 of 108 block RAM (19%), 2 of 72 multipliers. Fmax for `CLK`: 52.4 MHz at the placement report, **63.1 MHz at the final (routed) report**; both PASS at 43 MHz. The 45F is big enough for the core by a wide margin.
- **Not covered / caveats:** out-of-context, so no pins, PLL, SDRAM controller, HDMI or real top level: these are core-only numbers. Yosys needed `--latches` (the HUC6280 ALU has combinational processes with incomplete assignments: `co`, `intl`, `intr`, `result`); Gowin tolerated them. That is hardware behaviour to review, not a result. The same-cycle collision rules (write priority) are reasoned, not simulated. A tiny 18 x 7 microcode ROM and the PSG 128 x 24 table stay in logic. Synthesis and place-and-route only: nothing simulated, nothing run on hardware.
- **Licence:** the three upstream-file changes are stored as patches only (as before); `sdpram.vhd` is new code. No GPL-3-only code was read into or copied into the core. Nothing was published.

## Update 2026-12-02 (evening): memory equivalence test and the latches (card #5)
- **Memory test (`sim/tb_mem.vhd`, GHDL, run in the work folder):** old `dpram` wiring against the new `sdpram` wiring for the SAT (8 x 16), a sprite line buffer (9 x 10) and the work RAM (13 x 8), 400,000 random cycles on a 6-address space so collisions are constant. Build: `ghdl -a --std=08 -frelaxed -fsynopsys init_pkg.vhd sdpram.vhd dpram.vhd tb_mem.vhd`, then `ghdl -r tb_mem -gMODE=1` (the new blocks in the testbench repeat the patched statements by hand; they are not the VDC entity itself).
  - `MODE=1` (traffic the real core produces: the clear never fires in the same cycle as the other writer): **0 mismatches** for SAT, line buffer and work RAM. Read and write to the same address in the same cycle also matched for SAT and line buffer.
  - Work RAM: 10,131 cycles differ when a clear write hits the same address the CPU is reading in the same cycle; the old code gives an order-dependent answer there (shared variable), the new one gives the old data. This only happens during the cold-reset clear.
  - `MODE=0` (clear and DMA/render write in the same cycle): 73,781 / 84,274 / 28,859 mismatches. **This is the intended cost of the merged write port**: one of the two writes is lost and the contents then differ. Hardware use never does this, but that is reasoned from the code (CLR_MEM is the reset-time clear; DMA runs only in the CPU slot), not proven.
- **Latches:** the four latches (`co`, `intl`, `intr`, `result` in `HUC6280_ALU.vhd`) came from `case` statements that list all eight binary values and then add `when others => null`: GHDL sees the other `std_logic` values (X, U, ...) as a path that assigns nothing. Patch `0006` makes the last binary value the `others` branch, so the logic is the same for every real input and no latch remains. The core now synthesises **without `--latches`**: 10,332 LUT4, 6,510 FF, 21 DP16KD. nextpnr-ecp5 (same options as above): 11,950 of 43,848 logic cells (27%), **Fmax 73.96 MHz** at the final report (67.71 MHz at placement), PASS at 43 MHz. (Not simulated against the CPU; the change cannot alter binary-input behaviour, but the CPU is untested in the open flow.)

## Update 2026-12-02 (night): the patched core boots the same as the original in simulation (card #5, toward #6)
- **What was run:** PCEHeroTN's `sim/pce_tb.vhd` (its GHDL testbench, copy in `sim/pce_tb_ghdl_llvm.vhd`) on the Mac with GHDL 7.0 (llvm) from the OSS CAD Suite, twice: the original PCEHeroTN sources, and the patched sources (patches 0002 to 0006 plus `sdpram.vhd`). ROM: PCEHeroTN's `roms/game.pce` (a commercial game, kept out of this repo). 20,000,000 clk_sys cycles after reset, run with `--ieee-asserts=disable` (without it the testbench prints a metavalue warning every cycle and the log reached 155 GB; keep that flag).
- **Testbench change:** GHDL-llvm stops this testbench at about 11 ns with "NULL access dereferenced" in the processes that read the core's internals through external names. I removed those 13 observation-only processes (health, VDC/IRQ/PC logs, TIQ injection); the clock, reset, ROM and VRAM models and the VRAM write log are untouched. So **PC and IRQ traces are not compared here**.
- **Result:** the two runs' logs are **identical** (`sim/results/boot20M-original.txt` and `-patched.txt`): same VRAM write counts per 2 KB region (for example `$0000` 24,912 writes, `$0800` 49,152, `$2000` 24,576) and the same number of VRAM address presentations (for example 10,642,705 on `$0000`). Run time 13.7 min (original) and 17.8 min (patched). So the sprite, work-RAM and microcode changes did not change what the CPU and VDC do to VRAM over 20M cycles.
- **Limits:** the testbench's own final VRAM dump reports 0 non-zero words in both runs, even though writes happened, so the dump compares nothing (cause not looked into; it may read a different RAM than the one the core writes). The comparison is therefore the write and address counts only, not VRAM contents or a frame image. 20M cycles is about 0.47 s of console time at 43 MHz, before the game has drawn a picture. Not a frame hash; card #6/#7 (a known frame with a recorded hash) are still open.

## Update 2026-12-02 (late): testbench VRAM wiring fixed; VRAM contents now compared (card #5, toward #6)
- **The empty VRAM dump was a testbench bug, not the core.** In `pce_tb.vhd` the VRAM model stored `VRAM0_DI` and drove `VRAM0_DO`, but on the core `VRAM0_DO` is the write data (output) and `VRAM0_DI` the read data (input). So it stored zeros, fed no data back, and also drove a signal the core drives. Fixed in `sim/pce_tb_ghdl_llvm.vhd` (3 lines: the write takes `VRAM0_DO`, the read drives `VRAM0_DI`, the log prints `VRAM0_DO`). This also means the two earlier 4M and 20M comparisons in this file ran with the broken VRAM model; they showed the CPU and VDC doing the same thing in both builds, but they are superseded by this one.
- **Result, 20,000,000 cycles, original vs patched sources, same method as before** (`--ieee-asserts=disable`): logs identical (`sim/results/boot20M-fixed-original.txt` / `-patched.txt`); the testbench's VRAM dump is **identical: 5,105 non-zero words, MD5 `841212ea767541ca032b3edbbd5d8cda`** (`sim/results/vram-20M-after-fix.txt`; the game's first tile data, e.g. `$0000..` = `00BF`). Total VRAM writes 275,472 in both. Run time 13.0 min (original), 17.1 min (patched).
- **What that says:** the VDC (sprite table and line buffers), CPU microcode, ALU and work-RAM changes leave the VRAM contents unchanged over the first 0.47 s of the game's boot. **What it does not say:** nothing about the picture (the sprite line buffers are only exercised once sprites are drawn), PC/IRQ traces are still not compared (those testbench processes were removed), and the ROM is a commercial game kept out of the repo. A frame hash (#6, #7) is still to do.

## Update 2026-12-03 (early): the patched core draws the same frames as the original, 55 frames (card #5; first half of #6)
- **Frame capture added** to the GHDL testbench (`sim/pce_tb_ghdl_llvm.vhd`, process `frame_capture`): one text file per frame in `sim/frames/` (one line per scanline, one hex digit each for R, G, B per pixel, taken on `VIDEO_CE` outside `VIDEO_HBL`, frame = `VIDEO_VBL = '0'`). `sim/tools/frames2png.py DIR PREFIX` makes PNGs and prints a SHA-256 per frame and one combined hash (use `-I`: `python3 -I sim/tools/frames2png.py sim/frames out-`). The run folder needs `sim/frames/` and `roms/game.pce`.
- **Run:** original and patched sources, 40,000,000 cycles each (about 0.93 s of console time), `--ieee-asserts=disable`; 26.0 min (original) and 33.9 min (patched) on the Mac. 55 frames each, 360 x 231 pixels; the last one is cut by the end of the run (360 x 164).
- **Result: all 55 frame hashes are identical between the two builds.** Combined hash `3daaf822ab6bf63e3445467d686521dec2d0b4ecd16f1f598abf138c7951ef06` (`sim/results/frames40M-original.hashes` / `-patched.hashes`). The first 12 frames are the same blank frame; from there the game draws its title: frame 54 shows the "R" of the R-Type II logo being built (picture seen by me in the PNG; the PNGs are not in the repo, the game is commercial).
- **What this settles / does not settle:** the patched memories, microcode, ALU and sprite buffers give the same picture as the original over the first second of the game, which is a real test of the VDC, VCE and CPU. It is **not** an independent check (card #7: same ROM in Geargrafx, screenshots compared, and a deliberately broken ROM that fails the check) and sprites are probably still few at this point. For #6 the harness and the recorded hashes exist for this commercial ROM; a small non-commercial test ROM would be better for the repo and is still to do. 360 x 231 per frame also means the 10 MHz dot-clock mode, to be checked against the game's real mode.

## Update 2026-12-03: independent check against Geargrafx (card #7, partly)
- **Method:** `sim/tools/gg_vram_scan.py ROM SIM_VRAM_TXT [FRAMES]` starts Geargrafx 1.8.5 headless (through PCEStudio's `tools/ggmcp.py`), steps one video frame at a time, reads the whole console VRAM (32,768 words) after each frame and counts the words that differ from the simulation's VRAM dump (the 40M-cycle run of the original sources; the patched run gives the same hashes). Same ROM (`game.pce`, not in the repo).
- **Result:** from emulator frame 54 to 58 the difference is **0 of 32,768 words** (5,105 non-zero words in both). Later frames differ by 13 words (the game goes on drawing; the simulation stopped at 0.93 s). So the open-flow GHDL simulation of the core and Geargrafx hold exactly the same VRAM at the same point of the game's boot. That is independent of PCEHeroTN's own code (a different emulator).
- **The check can fail:** with a deliberately corrupted ROM (every 7th byte from `$2000` to `$3FFFF` xor `$55`) the same scan reports **5,105 or 5,106 differing words at every frame** (nothing but a few words drawn). A first corruption attempt (a 16 KB block at `$18000`) changed nothing in the first 70 frames, so it proved nothing and was dropped.
- **Not done for #7:** the card asks for a screenshot comparison; this is a VRAM comparison (stronger for the VDC data, nothing about the video output path or the colour table). A screenshot of Geargrafx against `frame_54.txt`'s picture is still to do, and the VCE palette compare as well. Card #6 also wants one command that runs the harness; today it is the steps in the three updates above.
