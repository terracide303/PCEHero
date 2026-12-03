#!/bin/sh
# CD RAM client in simulation (CPU model + pce_ram_sdram + snescore's controller + SDRAM model). From the repo root:
#   SPACE_FREE_SUITE=<symlink to the OSS CAD Suite without a space> sh rtl/p6/sim_ram_sdram.sh
set -e
S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"; mkdir -p rtl/p6/gen
iverilog -B "$S/lib/ivl" -g2012 -o rtl/p6/gen/tb_ram_sdram.vvp rtl/p6/tb_ram_sdram.v rtl/p6/pce_ram_sdram.v rtl/sdram/sdram_cl2_3ch.v rtl/sdram/sdram_model.v
vvp -M "$S/lib/ivl" rtl/p6/gen/tb_ram_sdram.vvp | grep -a -E "ERROR|RAM CLIENT|violations|SDRAM"
