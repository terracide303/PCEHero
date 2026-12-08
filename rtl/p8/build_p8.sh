#!/bin/sh
# Phase 8 build for the Icepi Zero 45F: phase 5 plus the CD unit (MiSTer's CD block, CD RAM in SDRAM, the MCU's drive link), open flow.
#   TN=<PCEHeroTN checkout> sh rtl/prep-core.sh WORK     (once; patches 0001-0009)
#   OSS_CAD=<suite> sh rtl/p8/build_p8.sh WORK            (WORK: no spaces in the path)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$(dirname "$HERE")"); W=$1
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
cd "$W"; mkdir -p p8 hdmi cd
cp "$HERE"/pcehero_p8_core.vhd "$HERE"/pcehero_p8_top.v "$HERE"/rom_ram_sdram_wrap8.v "$HERE"/pce_ram_sdram2.v "$HERE"/pce_ram_sdram3.v "$HERE"/pce_ram_sdram4.v "$HERE"/p8.lpf p8/
cp "$REPO"/rtl/p4/pll_p4.v "$REPO"/rtl/p4/pce_rom_sdram3.v "$REPO"/rtl/sdram/sdram_cl2_3ch.v p8/
cp "$REPO"/rtl/p7/pce_audio_mix.v p8/; cp "$REPO"/rtl/video/pce_scaler_crt.vhd "$REPO"/rtl/video/crt_lite_px.v "$REPO"/rtl/video/pce_crtlite_out.v "$REPO"/rtl/video/pce_osd_mix.v "$REPO"/rtl/video/pce_scanlines.v "$REPO"/rtl/input/joypad.v "$REPO"/rtl/input/pce_pads.v p8/
cp "$REPO"/rtl/mistle/*.v "$REPO"/rtl/mistle/pcehero_menu.hex p8/; cp "$REPO"/rtl/hdmi/*.sv hdmi/
# the CD block: MiSTer's (read from the core checkout), with this repo's generic FIFOs in place of the Altera ones
for f in cd SCSI MSM5205; do cp tn/source/mister/cd/$f.vhd cd/; done
cp "$REPO"/rtl/cd/sc_fifo_fwft.vhd "$REPO"/rtl/cd/dc_fifo_fwft.vhd "$REPO"/rtl/cd/SCSI_FIFO.vhd "$REPO"/rtl/cd/CDDA_FIFO.vhd "$REPO"/rtl/cd/CDSUBC_FIFO.vhd "$REPO"/rtl/cd/cd_spi.vhd cd/
cp "$REPO"/rtl/cd/pce_brm.v p8/
sv2v -DECP5 hdmi/hdmi_audio_tx.sv hdmi/tmds_channel.sv hdmi/serializer_ecp5_snes.sv hdmi/packet_picker.sv hdmi/packet_assembler.sv hdmi/audio_clock_regeneration_packet.sv hdmi/audio_info_frame.sv hdmi/audio_sample_packet.sv hdmi/auxiliary_video_information_info_frame.sv hdmi/source_product_description_info_frame.sv -w p8/dvi_tx_sv2v.v
sv2v tn/source/mister/arcade.sv -w p8/arcade.v        # MiSTer's Arcade Card (SystemVerilog, GPL-3) for the open flow; read before the VHDL so that the core's ARCADE_CARD component finds it
CDF="cd/sc_fifo_fwft.vhd cd/dc_fifo_fwft.vhd cd/SCSI_FIFO.vhd cd/CDDA_FIFO.vhd cd/CDSUBC_FIFO.vhd cd/MSM5205.vhd cd/SCSI.vhd cd/cd.vhd"
CORE=$(cat core.files | sed "s# src/core/cd_stub.vhd# $CDF#")
cp p8/pcehero_menu.hex .
yosys -m ghdl -p "read_verilog -sv -DLATTICE -DPCEHERO_BSRAM_4MB $VDEF p8/arcade.v p8/pce_brm.v p8/sector_dpram.v p8/pll_p4.v p8/dvi_tx_sv2v.v p8/sdram_cl2_3ch.v p8/pce_rom_sdram3.v p8/pce_ram_sdram2.v p8/pce_ram_sdram4.v p8/rom_ram_sdram_wrap8.v p8/mcu_spi.v p8/sysctrl.v p8/hid.v p8/osd_u8g2.v p8/sd_card.v p8/sd_rw.v p8/sdcmd_ctrl.v p8/pce_companion.v p8/pce_osd_mix.v p8/crt_lite_px.v p8/pce_crtlite_out.v p8/pce_audio_mix.v p8/joypad.v p8/pce_pads.v p8/pcehero_p8_top.v; ghdl --std=08 -frelaxed -fsynopsys $CORE cd/cd_spi.vhd p8/pce_scaler_crt.vhd p8/pcehero_p8_core.vhd -e pcehero_p8_core; $YOSYS_EXTRA synth_ecp5 -top pcehero_p8_top -json p8/p8.json; stat" > p8/synth.log 2>p8/synth.err || { tail -20 p8/synth.err p8/synth.log; exit 1; }
nextpnr-ecp5 --45k --package CABGA256 --speed 8 --json p8/p8.json --lpf p8/p8.lpf --seed ${SEED:-1} --tmg-ripup --textcfg p8/p8.cfg > p8/pnr.log 2>&1
ecppack --compress p8/p8.cfg p8/p8.bit
grep -E "Total LUT4s|Total DFFs|DP16KD:|Max frequency|ERROR" p8/pnr.log | tail -12
