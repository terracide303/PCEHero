#!/bin/sh
# The four-line scaler's raster must never stop either (sim/tb_scaler_continuous.vhd with pce_scaler_crt). From the repo root:  OSS_CAD=<suite> sh sim/run-scaler-continuous-crt.sh
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
T=$(mktemp -d /tmp/scalercontcrt.XXXXXX); cd "$T"
cp "$REPO/rtl/video/pce_scaler_crt.vhd" .; cp "$HERE/tb_scaler_continuous_crt.vhd" tb_scaler_continuous.vhd
ghdl -a --std=08 -frelaxed -fsynopsys pce_scaler_crt.vhd tb_scaler_continuous.vhd && ghdl -e --std=08 -frelaxed -fsynopsys tb_scaler_continuous || exit 2
./tb_scaler_continuous --ieee-asserts=disable 2>&1 | grep -E "report|FAIL|PASS|spacing" | tee out.txt
grep -q "SCALER CONTINUOUS: PASS" out.txt
