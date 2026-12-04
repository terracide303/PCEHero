#!/bin/sh
# Bench 2 (see tb_hdmi_tx_compare2.sv): hdmi_audio_tx on pce_video_select's real raster against hdl-util at 910 x 525. About 2 to 3 minutes. From the repo root:
#   OSS_CAD=<suite, path without a space> [PKTCAP=3 VIC=0 PIXHZ=28571428] [NETLIST=1] sh sim/run-hdmi-tx-compare2.sh
#   NETLIST=1: the transmitter is first synthesized by yosys (generic `synth`, hierarchy kept) and the netlist is simulated instead of the RTL (checks the tool reads the code like iverilog does; uses default parameters)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); R="$REPO/rtl/hdmi"; export PATH="$OSS_CAD/bin:$PATH"; T=$(mktemp -d /tmp/hdmicmp2.XXXXXX); cd "$T"
sed "s/frame_width = 858;/frame_width = 910;/; s/^module hdmi *$/module hdmi_ref/" "$R/hdmi.sv" > hdmi_ref.sv
TXF="$R/hdmi_audio_tx.sv $R/tmds_channel.sv $R/serializer_ecp5_snes.sv $R/packet_picker.sv $R/packet_assembler.sv $R/audio_clock_regeneration_packet.sv $R/audio_info_frame.sv $R/audio_sample_packet.sv $R/auxiliary_video_information_info_frame.sv $R/source_product_description_info_frame.sv"
if [ -n "$NETLIST" ]; then
  sv2v $TXF -w tx_rtl.v 2>/dev/null
  yosys -q -p "read_verilog -lib $REPO/rtl/p3/sim_models.v; read_verilog -sv tx_rtl.v; hierarchy -top hdmi_audio_tx; ${SYNTH:-synth} -top hdmi_audio_tx; write_verilog -noattr tx_syn.v" >/dev/null 2>&1
  python3 -c "import re,sys; t=open('tx_syn.v').read(); t=re.sub(r'\\b(audio_info_frame|packet_assembler)\\b', r'n_\\1', t); open('tx_net.v','w').write(t)"
  sv2v -DREFMOD=hdmi_ref -DDUTP= -DPIXHZ=${PIXHZ:-28571428} -DRELX=${RELX:-95} "$HERE/tb_hdmi_tx_compare2.sv" hdmi_ref.sv "$R/tmds_channel.sv" "$R/serializer_ecp5_snes.sv" "$R/packet_picker.sv" "$R/packet_assembler.sv" "$R/audio_clock_regeneration_packet.sv" "$R/audio_info_frame.sv" "$R/audio_sample_packet.sv" "$R/auxiliary_video_information_info_frame.sv" "$R/source_product_description_info_frame.sv" -w cmp.v 2>/dev/null
  iverilog -B "$OSS_CAD/lib/ivl" -g2012 -I "$OSS_CAD/share/yosys/ecp5" -o cmp.vvp cmp.v tx_net.v "$REPO/rtl/video/pce_video_select.v" ${SIMLIB:-"$REPO/rtl/p3/sim_models.v"}
else
  sv2v -DREFMOD=hdmi_ref -DDUTP="#(.FRAME_W(910),.SCREEN_W(720),.PIXEL_HZ(${PIXHZ:-28571428}),.PKT_CAP(${PKTCAP:-18}),.VIDEO_ID_CODE(${VIC:-2}))" -DRELX=${RELX:-95} "$HERE/tb_hdmi_tx_compare2.sv" hdmi_ref.sv $TXF -w cmp.v 2>/dev/null
  iverilog -B "$OSS_CAD/lib/ivl" -g2012 -o cmp.vvp cmp.v "$REPO/rtl/video/pce_video_select.v" "$REPO/rtl/p3/sim_models.v"
fi
"$OSS_CAD/bin/vvp" -M "$OSS_CAD/lib/ivl" cmp.vvp | grep -v '\$finish' | tee out.txt
grep -q "HDMI TX COMPARE 2: PASS" out.txt
