#!/bin/sh
# Phase 5 build for the Icepi Zero 45F: the game from the SD card through the MCU (menu, pads), open flow.
#   TN=<PCEHeroTN checkout> sh rtl/prep-core.sh WORK     (once)
#   OSS_CAD=<suite> sh rtl/p5/build_p5.sh WORK            (WORK: no spaces in the path)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$(dirname "$HERE")"); W=$1
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
cd "$W"; mkdir -p p5 hdmi
cp "$HERE"/pcehero_p5_core.vhd "$HERE"/pcehero_p5_top.v "$HERE"/p5.lpf p5/
cp "$REPO"/rtl/p4/pll_p4.v "$REPO"/rtl/p4/pce_rom_sdram3.v "$REPO"/rtl/p4/rom_sdram_wrap.v "$REPO"/rtl/sdram/sdram_cl2_3ch.v p5/
cp "$REPO"/rtl/p7/pce_audio_mix.v p5/; cp "$REPO"/rtl/video/pce_scaler.vhd "$REPO"/rtl/video/pce_video_select.v "$REPO"/rtl/video/pce_osd_mix.v "$REPO"/rtl/video/pce_scanlines.v "$REPO"/rtl/input/pce_button_filter.v "$REPO"/rtl/input/joypad.v "$REPO"/rtl/input/pce_pads.v p5/
cp "$REPO"/rtl/mistle/*.v "$REPO"/rtl/mistle/pcehero_menu.hex p5/; cp "$REPO"/rtl/hdmi/*.sv hdmi/
sv2v -DECP5 hdmi/hdmi_audio_tx.sv hdmi/tmds_channel.sv hdmi/serializer_ecp5_snes.sv hdmi/packet_picker.sv hdmi/packet_assembler.sv hdmi/audio_clock_regeneration_packet.sv hdmi/audio_info_frame.sv hdmi/audio_sample_packet.sv hdmi/auxiliary_video_information_info_frame.sv hdmi/source_product_description_info_frame.sv -w p5/dvi_tx_sv2v.v
CORE=$(cat core.files); TONEDEF=${TONE:+-DPCEHERO_TONE}   # TONE=1: debug build with a 1 kHz test tone in the sound path
cp p5/pcehero_menu.hex .   # sysctrl.v reads pcehero_menu.hex from the folder yosys runs in
yosys -m ghdl -p "read_verilog -sv -DLATTICE $TONEDEF p5/sector_dpram.v p5/pll_p4.v p5/dvi_tx_sv2v.v p5/sdram_cl2_3ch.v p5/pce_rom_sdram3.v p5/rom_sdram_wrap.v p5/mcu_spi.v p5/sysctrl.v p5/hid.v p5/osd_u8g2.v p5/sd_card.v p5/sd_rw.v p5/sdcmd_ctrl.v p5/pce_companion.v p5/pce_osd_mix.v p5/pce_scanlines.v p5/pce_video_select.v p5/pce_audio_mix.v p5/pce_button_filter.v p5/joypad.v p5/pce_pads.v p5/pcehero_p5_top.v; ghdl --std=08 -frelaxed -fsynopsys $CORE p5/pce_scaler.vhd p5/pcehero_p5_core.vhd -e pcehero_p5_core; synth_ecp5 $SYNTHOPT -top pcehero_p5_top -json p5/p5.json; stat" > p5/synth.log
nextpnr-ecp5 --45k --package CABGA256 --speed 8 --json p5/p5.json --lpf p5/p5.lpf --seed ${SEED:-1} --tmg-ripup --textcfg p5/p5.cfg > p5/pnr.log 2>&1
ecppack --compress p5/p5.cfg p5/p5.bit
grep -E "Total LUT4s|Total DFFs|DP16KD:|Max frequency|ERROR" p5/pnr.log | tail -12
