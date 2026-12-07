#!/bin/sh
# The phase 8 RAM client with the read cache (pce_ram_sdram3: CD RAM and Arcade Card RAM) in simulation: CPU model + client + snescore's controller (BSRAM at 4 MB) + SDRAM model.
# Random reads/writes/read-modify-write in both RAMs, sequential runs, a small hot area; every read is compared with a golden array. From the repo root:
#   SPACE_FREE_SUITE=<symlink to the OSS CAD Suite without a space> sh rtl/p8/sim_ram_sdram3.sh [-DCLIENT2] [-DCODELIKE]     (-DCLIENT2: the uncached client pce_ram_sdram2, for the stall comparison; -DCLIENT4: the block-RAM cache client pce_ram_sdram4; -DCODELIKE: 85% sequential reads, like code running from the RAM)
set -e
S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"; mkdir -p rtl/p8/gen
CL="rtl/p8/pce_ram_sdram3.v rtl/p8/pce_ram_sdram4.v"
iverilog -B "$S/lib/ivl" -g2012 -DPCEHERO_BSRAM_4MB $1 $2 -o rtl/p8/gen/tb_ram_sdram3.vvp rtl/p8/tb_ram_sdram3.v $CL rtl/p8/pce_ram_sdram2.v rtl/sdram/sdram_cl2_3ch.v rtl/sdram/sdram_model.v
vvp -M "$S/lib/ivl" rtl/p8/gen/tb_ram_sdram3.vvp | grep -a -E "ERROR|RAM CLIENT|violations|SDRAM"
