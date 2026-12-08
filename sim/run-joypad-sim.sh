#!/bin/sh
# The pad protocol (rtl/input/joypad.v): 2 buttons, Turbo Tap off / on, 6 buttons, turbo. From the repo root:
#   OSS_CAD=<suite> sh sim/run-joypad-sim.sh [joypad.v to test]
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); export PATH="$OSS_CAD/bin:$PATH"
JP=${1:-$REPO/rtl/input/joypad.v}; case "$JP" in /*) ;; *) JP="$PWD/$JP";; esac; T=$(mktemp -d /tmp/joypad.XXXXXX)
iverilog -B "$OSS_CAD/lib/ivl" -g2012 -o "$T/t" "$REPO/rtl/input/tb_joypad.v" "$JP" && vvp -M "$OSS_CAD/lib/ivl" "$T/t" | grep -E "FAIL|PASS" | tee "$T/out.txt"
grep -q "JOYPAD: PASS" "$T/out.txt"
