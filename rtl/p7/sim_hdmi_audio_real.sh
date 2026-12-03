#!/bin/sh
# HDMI audio on the REAL scaler's raster: GHDL runs pce_scaler (tb_scaler_dump.vhd) and writes raster.txt, iverilog replays it into hdmi_audio_tx, the checker decodes the TMDS words. From the repo root:
#   SPACE_FREE_SUITE=<symlink to the OSS CAD Suite without a space> sh rtl/p7/sim_hdmi_audio_real.sh
set -e
S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"; export GHDL_PREFIX="$S/lib/ghdl"; mkdir -p rtl/p7/gen; cd rtl/p7/gen
cp ../../video/pce_scaler.vhd ../tb_scaler_dump.vhd .
ghdl -a --std=08 -frelaxed -fsynopsys pce_scaler.vhd tb_scaler_dump.vhd && ghdl -e --std=08 -frelaxed -fsynopsys tb_scaler_dump
./tb_scaler_dump --ieee-asserts=disable 2>&1 | tail -1 | cut -c1-200
grep -v '[UX]' raster.txt > raster_clean.txt && mv raster_clean.txt raster.txt          # the first clocks have undefined outputs
H=../../hdmi
sv2v -DECP5 $H/hdmi_audio_tx.sv $H/tmds_channel.sv $H/serializer_ecp5_snes.sv $H/packet_picker.sv $H/packet_assembler.sv $H/audio_clock_regeneration_packet.sv $H/audio_info_frame.sv $H/audio_sample_packet.sv $H/auxiliary_video_information_info_frame.sv $H/source_product_description_info_frame.sv -w hdmi_audio_sv2v.v 2>&1 | tail -3
iverilog -B "$S/lib/ivl" -g2012 -DREAL -o tb_hdmi_audio_real.vvp ../tb_hdmi_audio.v ../pce_audio_mix.v hdmi_audio_sv2v.v
vvp -M "$S/lib/ivl" tb_hdmi_audio_real.vvp | tail -3
python3 -I ../check_hdmi_audio.py tmds.txt
