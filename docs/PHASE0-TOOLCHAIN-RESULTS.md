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
