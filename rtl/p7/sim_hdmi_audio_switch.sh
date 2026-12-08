#!/bin/sh
# HDMI audio while the console stops and restarts (game switches) on the real four-line scaler's raster. From the repo root:
#   (optional argument: a scaler file to test instead of rtl/video/pce_scaler_crt.vhd)
#   SPACE_FREE_SUITE=<symlink to the OSS CAD Suite without a space> [HS_TO_DE=0 for the transmitter before the fix] sh rtl/p7/sim_hdmi_audio_switch.sh
set -e
S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"; export GHDL_PREFIX="$S/lib/ghdl"; mkdir -p rtl/p7/gen_sw; cd rtl/p7/gen_sw
SC=${1:-rtl/video/pce_scaler_crt.vhd}; case "$SC" in /*) ;; *) SC="$OLDPWD/$SC";; esac
cp "$SC" pce_scaler_crt.vhd; cp ../tb_scaler_dump_switch.vhd .
ghdl -a --std=08 -frelaxed -fsynopsys pce_scaler_crt.vhd tb_scaler_dump_switch.vhd && ghdl -e --std=08 -frelaxed -fsynopsys tb_scaler_dump_switch
./tb_scaler_dump_switch --ieee-asserts=disable 2>&1 | tail -1 | cut -c1-200
grep -v '[UX]' raster.txt | tail -n +2 > raster_clean.txt && mv raster_clean.txt raster.txt      # (and the first row: the scaler's power-up value, hsync low for one clock, is not an edge on the board where the transmitter is still in reset)
H=../../hdmi
sv2v -DECP5 $H/hdmi_audio_tx.sv $H/tmds_channel.sv $H/serializer_ecp5_snes.sv $H/packet_picker.sv $H/packet_assembler.sv $H/audio_clock_regeneration_packet.sv $H/audio_info_frame.sv $H/audio_sample_packet.sv $H/auxiliary_video_information_info_frame.sv $H/source_product_description_info_frame.sv -w hdmi_audio_sv2v.v 2>&1 | tail -3
iverilog -B "$S/lib/ivl" -g2012 -DREAL -Ptb_hdmi_audio.FRAMES=9 -Ptb_hdmi_audio.HS_TO_DE=${HS_TO_DE:-175} -o tb_hdmi_audio_real.vvp ../tb_hdmi_audio.v ../pce_audio_mix.v hdmi_audio_sv2v.v
vvp -M "$S/lib/ivl" tb_hdmi_audio_real.vvp | tail -3
python3 -I ../check_hdmi_audio.py tmds.txt
