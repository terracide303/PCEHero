# Credits

PCEHero is built on the work of many people. Thank you all. These are ports: the credit belongs to them. I use Claude (an AI) to do the porting work, see [AI-DISCLOSURE.md](AI-DISCLOSURE.md). Licences and per-file origin: [NOTICE](NOTICE).

## The PC Engine core (not stored in this repository, see the README)

- Gregory Estrade (Torlus): [FPGAPCE](https://github.com/Torlus/FPGAPCE), the original PC Engine in an FPGA that all of this comes from. He died in July 2025 ([announcement](https://tinkerdifferent.com/threads/passing-of-gregory-torlus-estrade.4501/)). Every PC Engine core descends from his work.
- The MiSTer TurboGrafx16 core ([MiSTer-devel/TurboGrafx16_MiSTer](https://github.com/MiSTer-devel/TurboGrafx16_MiSTer)): Sorgelig (MiSTer port, Arcade Card), srg320 (the rewritten HuC6280 CPU, the CD-ROM2 unit, the CD drive code and more), greyrogue, Kitrinx and dshadoff. I use its CPU, sound chip, CD-ROM2 unit, Arcade Card and clock logic.
- The MiST TurboGrafx16 core ([mist-devel/TurboGrafx16_FPGA](https://github.com/mist-devel/TurboGrafx16_FPGA)): the MiST developers. I use its video chips (VDC and VCE) and the top level.
- Alastair M. Robinson ([robinsonb5](https://github.com/robinsonb5)): his PC Engine SDRAM controller for MiST and his write-ups on [retroramblings.net](https://retroramblings.net/?p=1635) showed me how to feed the PC Engine fast enough from SDRAM on this kind of board.

## Borrowed parts (stored in this repository)

- SDRAM controller (`rtl/sdram/sdram_cl2_3ch.v`): nand2mario (2024) and m1nl (2026), from MiSTle-Dev's [snescore](https://github.com/MiSTle-Dev/snescore). GPL-3.0. It grew out of the controller of Till Harbaum and Mateusz Nalewajski in [NanoMig](https://github.com/MiSTle-Dev/NanoMig); `rtl/sdram/sdram.sv` is that NanoMig controller.
- On-screen menu, SD card and USB input link (`rtl/mistle/`): Till Harbaum and the [MiSTle-Dev](https://github.com/MiSTle-Dev) project, copied from snescore (GPL-3.0), which has them from [MiSTeryNano](https://github.com/MiSTle-Dev/MiSTeryNano) and NanoMig. The firmware side is [FPGA-Companion](https://github.com/MiSTle-Dev/FPGA-Companion) (Apache-2.0).
- SD card reader (`sd_rw.v`, `sdcmd_ctrl.v`): WangXuan95, [FPGA-SDcard-Reader](https://github.com/WangXuan95/FPGA-SDcard-Reader) (GPL-3.0), with writing added by lfantoniosi in [WonderTANG](https://github.com/lfantoniosi/WonderTANG) (BSD-2-Clause), as they come in snescore.
- HDMI video and sound (`rtl/hdmi/`): Sameer Puri, [hdl-util/hdmi](https://github.com/hdl-util/hdmi), MIT OR Apache-2.0. The ECP5 serializer is from snescore (GPL-3.0); an earlier ECP5 serializer is from my MSXHero.
- The CD drive code for the RP2350 (`firmware/pcecd/support/pcecd/`): the CD drive of MiSTer's TurboGrafx16 core, from [Main_MiSTer](https://github.com/MiSTer-devel/Main_MiSTer) (GPL-3.0), copied unchanged.

## RP2350 firmware

[FPGA-Companion](https://github.com/MiSTle-Dev/FPGA-Companion) by Till Harbaum and MiSTle-Dev, Apache-2.0. This repository only holds my patch for it and the CD drive layer.

## Scanlines

The CRT-Lite scanline effect (`rtl/video/crt_lite_px.v`) is my own (PCEHeroTN / CRTLiteTN), modelled on how a CRT beam spreads.

## Hardware

- The [Icepi Zero](https://github.com/cheyao/icepi-zero) FPGA board (cheyao and the Icepi Zero community).
- The [MiSTle carrier](https://github.com/MiSTle-Dev/Boards/tree/main/icepi_carrier) board by [MiSTle-Dev](https://github.com/MiSTle-Dev).
- The open FPGA toolchain: Yosys with the GHDL plugin, nextpnr-ecp5, Project Trellis, openFPGALoader, Icarus Verilog and GHDL. Geargrafx served as an independent check of the picture in simulation.

The PC Engine and the game titles belong to NEC, Hudson Soft and the game makers. This project has nothing to do with them and contains none of their data.
