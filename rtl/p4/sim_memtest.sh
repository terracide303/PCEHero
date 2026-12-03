#!/bin/sh
# SDRAM memtest in simulation. From the repo root:  SPACE_FREE_SUITE=<symlink to the OSS CAD Suite without a space in its path> sh rtl/p4/sim_memtest.sh [-DBREAK]
# -DBREAK flips one bit in the model between the passes: the test must then report FAIL.
set -e
S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"; mkdir -p rtl/p4/gen
iverilog -B "$S/lib/ivl" -g2012 -DLATTICE $1 -o rtl/p4/gen/tb_memtest.vvp rtl/p4/tb_memtest.v rtl/p4/sdram_memtest_top.v rtl/p4/sim_pll_sdram.v rtl/sdram/sdram.sv rtl/sdram/sdram_model.v
vvp -M "$S/lib/ivl" rtl/p4/gen/tb_memtest.vvp | grep -E "^SDRAM|passes|MEMTEST|TIMEOUT"
