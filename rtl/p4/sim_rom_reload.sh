#!/bin/sh
# Two images one after the other through the stream loader and the adapter: the second must not read the first one's cached bytes. From the repo root:
#   SPACE_FREE_SUITE=<symlink to the OSS CAD Suite without a space> sh rtl/p4/sim_rom_reload.sh
set -e
S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"; mkdir -p rtl/p4/gen
iverilog -B "$S/lib/ivl" -g2012 -o rtl/p4/gen/tb_rom_reload.vvp rtl/p4/tb_rom_reload.v ${ADAPTER:-rtl/p4/pce_rom_sdram3.v} rtl/sdram/sdram_cl2_3ch.v rtl/sdram/sdram_model.v
vvp -M "$S/lib/ivl" rtl/p4/gen/tb_rom_reload.vvp | grep -a -E "ROM RELOAD|FAIL|TIMEOUT"
