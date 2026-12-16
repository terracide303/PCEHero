# How the CD-ROM2 and Arcade Card support is built

This describes the design as it is in the repository. It covers the drive, the link between the drive and the FPGA, the memory layout, the sound path, the Arcade Card, the backup memory and the tests. Nothing here is a plan. What I have seen working on the board is in the Status section of the [README](../../README.md).

## Where the drive lives

The core's CD block (`cd.vhd`, `SCSI.vhd`, `MSM5205.vhd`, from the MiSTer TurboGrafx-16 core) talks SCSI to a drive. On MiSTer the drive is software on the ARM side, reached through `hps_ext.v`. I did the same: the drive runs on the RP2350 of the carrier board, as an addition to FPGA-Companion (`firmware/`). The other option was a small state machine in the FPGA that answers the SCSI commands. I did not build it.

The drive code is MiSTer's own, copied unchanged: `pcecdd.cpp`, `pcecd.h` and `seektime.cpp` from Main_MiSTer commit f47acd3 (GPL-3). It answers nine SCSI commands (TEST UNIT READY, REQUEST SENSE, READ(6), MODE SELECT(6) and the NEC commands SAPSP, SAPEP, PAUSE, READ SUBQ, GET DIR INFO). It reads the `.cue` with its `.bin` or `.wav` tracks, builds the table of contents, generates the subcode Q channel, models the seek time and delivers sectors at the single speed rate of 75 sectors per second. CHD is switched off in the firmware, and archives (7z, zip) are not read: unpack them first.

A small layer replaces MiSTer's file, timer and SPI calls: `firmware/pcecd/` has `cd.h`, `file_io.h`, `user_io.h`, `pcecd_poll.cpp` (MiSTer's poll function with the timer as a parameter), `pcecd_link.cpp` (FatFs files and the SPI link) and `shim_host.cpp` for the PC build. `firmware/apply.sh` applies `firmware/fpga-companion-pcecd.patch` to a checkout of FPGA-Companion at commit 47ca358. The patch adds the CD drive as file selector index 7 (`.cue`), a FreeRTOS task that runs the poll every millisecond and is woken by interrupt bit 4, and the start-up code. `PCECD_MAX_TRACKS` is 99, the CD maximum, and the `.cue` text buffer is cut from 100 KB to 16 KB by `apply.sh` to save RAM.

## The link to the FPGA

The CD block is reached through SPI target 5 of the FPGA-Companion link, implemented in `rtl/cd/cd_spi.vhd`. There are these commands:

- GET returns a request counter and 14 bytes: the 96-bit SCSI command word and the event type (new command, MODE SELECT data, ready for the next sector, reset). The interrupt line stays up while a request is unread.
- SET carries the answer: status, message, the 80-bit subcode and info word, and the info-request and region flags.
- DATA carries the sector stream. Every message starts with a 16-bit header word, with the data-mode flag in bit 15 and the length in bits 14 to 0, and then that many bytes. Channel 2 is data sectors (2,048 bytes), channel 3 is CD audio (2,352 bytes), channel 4 is subcode (98 bytes).
- STATUS reports the FIFO flag and, since the backup memory was added, the dirty flag in bit 1.
- ENABLE (command 4) switches the CD unit on or off, and bit 1 of its byte switches the Arcade Card. The firmware sends it when a `.cue` is mounted or ejected. The top level also switches the unit off whenever a HuCard or System Card image starts to stream, so the order is System Card first, then the `.cue`. ENABLE is handled in its own process so that it works while the core is in reset.

The CD block has no flow control for audio. A full CD-DA FIFO of 4,096 samples drops incoming samples, and `cd_spi` ties the half-full flag low, so the firmware cannot slow down. That is why the CD-DA sample clock has to be exact. The CD block's clock constants assume MiSTer's 42.954545 MHz system clock. Here `clk_sys` is 42.857143 MHz, which made the CD-DA clock about 44,000 Hz instead of 44,100. `patches/0011-cd-clock-constants.patch` changes the two constants (429545 to 428571 and 42954545 to 42857143), and `sim/run-cd-core-sim.sh play` checks the sample spacing (22.676 microseconds).

## Memory

All of the memory below is in the 32 MB SDRAM except the work RAM and the backup memory. The block RAM is the tight resource: the plain CD build uses 100 of the 108 blocks, and the release build (phase 8) uses all 108.

