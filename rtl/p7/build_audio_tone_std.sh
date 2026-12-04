#!/bin/sh
# HDMI sound test at the standard 480p60 timing (27 MHz, hdl-util hdmi.sv). From the repo root:
#   OSS_CAD=<suite> SEED=1 sh rtl/p7/build_audio_tone_std.sh WORK     -> WORK/p7ts/audio_tone_std.bit
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$(dirname "$HERE")"); W=$1
export PATH="$OSS_CAD/bin:$PATH"; mkdir -p "$W/p7ts"; cd "$W/p7ts"
cp "$REPO"/rtl/hdmi/*.sv . ; cp "$REPO"/rtl/p3/pll_hdmi.v "$HERE"/audio_tone_std_top.v "$HERE"/audio_tone_std.lpf .
sv2v -DECP5 hdmi.sv tmds_channel.sv serializer_ecp5_snes.sv packet_picker.sv packet_assembler.sv audio_clock_regeneration_packet.sv audio_info_frame.sv audio_sample_packet.sv auxiliary_video_information_info_frame.sv source_product_description_info_frame.sv -w dvi_tx_sv2v.v
yosys -q -p "read_verilog -sv pll_hdmi.v dvi_tx_sv2v.v audio_tone_std_top.v; synth_ecp5 -top audio_tone_std_top -json t.json; stat" > synth.log
nextpnr-ecp5 --45k --package CABGA256 --speed 8 --json t.json --lpf audio_tone_std.lpf --seed ${SEED:-1} --tmg-ripup --textcfg t.cfg > pnr.log 2>&1
ecppack --compress t.cfg audio_tone_std.bit
grep -E "Total LUT4s|DP16KD:|Max frequency|ERROR" pnr.log | tail -6
