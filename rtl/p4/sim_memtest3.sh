#!/bin/sh
# Memtest on snescore's controller in simulation. From the repo root:  SPACE_FREE_SUITE=<symlink to the OSS CAD Suite without a space> sh rtl/p4/sim_memtest3.sh [-DBREAK]
set -e
S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"; mkdir -p rtl/p4/gen
iverilog -B "$S/lib/ivl" -g2012 $1 -o rtl/p4/gen/tb_memtest3.vvp rtl/p4/tb_memtest3.v rtl/p4/sdram_memtest3_top.v rtl/p4/sim_pll_sdram.v rtl/sdram/sdram_cl2_3ch.v rtl/sdram/sdram_model.v
vvp -M "$S/lib/ivl" rtl/p4/gen/tb_memtest3.vvp | grep -a -E "^SDRAM|passes|violations|MEMTEST|TIMEOUT"
