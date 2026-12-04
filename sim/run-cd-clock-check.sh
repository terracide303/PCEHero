#!/bin/sh
# How fast do the CD block's clock-enable generators run at PCEHero's real clock (42.857143 MHz)? Counts the CDDA sample clock over 100 ms for MiSTer's constants
# (IN_CLK 429545) and for the proposed ones (428571, patches/proposed/0011). Needs OSS_CAD and the prepared core folder: sh sim/run-cd-clock-check.sh WORK (WORK from rtl/prep-core.sh).
set -e
HERE=$(cd "$(dirname "$0")" && pwd); W=$1
export GHDL_PREFIX="$OSS_CAD/lib/ghdl" PATH="$OSS_CAD/bin:$PATH"
D="$W/cgx"; rm -rf "$D"; mkdir -p "$D"; cd "$D"
cp "$W/tn/source/mister/CEGen.vhd" "$HERE/tb_cegen_cdclock.vhd" .
ghdl -a --std=08 -frelaxed -fsynopsys CEGen.vhd tb_cegen_cdclock.vhd && ghdl -e --std=08 -frelaxed -fsynopsys tb_cegen && ghdl -r --std=08 -frelaxed -fsynopsys tb_cegen --ieee-asserts=disable 2>&1 | tail -1
