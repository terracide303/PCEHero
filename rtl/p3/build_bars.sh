#!/bin/sh
# HDMI colour bars for the Icepi Zero 45F, open flow. Run from the repo root: OSS_CAD=<suite> sh rtl/p3/build_bars.sh
# Output goes to rtl/p3/gen/ (not committed; the bitstream stays local).
set -e
export PATH="$OSS_CAD/bin:$PATH"; mkdir -p rtl/p3/gen
H="rtl/hdmi/hdmi.sv rtl/hdmi/tmds_channel.sv rtl/hdmi/packet_assembler.sv rtl/hdmi/packet_picker.sv rtl/hdmi/audio_clock_regeneration_packet.sv rtl/hdmi/audio_sample_packet.sv rtl/hdmi/audio_info_frame.sv rtl/hdmi/auxiliary_video_information_info_frame.sv rtl/hdmi/source_product_description_info_frame.sv rtl/hdmi/serializer_ecp5_snes.sv"
sv2v -DECP5 $H rtl/p3/hdmi_bars_top.sv -w rtl/p3/gen/bars_sv2v.v
yosys -q -p "read_verilog -sv rtl/p3/pll_hdmi.v rtl/p3/gen/bars_sv2v.v; synth_ecp5 -top hdmi_bars_top -flatten -json rtl/p3/gen/bars.json; stat" > rtl/p3/gen/synth.log
nextpnr-ecp5 --um5g-45k --package CABGA256 --speed 8 --json rtl/p3/gen/bars.json --lpf rtl/p3/hdmi_bars.lpf --seed 1 --textcfg rtl/p3/gen/bars.cfg > rtl/p3/gen/pnr.log 2>&1
ecppack --compress rtl/p3/gen/bars.cfg rtl/p3/gen/bars.bit
grep -E "Number of cells|LUT4|TRELLIS_FF|Max frequency|ERROR" rtl/p3/gen/synth.log rtl/p3/gen/pnr.log | tail -12
