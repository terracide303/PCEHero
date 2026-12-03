#!/bin/sh
# HDMI audio in simulation: hdmi_audio_tx on a stand-in raster, TMDS words dumped and decoded like a sink does (checker). From the repo root:
#   SPACE_FREE_SUITE=<symlink to the OSS CAD Suite without a space> sh rtl/p7/sim_hdmi_audio.sh
set -e
S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"; mkdir -p rtl/p7/gen; cd rtl/p7/gen
H=../../hdmi
sv2v -DECP5 $H/hdmi_audio_tx.sv $H/tmds_channel.sv $H/serializer_ecp5_snes.sv $H/packet_picker.sv $H/packet_assembler.sv $H/audio_clock_regeneration_packet.sv $H/audio_info_frame.sv $H/audio_sample_packet.sv $H/auxiliary_video_information_info_frame.sv $H/source_product_description_info_frame.sv -w hdmi_audio_sv2v.v 2>&1 | tail -3
iverilog -B "$S/lib/ivl" -g2012 -o tb_hdmi_audio.vvp ../tb_hdmi_audio.v ../pce_audio_mix.v hdmi_audio_sv2v.v
vvp -M "$S/lib/ivl" tb_hdmi_audio.vvp | tail -3
python3 -I ../check_hdmi_audio.py tmds.txt
