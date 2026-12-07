#!/bin/sh
# The whole phase 6 core part with the CD on, in simulation (GHDL): HuC6280 + CD block + cd_spi + MCU model + CD RAM model, running sim/testrom/pcehero-cdtest.pce. From the repo root:
#   TN=<PCEHeroTN checkout> sh rtl/prep-core.sh WORK       (once; WORK without spaces)
#   OSS_CAD=<suite> sh sim/run-cd-core-sim.sh WORK [read6|play]     (play: the ROM sends the CD-DA play command, one audio sector comes back, the samples at the core output are checked; read6: the ROM reads one 2048-byte sector through the SCSI data phase, simulation about 20x longer)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); W=$1
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
D="$W/cdcore"; rm -rf "$D"; mkdir -p "$D"; cd "$D"
MODE=0; ROMARG=""; SIMC=600000
if [ "$2" = read6 ]; then MODE=1; ROMARG="--read6"; SIMC=20000000; fi
if [ "$2" = play ]; then MODE=2; ROMARG="--play"; SIMC=20000000; fi
if [ "$2" = psg ]; then MODE=4; ROMARG="--psg"; SIMC=600000; fi      # psg: the ROM plays a note on PSG channel 0; the output range of psg_l / psg_r is checked (no CD involved)
python3 -I "$HERE/testrom/make_cd_rom.py" cdtest.pce $ROMARG >/dev/null
xxd -p -c1 cdtest.pce > rom.hex
for f in sc_fifo_fwft dc_fifo_fwft SCSI_FIFO CDDA_FIFO CDSUBC_FIFO cd_spi; do cp "$REPO/rtl/cd/$f.vhd" .; done
for f in cd SCSI MSM5205; do cp "$W/tn/source/mister/cd/$f.vhd" .; done
cp "$REPO/rtl/video/pce_scaler_crt.vhd" "$REPO/rtl/p6/pcehero_p6_core.vhd" "$HERE/tb_cd_core.vhd" .
CDF="cd_spi.vhd sc_fifo_fwft.vhd dc_fifo_fwft.vhd SCSI_FIFO.vhd CDDA_FIFO.vhd CDSUBC_FIFO.vhd MSM5205.vhd SCSI.vhd cd.vhd"
LIST=$(sed "s# src/core/cd_stub.vhd# $CDF#; s#src/#$W/src/#g" "$W/core.files" | sed "s#$W/src/core/cd_stub.vhd#$CDF#")
for f in $(echo $LIST | sed "s# cd_spi.vhd# #") cd_spi.vhd; do :; done
for f in $(cat "$W/core.files" | sed "s# src/core/cd_stub.vhd# CDFILES#" | sed "s#CDFILES#$CDF#"); do
    case "$f" in src/*) f="$W/$f";; esac
    ghdl -a --std=08 -frelaxed -fsynopsys "$f" 2>&1 | grep -i " error" || true
done
for f in pce_scaler_crt.vhd pcehero_p6_core.vhd tb_cd_core.vhd; do ghdl -a --std=08 -frelaxed -fsynopsys $f 2>&1 | grep -i " error" || true; done
ghdl -e --std=08 -frelaxed -fsynopsys tb_cd_core 2>&1 | grep -i " error" || true
./tb_cd_core -gMODE=$MODE -gSIM_CYCLES=$SIMC --ieee-asserts=disable --max-stack-alloc=4096 2>&1 | grep -E "MCU|lines:|pairs|period|PASS|FAIL|PSG" | head -20
