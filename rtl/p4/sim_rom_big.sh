#!/bin/sh
# A big image through the stream loader and the SDRAM adapter, read back at random (default 2.5 MB). From the repo root:
#   SPACE_FREE_SUITE=<symlink to the OSS CAD Suite without a space> sh rtl/p4/sim_rom_big.sh [bytes]
set -e
S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"; mkdir -p rtl/p4/gen
iverilog -B "$S/lib/ivl" -g2012 -DBYTES=${1:-2621440} -o rtl/p4/gen/tb_rom_big.vvp rtl/p4/tb_rom_big.v rtl/p4/pce_rom_sdram3.v rtl/sdram/sdram_cl2_3ch.v rtl/sdram/sdram_model.v
vvp -M "$S/lib/ivl" rtl/p4/gen/tb_rom_big.vvp | grep -a -E "ROM BIG|FAIL|TIMEOUT"
