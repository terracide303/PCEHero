# rtl/mistle: origin and licence

Copied on 2026-12-03 from MiSTle-Dev/snescore (GPL-3.0), `src/mistle/` and `src/icepi-zero-xl/sector_dpram.v`: the FPGA side of the MiSTle FPGA Companion
(the RP2040/RP2350 MCU on the IcePi Zero 45F carrier) as it runs on this board in snescore and MiniMig.

| file | role | change |
|---|---|---|
| `mcu_spi.v` | SPI target, MODE 1, splits the byte stream into the targets | none |
| `sysctrl.v` | SYS target: status, buttons, interrupts, variables set from the menu (`R` = reset), menu XML read-out (command 8) | menu ROM file named `pcehero_menu.hex` instead of `snes_xml.hex` |
| `hid.v` | HID target: gamepad bits from the MCU's USB host | none |
| `osd_u8g2.v` | OSD target: 128 x 64 one-bit overlay, drawn by the MCU | `hpixD = hpix` (was `hpix+1`), see the file |
| `sd_card.v`, `sd_rw.v`, `sdcmd_ctrl.v` | SD card engine, shared between the MCU's file system and the core | none |
| `sector_dpram.v` | Diamond (SCUBA) netlist of the 512-byte sector RAM, one DP16KD | none; **needed**: the inferred version (`-DINFER_DPRAM`) turned into 20,000 LUTs of registers in yosys |
| `pce_companion.v` | PCEHero's glue, derived from snescore's `companion.v` | SNES header search removed; streams the HuCard bytes (optional 512-byte header skipped) |
| `pcehero.xml`, `pcehero_menu.hex` | the menu the MCU shows (file selector for `.pce`, reset); `make_menu_hex.py` builds the hex (gzip, as FPGA-Companion's `sys_get_config()` expects) | new |
| `tb_companion_spi.v`, `sim_companion_spi.sh` | the MCU's start-up handshake in simulation | new |
