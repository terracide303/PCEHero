#!/bin/sh
# HDMI sound test with the standard 858 x 525 raster at OUR 28.571 MHz pixel clock (hdl-util hdmi.sv). From the repo root:
#   OSS_CAD=<suite> SEED=1 sh rtl/p7/build_audio_tone_mux.sh WORK     -> WORK/p7tmux/audio_tone_mux.bit
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$(dirname "$HERE")"); W=$1
export PATH="$OSS_CAD/bin:$PATH"; mkdir -p "$W/p7tmux"; cd "$W/p7tmux"
cp "$REPO"/rtl/hdmi/*.sv . ; cp "$REPO"/rtl/p4/pll_p4.v "$HERE"/audio_tone_mux_top.v "$HERE"/audio_tone_mux.lpf .
sed 's/frame_width = 858;/frame_width = 910;/; s/^module hdmi *$/module hdmi_910/' hdmi.sv > hdmi_910.sv
sv2v -DECP5 hdmi_910.sv hdmi_audio_tx.sv tmds_channel.sv serializer_ecp5_snes.sv packet_picker.sv packet_assembler.sv audio_clock_regeneration_packet.sv audio_info_frame.sv audio_sample_packet.sv auxiliary_video_information_info_frame.sv source_product_description_info_frame.sv -w dvi_tx_sv2v.v
yosys -q -p "read_verilog -sv pll_p4.v dvi_tx_sv2v.v audio_tone_mux_top.v; synth_ecp5 -top audio_tone_mux_top -json t.json; stat" > synth.log
nextpnr-ecp5 --45k --package CABGA256 --speed 8 --json t.json --lpf audio_tone_mux.lpf --seed ${SEED:-1} --tmg-ripup --textcfg t.cfg > pnr.log 2>&1
ecppack --compress t.cfg audio_tone_mux.bit
grep -E "Total LUT4s|DP16KD:|Max frequency|ERROR" pnr.log | tail -6
