#!/bin/sh
# MCU handshake test against pce_companion, in simulation. From the repo root:  SPACE_FREE_SUITE=<symlink to the OSS CAD Suite without a space> sh rtl/mistle/sim_companion_spi.sh
set -e
S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"; cd rtl/mistle; mkdir -p ../p3/gen
iverilog -B "$S/lib/ivl" -g2012 -DLATTICE -DINFER_DPRAM -o ../p3/gen/tb_comp.vvp tb_companion_spi.v pce_companion.v mcu_spi.v sysctrl.v hid.v osd_u8g2.v sd_card.v sd_rw.v sdcmd_ctrl.v
vvp -M "$S/lib/ivl" ../p3/gen/tb_comp.vvp | grep -v WARNING
