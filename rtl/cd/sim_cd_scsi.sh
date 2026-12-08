#!/bin/sh
# The CD path in simulation (CPU model -> MiSTer's CD block + generic FIFOs -> cd_spi -> MCU model). From the repo root:
#   TN=<PCEHeroTN checkout> WORK=<work folder from rtl/prep-core.sh> OSS_CAD=<suite> sh rtl/cd/sim_cd_scsi.sh
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
mkdir -p "$WORK/cdscsi"; cd "$WORK/cdscsi"
for f in cd SCSI MSM5205; do cp "$TN/source/mister/cd/$f.vhd" .; done
cp "$HERE"/sc_fifo_fwft.vhd "$HERE"/dc_fifo_fwft.vhd "$HERE"/SCSI_FIFO.vhd "$HERE"/CDDA_FIFO.vhd "$HERE"/CDSUBC_FIFO.vhd "$HERE"/cd_spi.vhd "$HERE"/tb_cd_scsi.vhd .
rm -f tb_cd_scsi *.o *.cf       # (2026-12-08: a compile error used to be hidden and an old binary ran)
for f in ../src/init_pkg.vhd ../src/dpram.vhd ../src/CEGen.vhd sc_fifo_fwft.vhd dc_fifo_fwft.vhd SCSI_FIFO.vhd CDDA_FIFO.vhd CDSUBC_FIFO.vhd MSM5205.vhd SCSI.vhd cd.vhd cd_spi.vhd tb_cd_scsi.vhd; do
    ghdl -a --std=08 -frelaxed -fsynopsys $f || exit 2
done
ghdl -e --std=08 -frelaxed -fsynopsys tb_cd_scsi || exit 2
./tb_cd_scsi --ieee-asserts=disable --max-stack-alloc=4096 2>&1 | grep -v "^$" | tail -12
