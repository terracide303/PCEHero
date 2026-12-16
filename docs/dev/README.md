# Developer documentation

User guides (install, menu, controls, games) are in [PCEHero-Release](https://github.com/terracide303/PCEHero-Release). The project page is the [README](../../README.md).

| File | What |
|---|---|
| [CD-DESIGN.md](CD-DESIGN.md) | How the CD-ROM2 and Arcade Card support is built: the drive in the RP2350 firmware, the link to the FPGA, memory layout, backup memory, tests |
| [HARDWARE-NOTES.md](HARDWARE-NOTES.md) | The Icepi Zero 45F and its carrier, loading and flashing, the RP2350 firmware build, HDMI start-up behaviour, timing and seeds |
| [PHASE0-TOOLCHAIN-RESULTS.md](PHASE0-TOOLCHAIN-RESULTS.md) | What the open flow (Yosys with GHDL, nextpnr-ecp5) did with the PC Engine VHDL, step by step, with numbers. It is a log, with the oldest entries first |
| [PHASE0-BASELINE.md](PHASE0-BASELINE.md) | Resource and fmax numbers read from the Tang Nano version's build reports |
| [phase0-core-file-list.txt](phase0-core-file-list.txt) | The list of the core's source files |

Scripts and tests are in `rtl/`, `sim/` and `firmware/`. Each has a usage line at the top. The licences of the code the port starts from are listed in [NOTICE](../../NOTICE).

Earlier working notes (plans, a board log, decisions) are no longer in the current tree. They are still in the history of this repository.