- The System Card ROM is loaded like a HuCard.
- CD RAM (64 KB, 256 KB with the Super System Card) is served from the SDRAM by `pce_ram_sdram.v` (phase 6) and `pce_ram_sdram2.v` / `pce_ram_sdram3.v` (phase 8). The CPU waits on each access. Phase 8 puts a 64-word direct-mapped read cache in front of it, tagged by region, with prefetch on sequential reads and write-through. Code running from CD RAM runs at full speed from the cache; in simulation the cache cut the wait for code-like traffic by 59 percent. It costs about 6,000 LUT4.
- The ADPCM RAM is the CD block's own internal RAM.
- Arcade Card RAM (2 MB) uses the RV window of snescore's SDRAM controller (`rtl/sdram/sdram_cl2_3ch.v`, bank 1 offset 0x200000). The BSRAM window that holds CD RAM was at offset 0x300000, which overlaps the upper half of the RV window, so the build defines `PCEHERO_BSRAM_4MB`, which moves BSRAM to offset 0x400000. Without the define nothing changes for phases 4 to 6. The client takes 22 address bits: bit 21 set selects CD RAM, clear selects card RAM. The RV port gives no done toggle, so the client waits `RV_WAIT` clocks after the acknowledge. 4 is used; 3 is the least that works in simulation.
- One thing to know if you write a RAM client: the Arcade Card advances its address register while a CPU cycle is running, so a client that looks at `ext_a` late in the cycle reads the next address. The clients take address and data in the first clock of an access and hold them.

## Sound

Sound leaves through the HDMI cable, 48 kHz stereo 16 bit. `rtl/hdmi/hdmi_audio_tx.sv` uses hdl-util's packet logic on the scaler's own raster (910 clocks per line). `pce_audio_mix.v` adds the PSG, CD-DA and ADPCM. The levels are halved and clamped and have not been tuned. See [HARDWARE-NOTES.md](HARDWARE-NOTES.md) for what the monitor needs at power-up.

## Arcade Card

The card is four ports at `$1A00` to `$1AFF` with base, offset and increment registers, shift and rotate, and a 2 MB RAM. MiSTer's `arcade.sv` is read through sv2v before the VHDL and yosys binds it to the core's `ARCADE_CARD` component, using the generic `WITH_AC` from patch 0009. In the whole-core simulation a card access costs about 11 `clk_sys` clocks and a block copy through the card runs about three times slower than on the real card. The shift/rotate registers and the other three ports have not been tested in simulation. The release build runs Arcade Card games on the board.

## Backup memory

The core's backup memory (page `$F7`, enabled by the CD unit) is 2 KB. There are no block RAMs left, so `rtl/cd/pce_brm.v` builds it as LUT RAM: two copies written together, one read by the core and one by the RP2350, with registered reads. It costs about 4,400 LUT equivalents. A dirty flag is set by the core's writes and cleared when the RP2350 starts reading.

`cd_spi` has command 5 (BRM_SET: address low, address high, then data bytes) and command 6 (BRM_GET: a dummy byte, then bytes from the pointer). The firmware (`pce_brm_*` in `pcecd_poll.cpp`) loads `<cue name>.sav` next to the `.cue` when a disc is mounted, looks at the dirty flag every 100 ms, saves 1 second after the first change, and saves again on eject. There is one memory per disc, as on MiSTer. A short `.sav` is padded and a missing one starts as zeros. HuCard saves (such as the Populous mapper) are not done.

## Tests

- `make -C firmware/pcecd/host test` runs MiSTer's drive code on a PC against a generated disc (data and audio tracks), then the backup memory logic against a model of the FPGA. `make -C firmware/pcecd/host realdisc DISC=/path/game.cue` mounts a real disc and prints its track table. No disc data is in the repository.
- `rtl/cd/sim_cd_spi.sh` tests `cd_spi` against a byte-level model of the RP2350. `rtl/cd/sim_cd_scsi.sh` tests the whole CD path with a CPU model that does what the System Card BIOS does at `$1800` to `$1802`: TEST UNIT READY, GET DIR INFO, READ(6) of two sectors and CD audio.
- `sim/run-cd-core-sim.sh` runs the real HuC6280 in the CD core with my own test program (no System Card and no game): TEST UNIT READY and CD RAM, a READ(6) sector, CD-DA play, the PSG.
- `sim/run-cd-sdram-sim.sh` and `sim/run-ac-sdram-sim.sh` run the core as a yosys netlist under Icarus Verilog with the real RAM clients and SDRAM controller: CD RAM, ADPCM load and play, ADPCM by DMA, the Arcade Card, the backup memory. They use the netlist flow because `cd.vhd` has registers without a reset value (`DMA_WRITE_PEND`, `R180E_7_4`). In GHDL they start as `'U'` and the write-pending bit never clears. In an FPGA they start as 0. The same applies to the VDC's busy flag.
- Every test that has a negative control says so in its script, and `sim/run-all-quick.sh` expects those to fail.

## Notes for anyone changing this

- `sim_cd_spi.sh` and `sim_cd_scsi.sh` once ran an old binary after a compile error. They stop on a compile error now.
- MiSTer's CD-DA volume stage gives 1023/1024 of each sample at full volume. A sample of 1000 comes out as 999. That is in `cd.vhd` and not a bug of this port.
- The CD sector rate is single speed: 150 KB/s for data, 176 KB/s for audio. The RP2350 reads the image through FatFs over the same SPI link that the FPGA's SD engine uses, which is the part to watch if you change the link.
