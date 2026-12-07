#!/bin/sh
# The phase 6 core part with the REAL CD RAM client and SDRAM controller + model, in simulation (iverilog on a netlist yosys writes from the VHDL core). From the repo root:
#   TN=<PCEHeroTN checkout> sh rtl/prep-core.sh WORK       (once; WORK without spaces)
#   OSS_CAD=<suite> sh sim/run-cd-sdram-sim.sh WORK [adpcm]     (adpcm: the ROM loads ADPCM RAM and plays it; the ADPCM output is checked. This is the only run where the block's uninitialised registers (DMA_WRITE_PEND ...) start as 0 like in the FPGA; in GHDL they are 'U' and the program hangs)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); W=$1
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
D="$W/cdsdram"; rm -rf "$D"; mkdir -p "$D"; cd "$D"
DEF=""; ROMARG="--ram-only"; if [ "$2" = adpcm ]; then DEF="-DADPCM"; ROMARG="--adpcm"; fi
if [ "$2" = adma0 ]; then DEF="-DADMA -DADMA0"; ROMARG="--adpcm-dma"; fi      # adma0: negative control, the sector is all zero, the sim must FAIL
if [ "$2" = adma ]; then DEF="-DADMA"; ROMARG="--adpcm-dma"; fi          # adma: READ(6) with the ADPCM DMA on, then play (MCU model sends $77 bytes)
python3 -I "$HERE/testrom/make_cd_rom.py" cdram.pce $ROMARG >/dev/null
xxd -p -c1 cdram.pce > rom.hex
for f in sc_fifo_fwft dc_fifo_fwft SCSI_FIFO CDDA_FIFO CDSUBC_FIFO cd_spi; do cp "$REPO/rtl/cd/$f.vhd" .; done
for f in cd SCSI MSM5205; do cp "$W/tn/source/mister/cd/$f.vhd" .; done
cp "$REPO/rtl/video/pce_scaler_crt.vhd" "$REPO/rtl/p6/pcehero_p6_core.vhd" .
CDF="cd_spi.vhd sc_fifo_fwft.vhd dc_fifo_fwft.vhd SCSI_FIFO.vhd CDDA_FIFO.vhd CDSUBC_FIFO.vhd MSM5205.vhd SCSI.vhd cd.vhd"
LIST=$(cat "$W/core.files" | sed "s# src/core/cd_stub.vhd# CDFILES#" | sed "s#CDFILES#$CDF#" | sed "s#src/#$W/src/#g")
yosys -q -m ghdl -p "ghdl --std=08 -frelaxed -fsynopsys -gUART_DIV=8 -gRST_BITS=4 $LIST pce_scaler_crt.vhd pcehero_p6_core.vhd -e pcehero_p6_core; proc; opt_clean; write_verilog -noattr core_p6.v" 2>&1 | grep -i "error" || true
# registers of the netlist without an initial value start as X in a Verilog simulator; FPGA flip-flops power up as 0, and the core relies on it (the VDC busy flag has no reset): give them 0
python3 -I - <<'PY'
import re
t = open("core_p6.v").read()
t = re.sub(r"^  reg (?:\[[^\]]+\] )?(?:\\\S+ |[A-Za-z_$][\w$.]*);$", lambda m: m.group(0)[:-1] + " = 0;", t, flags=re.M)
open("core_p6.v", "w").write(t)
PY
iverilog -B "$OSS_CAD/lib/ivl" -g2012 $DEF -o tb.vvp "$HERE/tb_cd_sdram.v" core_p6.v "$REPO/rtl/p8/pce_ram_sdram4.v" "$REPO/rtl/sdram/sdram_cl2_3ch.v" "$REPO/rtl/sdram/sdram_model.v"
vvp -M "$OSS_CAD/lib/ivl" tb.vvp | grep -a -E "FAIL|PASS|lines:|ADPCM"
