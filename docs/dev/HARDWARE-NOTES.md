# Hardware and build notes

What a reader needs to build the core, load it on an Icepi Zero 45F and know why some parts are the way they are. How each part was measured is given where it matters. Anything marked as read from files or reasoned out was not measured on the board.

## The board

- Icepi Zero 45F on the MiSTle Icepi carrier. The JTAG chip reports idcode 0x41112043, an LFE5U-45 without SERDES. Use `nextpnr-ecp5 --45k`. With `--um5g-45k` the bitstream carries another idcode (0x81112043) and openFPGALoader refuses it. The same netlist also gives about 15 percent lower fmax with `--45k` than with `--um5g-45k`, so numbers from builds with the wrong flag look better than they are.
- The FT231X (JTAG and UART) is wired to the USB-C port nearest the HDMI socket. This is read from the board's schematics (revisions v1.0 to v1.4 of cheyao/icepi-zero), and it is also the port I use. The other two USB-C ports belong to the FPGA, for pads and keyboards.
- Load with `openFPGALoader -b icepi-zero --write-flash file.bit`. The flash is a Winbond W25Q128 (16 MB). A load to SRAM with `-m` is gone at power-off and shows the old flash content afterwards, which gave me a wrong reading once, so I write to flash.
- Buttons (from the board's `.lpf` files): SW0 on pin C4 is the reset, active low. SW1 on pin C5 opens the menu. Both are to GND with the internal pull-up. The UART is on K15 at 115200 8N1. The menu also opens with F12 on a keyboard or Select plus Start on pad 1. `rtl/input/pce_button_filter.v` debounces both buttons for 24 ms, ignores a button that is already pressed at power-on until it has been released once, and drops a press longer than 12.5 s.
- SDRAM pins A11 on B5 and A12 on A4. The SDRAM memtest (`rtl/p4/`, 85.7 MHz SDRAM clock) ran 1,608 passes in 20 s with no failures, over 8 MB of bank 0. Banks 1 to 3 and the full 32 MB were not covered by that run.
- Pin numbers and polarities come from the working MiSTle-Dev ports for the Icepi Zero XL (MiniMig and snescore). The HDMI pads are LVCMOS33D with only the P pins listed, as in those ports.

## The RP2350 firmware

The carrier's RP2350 runs FPGA-Companion built for the PICO2 board. Hold SW1 (BOOTSEL) while plugging the USB-C port J2 into the computer. A drive named RP2350 appears. Copy the `.uf2` to it and the board restarts. The IcePi must sit on the carrier, because the RP2350 takes its 3.3 V from it.

Build: `sh firmware/apply.sh /path/to/FPGA-Companion` (commit 47ca358, with its submodules), then cmake with `-DBOARD=PICO2` in `src/rp2040`, with the Pico SDK (2.2.0 here) and FreeRTOS-Kernel paths set. FPGA-Companion needs TinyUSB 2.0 or newer. The SDK's own TinyUSB was too old, so I use a private copy of the SDK with `lib/tinyusb` at tag 0.20.0 and Pico-PIO-USB checked out. Build in a folder without spaces. The result is about 1.86 MB of flash and, with the CD drive, 344 KB of the 520 KB RAM.

## Video and HDMI sound

The core's own raster is locked to the console, but the monitor must see a steady stream from the first clock. Three things came out of finding why the HDMI sound was silent for a long time:

- The HDMI transmitter must never see a stream without sync pulses. While the core is held in reset, its raster counters still run and make a few stray vsync pulses. If the video selector takes those for a picture and then falls back to the colour bars, the monitor settles into a no-sound state. `rtl/video/pce_video_select.v` therefore starts in the no-picture state with colour bars from the first clock, and in `pcehero_p5_top.v` the core's vsync is forced high while the core is held (`core_ok`). With both changes the sound works with a game on my monitor.
- `rtl/video/pce_scaler.vhd` keeps one output raster running for ever (910 x 525 clocks, 720 x 480 active, at a 28.571 MHz pixel clock) and re-aligns its read position whenever the console's line phase changes. Before that, a game restart left torn rows, and the raster stopped at a game change.
- The pixel clock of 28.571 MHz is 5.8 percent above the standard 27 MHz and the raster is 910 clocks wide instead of 858. My monitor shows it and plays the sound. I have not tested other displays or AV receivers.

The ROM adapter (`rtl/p4/pce_rom_sdram3.v`) has a 64-word cache. It is cleared while a new image streams in. Before that fix a second or third game could run stale code from the first one (`sh rtl/p4/sim_rom_reload.sh` reproduces it).

## Timing

The critical path of every build is inside the HuC6280 core: the micro-code RAM into the address logic. nextpnr (with `--tmg-ripup` and many seeds) ends between 41 and 43 MHz against 42.86 MHz for `clk_sys`, and passing is a matter of seed (`SEED=n` for the netlist, `--seed n` for nextpnr, `rtl/mkseeds.sh` for several at once). The release build `p8_pad5_s8` reports 42.21 MHz at the 42.86 target, with 56 percent of the logic, 108 of 108 block RAMs and 31 of 72 multipliers (nextpnr numbers of 2026-12-08).

I think a build that is up to a few percent short is harmless in practice, for this reason. The core's registers are written only when the CPU clock enable is high, one `clk_sys` in six at 7.16 MHz, so those paths have six clock periods in reality, while nextpnr checks them as single-cycle paths. The paths that really are single-cycle (video, SDRAM controller, ROM adapter, HDMI) pass in the same runs. Builds 0.5 and 0.9 percent short have run games at full speed on my board. This is reasoning backed by that experience, not a measurement, and a multicycle constraint for those registers (`--sdc`) is not tried. The nextpnr runs use `--speed 8`. The board's chip may be speed grade 6 (the board files name the 25F part with grade 6), which I have not confirmed from the marking.

## HuCard mapping

`sim/check-rom-map.sh` compares the core's ROM page map with Geargrafx for HuCards of 256, 384 and 768 KB and 2.5 MB (SF2 banking, four latch values), using my own tagged-bank test ROMs. They agree. For 512 KB they differ: the core repeats the whole 512 KB at pages `$40` to `$7F` (MiSTer's table), while Geargrafx and Mednafen show the last 256 KB there. I left it as it is.
