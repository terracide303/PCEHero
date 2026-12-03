#!/bin/sh
# SDRAM memtest for the Icepi Zero 45F, open flow. From the repo root:  OSS_CAD=<suite> sh rtl/p4/build_memtest.sh
# Simulation (iverilog; the suite sits in a path with a space, so give -B a symlink without one):  see sim_memtest.sh
set -e
export PATH="$OSS_CAD/bin:$PATH"; mkdir -p rtl/p4/gen
yosys -q -p "read_verilog -DLATTICE -sv rtl/sdram/sdram.sv rtl/p4/pll_sdram.v rtl/p4/sdram_memtest_top.v; synth_ecp5 -top sdram_memtest_top -json rtl/p4/gen/memtest.json; stat" > rtl/p4/gen/synth.log
# --lpf-allow-unconstrained: address pins 11 and 12 are not known yet (see memtest.lpf); remove it once they are
nextpnr-ecp5 --um5g-45k --package CABGA256 --speed 8 --json rtl/p4/gen/memtest.json --lpf rtl/p4/memtest.lpf --lpf-allow-unconstrained --seed 1 --textcfg rtl/p4/gen/memtest.cfg > rtl/p4/gen/pnr.log 2>&1
ecppack --compress rtl/p4/gen/memtest.cfg rtl/p4/gen/memtest.bit
grep -E "Total LUT4s|Total DFFs|Max frequency|ERROR" rtl/p4/gen/pnr.log | tail -5
