#!/bin/sh
# The OSD audio mixer (rtl/p7/pce_audio_mix.v, GAINS = 1). From the repo root:  OSS_CAD=<suite> sh sim/run-audio-mix-sim.sh [pce_audio_mix.v to test]
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); export PATH="$OSS_CAD/bin:$PATH"
MX=${1:-$REPO/rtl/p7/pce_audio_mix.v}; case "$MX" in /*) ;; *) MX="$PWD/$MX";; esac; T=$(mktemp -d /tmp/audiomix.XXXXXX)
iverilog -B "$OSS_CAD/lib/ivl" -g2012 -o "$T/t" "$REPO/rtl/p7/tb_audio_mix.v" "$MX" && vvp -M "$OSS_CAD/lib/ivl" "$T/t" | grep -E "FAIL|PASS" | tee "$T/out.txt"
grep -q "AUDIO MIX: PASS" "$T/out.txt"
