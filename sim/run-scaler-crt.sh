#!/bin/sh
# The four-line scaler (rtl/video/pce_scaler_crt.vhd) against the two-line one: same picture with crt off, correct taps with crt on, no read of the word being written. From the repo root:
#   OSS_CAD=<suite> sh sim/run-scaler-crt.sh [pce_scaler_crt.vhd to test]
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
SC=${1:-$REPO/rtl/video/pce_scaler_crt.vhd}; case "$SC" in /*) ;; *) SC="$PWD/$SC";; esac; T=$(mktemp -d /tmp/scalercrt.XXXXXX); cd "$T"
cp "$SC" pce_scaler_crt.vhd; cp "$REPO/rtl/video/pce_scaler.vhd" .; cp "$HERE/tb_scaler_crt.vhd" .
ghdl -a --std=08 -frelaxed -fsynopsys pce_scaler.vhd pce_scaler_crt.vhd tb_scaler_crt.vhd && ghdl -e --std=08 -frelaxed -fsynopsys tb_scaler_crt || exit 2
./tb_scaler_crt --ieee-asserts=disable 2>&1 | grep -E "report|SCALER CRT|frame compare|taps|4:3 bars" | tee out.txt
grep -q "SCALER CRT: PASS" out.txt
