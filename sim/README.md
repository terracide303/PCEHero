# sim/: run the core without any vendor tool

One command builds PCEHeroTN's VHDL core with GHDL, runs a ROM in the testbench and prints one SHA-256 per video frame:

    TN=/path/to/PCEHeroTN OSS_CAD=/path/to/oss-cad-suite sh sim/run-sim.sh            # patched core (block-RAM version), the repo's test picture
    TN=... OSS_CAD=... sh sim/run-sim.sh -o                                           # original PCEHeroTN sources, for comparison
    sh sim/run-sim.sh -r other.pce -c 20000000 -w /some/folder                         # another ROM, more cycles, other work folder

About one minute per million `clk_sys` cycles on the Mac; 4,500,000 cycles (the default) show 5 full frames.
The core sources stay in PCEHeroTN; this repo holds only the patches (`patches/0002` to `0006`, `patches/sdpram.vhd`) and the testbench.

- `testrom/pcehero-testpic.pce`: our own 8 KB test ROM (original code, no commercial game). `testrom/make_pic_rom.py` makes it: sixteen colour bars, a checker and a gradient tile (all four bit planes), eight overlapping sprites. It loads 1,408 words into VRAM (map, tiles, sprite patterns, sprite table), then loops.
- `tools/gg_screenshot_compare.py ROM sim/frames/frame_N.txt`: runs the same ROM in Geargrafx (headless, via PCEStudio's `tools/ggmcp.py`, folder in `GGMCP_DIR`) and compares its screenshot pixel by pixel with a simulated frame. Exit 0 only when no pixel differs.
- `tools/gg_vram_scan.py` compares the whole VRAM against a simulation dump; `tools/frames2png.py` makes PNGs and hashes from `sim/frames/`.
- `results/`: the recorded hashes and comparisons (see `docs/dev/PHASE0-TOOLCHAIN-RESULTS.md`). `results/testpic/` holds the test-picture run.

Gotchas: run GHDL with `--ieee-asserts=disable` (otherwise a metavalue warning every cycle fills the disk); GHDL-llvm cannot run processes that read internal signals by external name, so those were removed from the testbench copy; paths with spaces break yosys (the harness only needs relative names inside its work folder).
