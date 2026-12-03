#!/bin/sh
# SDRAM memtest on snescore's controller for the Icepi Zero 45F, open flow. From the repo root:  OSS_CAD=<suite> sh rtl/p4/build_memtest3.sh
set -e
export PATH="$OSS_CAD/bin:$PATH"; mkdir -p rtl/p4/gen
yosys -q -p "read_verilog -sv rtl/sdram/sdram_cl2_3ch.v rtl/p4/pll_sdram.v rtl/p4/sdram_memtest3_top.v; synth_ecp5 -top sdram_memtest3_top -json rtl/p4/gen/memtest3.json; stat" > rtl/p4/gen/synth3.log
nextpnr-ecp5 --um5g-45k --package CABGA256 --speed 8 --json rtl/p4/gen/memtest3.json --lpf rtl/p4/memtest.lpf --seed 1 --textcfg rtl/p4/gen/memtest3.cfg > rtl/p4/gen/pnr3.log 2>&1
ecppack --compress rtl/p4/gen/memtest3.cfg rtl/p4/gen/memtest3.bit
grep -E "Total LUT4s|Total DFFs|Max frequency|ERROR" rtl/p4/gen/pnr3.log | tail -5
