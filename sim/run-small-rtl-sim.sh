#!/bin/sh
# Small RTL benches without a work folder. Usage: OSS_CAD=<suite> sh sim/run-small-rtl-sim.sh video|button|boot|buttonctl
#   video:     pce_video_select (colour bars when the core gives no picture, core picture when it has vsync)
#   button:    pce_button_filter (debounce, stuck-button guard)   boot: button held at power-on   buttonctl: negative control (guard too long, must FAIL)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); export PATH="$OSS_CAD/bin:$PATH"; T=$(mktemp -d /tmp/smallsim.XXXXXX); cd "$T"
case "$1" in
  video)     iverilog -B "$OSS_CAD/lib/ivl" -g2012 -o t.vvp "$REPO/rtl/video/pce_video_select.v" "$REPO/rtl/video/tb_video_select.v"; P="VIDEO SELECT: PASS" ;;
  button)    iverilog -B "$OSS_CAD/lib/ivl" -g2012 -o t.vvp "$REPO/rtl/input/pce_button_filter.v" "$REPO/rtl/input/tb_button_filter.v"; P="BUTTON FILTER 1: PASS" ;;
  boot)      iverilog -B "$OSS_CAD/lib/ivl" -g2012 -o t.vvp "$REPO/rtl/input/pce_button_filter.v" "$REPO/rtl/input/tb_button_filter_boot.v"; P="BUTTON FILTER 2: PASS" ;;
  buttonctl) sed 's/.STUCK(8)/.STUCK(30)/' "$REPO/rtl/input/tb_button_filter.v" > ctl.v; iverilog -B "$OSS_CAD/lib/ivl" -g2012 -o t.vvp "$REPO/rtl/input/pce_button_filter.v" ctl.v; P="BUTTON FILTER 1: PASS" ;;
  *) echo "usage: sh sim/run-small-rtl-sim.sh video|button|boot|buttonctl"; exit 2 ;;
esac
"$OSS_CAD/bin/vvp" -M "$OSS_CAD/lib/ivl" t.vvp | grep -v '\$finish' | tee out.txt
grep -q "$P" out.txt
