#!/bin/sh
# HDMI sound test (colour bars + tone, no core) for the Icepi Zero 45F. From the repo root, in a folder without spaces for the work files:
#   OSS_CAD=<suite> SEED=1 sh rtl/p7/build_audio_tone.sh WORK     -> WORK/p7t/audio_tone.bit
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$(dirname "$HERE")"); W=$1
export PATH="$OSS_CAD/bin:$PATH"; mkdir -p "$W/p7t"; cd "$W/p7t"
cp "$REPO"/rtl/hdmi/*.sv . ; cp "$REPO"/rtl/p4/pll_p4.v "$REPO"/rtl/p7/pce_audio_mix.v "$REPO"/rtl/video/pce_video_select.v "$HERE"/audio_tone_top.v "$HERE"/audio_tone.lpf .
sv2v -DECP5 hdmi_audio_tx.sv tmds_channel.sv serializer_ecp5_snes.sv packet_picker.sv packet_assembler.sv audio_clock_regeneration_packet.sv audio_info_frame.sv audio_sample_packet.sv auxiliary_video_information_info_frame.sv source_product_description_info_frame.sv -w dvi_tx_sv2v.v
yosys -q -p "read_verilog -sv pll_p4.v dvi_tx_sv2v.v pce_audio_mix.v pce_video_select.v audio_tone_top.v; synth_ecp5 -top audio_tone_top -json t.json; stat" > synth.log
nextpnr-ecp5 --45k --package CABGA256 --speed 8 --json t.json --lpf audio_tone.lpf --seed ${SEED:-1} --tmg-ripup --textcfg t.cfg > pnr.log 2>&1
ecppack --compress t.cfg audio_tone.bit
grep -E "Total LUT4s|DP16KD:|Max frequency|ERROR" pnr.log | tail -6
