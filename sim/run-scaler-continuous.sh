#!/bin/sh
# The scaler's raster must never stop (idle bars, console on/off/on at another line phase). From the repo root:
#   OSS_CAD=<suite> sh sim/run-scaler-continuous.sh [pce_scaler.vhd to test, default rtl/video/pce_scaler.vhd]
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
SC=${1:-$REPO/rtl/video/pce_scaler.vhd}; case "$SC" in /*) ;; *) SC="$PWD/$SC";; esac; T=$(mktemp -d /tmp/scalercont.XXXXXX); cd "$T"
cp "$SC" pce_scaler.vhd; cp "$HERE/tb_scaler_continuous.vhd" .
ghdl -a --std=08 -frelaxed -fsynopsys pce_scaler.vhd tb_scaler_continuous.vhd && ghdl -e --std=08 -frelaxed -fsynopsys tb_scaler_continuous
./tb_scaler_continuous --ieee-asserts=disable 2>&1 | grep -E "report|FAIL|PASS|spacing" | tee out.txt
grep -q "SCALER CONTINUOUS: PASS" out.txt
