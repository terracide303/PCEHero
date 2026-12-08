#!/bin/sh
# The byte-level test of the MCU link (cd_spi.vhd, with a model of the MCU). From the repo root:
#   WORK=<work folder, no spaces> OSS_CAD=<suite> sh rtl/cd/sim_cd_spi.sh
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
mkdir -p "$WORK/cdspi"; cd "$WORK/cdspi"
cp "$HERE"/cd_spi.vhd "$HERE"/tb_cd_spi.vhd .
rm -f tb_cd_spi *.o *.cf       # (2026-12-08: a compile error used to be hidden and an old binary ran)
ghdl -a --std=08 -frelaxed -fsynopsys cd_spi.vhd tb_cd_spi.vhd || exit 2
ghdl -e --std=08 -frelaxed -fsynopsys tb_cd_spi || exit 2
./tb_cd_spi --ieee-asserts=disable 2>&1 | grep -E "FAIL|PASS"
