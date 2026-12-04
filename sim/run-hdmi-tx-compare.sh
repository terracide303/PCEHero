#!/bin/sh
# Compare the unmodified hdl-util HDMI transmitter with PCEHero's hdmi_audio_tx on the standard 858 x 525 raster (about 1.5 minutes). From the repo root:
#   OSS_CAD=<suite, path without a space> sh sim/run-hdmi-tx-compare.sh
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); R="$REPO/rtl/hdmi"; export PATH="$OSS_CAD/bin:$PATH"; T=$(mktemp -d /tmp/hdmicmp.XXXXXX); cd "$T"
sv2v "$HERE/tb_hdmi_tx_compare.sv" "$R/hdmi.sv" "$R/hdmi_audio_tx.sv" "$R/tmds_channel.sv" "$R/serializer_ecp5_snes.sv" "$R/packet_picker.sv" "$R/packet_assembler.sv" "$R/audio_clock_regeneration_packet.sv" "$R/audio_info_frame.sv" "$R/audio_sample_packet.sv" "$R/auxiliary_video_information_info_frame.sv" "$R/source_product_description_info_frame.sv" -w cmp.v 2>/dev/null
iverilog -B "$OSS_CAD/lib/ivl" -g2012 -o cmp.vvp cmp.v "$REPO/rtl/p3/sim_models.v"
"$OSS_CAD/bin/vvp" -M "$OSS_CAD/lib/ivl" cmp.vvp | grep -v '\$finish' | tee out.txt
grep -q "HDMI TX COMPARE: PASS" out.txt
