#!/bin/sh
# CRT scanlines stage (rtl/video/pce_scanlines.v) in simulation. From the repo root:  OSS_CAD=<suite without a space> sh sim/run-scanlines-sim.sh [RTL.v]   (RTL.v: another copy, e.g. a broken one: must FAIL)
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); S=$OSS_CAD; export PATH="$S/bin:$PATH"; T=$(mktemp -d)
iverilog -B "$S/lib/ivl" -g2012 -o "$T/tb.vvp" "$HERE/tb_scanlines.v" "${1:-$REPO/rtl/video/pce_scanlines.v}" && vvp -M "$S/lib/ivl" "$T/tb.vvp" | grep -a -E "ERROR|SCANLINES" | tail -4; rm -rf "$T"
