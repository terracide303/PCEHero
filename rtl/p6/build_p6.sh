#!/bin/sh
# Phase 6 build for the Icepi Zero 45F: phase 5 plus the CD unit (MiSTer's CD block, CD RAM in SDRAM, the MCU's drive link), open flow.
#   TN=<PCEHeroTN checkout> sh rtl/prep-core.sh WORK     (once; patches 0001-0009)
#   OSS_CAD=<suite> sh rtl/p6/build_p6.sh WORK            (WORK: no spaces in the path)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$(dirname "$HERE")"); W=$1
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
cd "$W"; mkdir -p p6 hdmi cd
cp "$HERE"/pcehero_p6_core.vhd "$HERE"/pcehero_p6_top.v "$HERE"/rom_ram_sdram_wrap.v "$REPO"/rtl/p8/pce_ram_sdram4.v "$HERE"/p6.lpf p6/
cp "$REPO"/rtl/p4/pll_p4.v "$REPO"/rtl/p4/pce_rom_sdram3.v "$REPO"/rtl/sdram/sdram_cl2_3ch.v p6/
cp "$REPO"/rtl/p7/pce_audio_mix.v p6/; cp "$REPO"/rtl/video/pce_scaler_crt.vhd "$REPO"/rtl/video/crt_lite_px.v "$REPO"/rtl/video/pce_crtlite_out.v "$REPO"/rtl/video/pce_osd_mix.v "$REPO"/rtl/video/pce_scanlines.v "$REPO"/rtl/input/joypad.v "$REPO"/rtl/input/pce_pads.v p6/
cp "$REPO"/rtl/mistle/*.v "$REPO"/rtl/mistle/pcehero_menu.hex p6/; cp "$REPO"/rtl/hdmi/*.sv hdmi/
# the CD block: MiSTer's (read from the core checkout), with this repo's generic FIFOs in place of the Altera ones
for f in cd SCSI MSM5205; do cp tn/source/mister/cd/$f.vhd cd/; done
cp "$REPO"/rtl/cd/sc_fifo_fwft.vhd "$REPO"/rtl/cd/dc_fifo_fwft.vhd "$REPO"/rtl/cd/SCSI_FIFO.vhd "$REPO"/rtl/cd/CDDA_FIFO.vhd "$REPO"/rtl/cd/CDSUBC_FIFO.vhd "$REPO"/rtl/cd/cd_spi.vhd cd/
cp "$REPO"/rtl/cd/pce_brm.v p6/
sv2v -DECP5 hdmi/hdmi_audio_tx.sv hdmi/tmds_channel.sv hdmi/serializer_ecp5_snes.sv hdmi/packet_picker.sv hdmi/packet_assembler.sv hdmi/audio_clock_regeneration_packet.sv hdmi/audio_info_frame.sv hdmi/audio_sample_packet.sv hdmi/auxiliary_video_information_info_frame.sv hdmi/source_product_description_info_frame.sv -w p6/dvi_tx_sv2v.v
CDF="cd/sc_fifo_fwft.vhd cd/dc_fifo_fwft.vhd cd/SCSI_FIFO.vhd cd/CDDA_FIFO.vhd cd/CDSUBC_FIFO.vhd cd/MSM5205.vhd cd/SCSI.vhd cd/cd.vhd"
CORE=$(cat core.files | sed "s# src/core/cd_stub.vhd# $CDF#")
cp p6/pcehero_menu.hex .
yosys -m ghdl -p "read_verilog -sv -DLATTICE $VDEF p6/pce_brm.v p6/sector_dpram.v p6/pll_p4.v p6/dvi_tx_sv2v.v p6/sdram_cl2_3ch.v p6/pce_rom_sdram3.v p6/pce_ram_sdram4.v p6/rom_ram_sdram_wrap.v p6/mcu_spi.v p6/sysctrl.v p6/hid.v p6/osd_u8g2.v p6/sd_card.v p6/sd_rw.v p6/sdcmd_ctrl.v p6/pce_companion.v p6/pce_osd_mix.v p6/crt_lite_px.v p6/pce_crtlite_out.v p6/pce_audio_mix.v p6/joypad.v p6/pce_pads.v p6/pcehero_p6_top.v; ghdl --std=08 -frelaxed -fsynopsys $CORE cd/cd_spi.vhd p6/pce_scaler_crt.vhd p6/pcehero_p6_core.vhd -e pcehero_p6_core; $YOSYS_EXTRA synth_ecp5 -top pcehero_p6_top -json p6/p6.json; stat" > p6/synth.log 2>p6/synth.err || { tail -20 p6/synth.err p6/synth.log; exit 1; }
nextpnr-ecp5 --45k --package CABGA256 --speed 8 --json p6/p6.json --lpf p6/p6.lpf --seed ${SEED:-1} --tmg-ripup --textcfg p6/p6.cfg > p6/pnr.log 2>&1
ecppack --compress p6/p6.cfg p6/p6.bit
grep -E "Total LUT4s|Total DFFs|DP16KD:|Max frequency|ERROR" p6/pnr.log | tail -12
