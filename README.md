# PCEHero - PC Engine / TurboGrafx-16 on the Icepi Zero 45F (source)

Source code (this page) - [Downloads, install guide and photos](https://github.com/terracide303/PCEHero-Release) - [PCEHeroTN, the Tang Nano 20K version](https://github.com/terracide303/PCEHeroTN-Beta)

This repository is the source code of PCEHero. If you only want to play, you don't need it: the bitstream, the RP2350 firmware and the user guide are in [PCEHero-Release](https://github.com/terracide303/PCEHero-Release). This page is for reading the FPGA code, simulating it and building it yourself.

<p align="center"><img src="https://raw.githubusercontent.com/terracide303/PCEHero-Release/main/images/rondo_of_blood.jpg" alt="Photo of a monitor: Rondo of Blood running from CD on PCEHero" width="480"></p>
<p align="center"><em>Rondo of Blood from CD, with the CD music (photo of my monitor).</em></p>

## What it is

PCEHero is a PC Engine / TurboGrafx-16 core for the Lattice ECP5, made for the Icepi Zero 45F (LFE5U-45F). It plays HuCard games, CD-ROM2 games with CD audio and Arcade Card games, and it keeps the saves of CD games. You get HDMI picture and sound, USB gamepads and an on-screen menu.

It is the ECP5 port of PCEHeroTN, the version for the Tang Nano 20K. The PC Engine itself is not mine. It goes back to Torlus's FPGAPCE and the MiSTer and MiST TurboGrafx-16 cores (see [CREDITS.md](CREDITS.md)). What I did is move it to the ECP5 and the open toolchain (Yosys with the GHDL plugin, nextpnr-ecp5, ecppack), and add what the board needs: clocks, an SDRAM path, an HDMI transmitter with sound, a scaler, the link to the RP2350 for menu, SD card and USB, and the CD drive link. The RP2350 runs a changed [FPGA-Companion](https://github.com/MiSTle-Dev/FPGA-Companion). It is not an official MiSTle core.

This repository never contains game ROMs, the System Card, disc images or bitstreams.

## Status

Version 1.0 is out, as a bitstream in PCEHero-Release. These things I have seen working on my board (Icepi Zero 45F on the MiSTle carrier, RP2350): HuCard games, the System Card v3.0 and CD games with CD audio (Rondo of Blood, Garou Densetsu 2 and Special with the Arcade Card), saves of CD games in a `.sav` file next to the `.cue`, CRT-Lite scanlines, USB gamepads and the menu with its Screen, Mixer and Controller pages.

The build on the board and in the release is called p8_pad5_s8. nextpnr reports 42.21 MHz for the system clock against a target of 42.86 MHz, so timing is about 1.5 percent short and the core runs anyway. It uses 56 percent of the logic, 108 of 108 block RAMs and 31 of 72 multipliers (nextpnr numbers of 2026-12-08, see also [docs/dev/HARDWARE-NOTES.md](docs/dev/HARDWARE-NOTES.md)).

Not in 1.0: SuperGrafx, the original MiSTer colours, more than two players, a mouse. For SuperGrafx I did a place-and-route trial on the 45F (HuCard games only, nothing run): it used 92 of 108 block RAMs, about 104 with the full work RAM, and the CD build alone uses 100. So I'm leaving it for a bigger FPGA. A sound problem where the sound sometimes did not start has a fix in the build, but I'm still watching it. I haven't tagged the commit that matches the released bitstream yet.

## Hardware

- Icepi Zero 45F ([cheyao/icepi-zero](https://github.com/cheyao/icepi-zero)), 32 MB SDRAM, HDMI, micro SD
- the MiSTle Icepi carrier ([MiSTle-Dev/Boards](https://github.com/MiSTle-Dev/Boards/tree/main/icepi_carrier)) with an RP2350 (Pico 2) running the PCEHero firmware from PCEHero-Release
- an HDMI screen, a USB gamepad, a micro SD card (FAT32)

## How it is put together

The core is VHDL from the MiSTer and MiST TurboGrafx-16 cores. This repository does not contain it. It holds the patches that make it build in the open flow (`patches/`), and `rtl/prep-core.sh` applies them to a copy of the core sources that you point to with `TN=`. Today that is a checkout of PCEHeroTN, which is still private, so you cannot reproduce the build from this repository alone yet. The Tang Nano release PCEHeroTN-Beta has a source zip, but I haven't checked that it has all the files the CD build needs.

Around the core are my own and borrowed parts: the SDRAM controller from MiSTle-Dev's snescore, the HDMI transmitter from hdl-util/hdmi with a scaler that locks the picture to the console's timing, the FPGA side of the FPGA-Companion link (`rtl/mistle/`), a CD block link (`rtl/cd/`) so the RP2350 can play the part of the drive, and CRT-Lite scanlines. The `rtl/p2` to `rtl/p8` folders are the build phases of the port, each a complete top level that I built and tested before going on. The release is phase 8.

## Build it yourself

You need the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) (Yosys with the GHDL plugin, GHDL, nextpnr-ecp5, sv2v, Project Trellis ecppack, Icarus Verilog) and a PCEHeroTN checkout for the core VHDL. Paths must not contain spaces, because Yosys' ghdl command splits on them.

```sh
TN=/path/to/PCEHeroTN sh rtl/prep-core.sh /tmp/work       # patches 0001 to 0011 applied to a copy of the core
OSS_CAD=/path/to/oss-cad-suite sh rtl/p8/build_p8.sh /tmp/work    # synthesis, nextpnr (SEED=n for another seed), ecppack
openFPGALoader -b icepi-zero --write-flash /tmp/work/p8/p8.bit
```

Timing is seed luck. The core's longest path is the HuC6280 microcode RAM into the address logic, and most seeds end between 41 and 43 MHz against 42.86. `rtl/mkseeds.sh` runs several seeds; it was written for my machine, read it before using it. Notes on the board, loading and timing are in [docs/dev/HARDWARE-NOTES.md](docs/dev/HARDWARE-NOTES.md), and the CD design is in [docs/dev/CD-DESIGN.md](docs/dev/CD-DESIGN.md).

The RP2350 firmware is FPGA-Companion at commit 47ca358 plus the CD drive: `sh firmware/apply.sh /path/to/FPGA-Companion`, then a normal Pico SDK build for the PICO2 board. The drive code of MiSTer's TurboGrafx-16 CD is inside, unchanged. `make -C firmware/pcecd/host test` runs the drive code on a PC against a generated disc.

### Simulation

```sh
TN=/path/to/PCEHeroTN OSS_CAD=/path/to/oss-cad-suite sh sim/run-sim.sh    # core + test ROM in GHDL, one hash per video frame
sh sim/run-all-quick.sh                                                    # all the quick checks, including negative controls
```

`sim/run-all-quick.sh` needs a few environment variables (TN, OSS_CAD, SPACE_FREE_SUITE, WORK; see [sim/README.md](sim/README.md)) and takes about two hours. My last full run gave 37 passes and 15 expected failures, the expected failures being the negative controls that must fail. The test ROMs in `sim/testrom/` are my own, made by the scripts next to them. A passing simulation is not hardware proof; what I have seen on the board is in Status.

## Repository map

| Path | What |
|---|---|
| `rtl/p2` to `rtl/p8` | the build phases; `p8` is the release top (core, CD, Arcade Card, SDRAM, HDMI, menu link) |
| `rtl/cd/` | the link between MiSTer's CD block and the RP2350 (`cd_spi`), generic FIFOs, backup memory |
| `rtl/mistle/` | the FPGA side of the FPGA-Companion link (SPI, SD card, OSD, system control, HID) |
| `rtl/sdram/`, `rtl/hdmi/`, `rtl/video/`, `rtl/input/` | SDRAM controller, HDMI transmitter with audio, scaler and scanlines, gamepad logic |
| `patches/` | patches that make the MiSTer/MiST VHDL build in the open flow |
| `firmware/` | the CD drive for the RP2350 and the patch for FPGA-Companion |
| `sim/` | testbenches, test ROMs, recorded results, the one-command scripts |
| `licenses/` | licence texts of the third-party code (see [NOTICE](NOTICE)) |
| `docs/dev/` | developer documentation: CD design, hardware notes, toolchain measurements; index in [docs/dev/README.md](docs/dev/README.md) |

## Contributing

Bug reports and pull requests are welcome, and so are test results: which game, which build, what you saw. Please say what you tested on a real board and what only in simulation. Never add ROMs, the System Card, disc images or bitstreams. Keep the licence headers of third-party files and add new third-party code to [NOTICE](NOTICE). If AI helped with your change, a `Co-Authored-By` line in the commit is appreciated, as in this repository.

## Licence

GPL-3.0, see [LICENSE](LICENSE). The third-party parts and their licences are listed in [NOTICE](NOTICE). One thing is not settled: the original PC Engine core goes back to Torlus's FPGAPCE, which has no licence file, and the MiSTer and MiST cores built on it carry licence headers in only a few files. [NOTICE](NOTICE) says what I found. The PC Engine, the System Card and the games belong to NEC, Hudson Soft and the game makers; this project has nothing to do with them and contains none of their data.

## Credits

Above all Gregory Estrade (Torlus), whose FPGAPCE every PC Engine core comes from, the people behind the MiSTer and MiST TurboGrafx-16 cores, Alastair M. Robinson, Till Harbaum and the MiSTle-Dev developers, nand2mario and m1nl, WangXuan95, lfantoniosi and Sameer Puri. Everyone is in [CREDITS.md](CREDITS.md).

If it helps you, a coffee on [Ko-fi](https://ko-fi.com/terracide) helps me keep going. There is also a Discord for the PC Engine FPGA community: https://discord.gg/zsYdGqHXS

---

## AI disclosure

These are ports. I did not invent any of this. The PC Engine core grows from [Torlus's FPGAPCE](https://github.com/Torlus/FPGAPCE), the [MiSTer TurboGrafx16 core](https://github.com/MiSTer-devel/TurboGrafx16_MiSTer) and the [MiST TurboGrafx16 core](https://github.com/mist-devel/TurboGrafx16_FPGA); the framework, menu and firmware belong to [MiSTle-Dev](https://github.com/MiSTle-Dev) and Till Harbaum and the people behind FPGA-Companion; the PC Engine and its games are NEC's, Hudson's and the game makers'. I stand on the shoulders of giants, and all the credit goes to them (see [CREDITS.md](CREDITS.md)). My part is to bring their work to one more platform, the Icepi Zero 45F.

I use Claude, Anthropic's AI (through Claude Code), wherever I can to get more cores onto this platform. Claude wrote most of the code, the tests and these pages: by my estimate roughly 80% of the work. I decide what gets built, I run the builds on real hardware, I test as well as I can, and I correct what is wrong. I say that something works only when I have seen it work on my board, and the [Status](#status) section keeps what I have seen apart from what I have not. AI-written code can contain mistakes that I did not catch, so please tell me when something is wrong.

The commits show how much Claude did. Of the 171 commits that existed when this page was written, 167 carry a `Co-Authored-By: Claude` line; the other four only changed notes. Full text: [AI-DISCLOSURE.md](AI-DISCLOSURE.md).
