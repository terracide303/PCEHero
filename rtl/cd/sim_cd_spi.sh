#!/bin/sh
# The byte-level test of the MCU link (cd_spi.vhd, with a model of the MCU). From the repo root:
#   WORK=<work folder, no spaces> OSS_CAD=<suite> sh rtl/cd/sim_cd_spi.sh
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
mkdir -p "$WORK/cdspi"; cd "$WORK/cdspi"
cp "$HERE"/cd_spi.vhd "$HERE"/tb_cd_spi.vhd .
for f in cd_spi.vhd tb_cd_spi.vhd; do ghdl -a --std=08 -frelaxed -fsynopsys $f 2>&1 | grep -i " error" || true; done
ghdl -e --std=08 -frelaxed -fsynopsys tb_cd_spi 2>&1 | grep -i " error" || true
./tb_cd_spi --ieee-asserts=disable 2>&1 | grep -E "FAIL|PASS"
