#!/bin/sh
# One command: build PCEHeroTN's VHDL core with GHDL (original or patched), run a ROM in the testbench,
# capture the video frames and the VRAM, and print one SHA-256 per frame.
#
#   sh sim/run-sim.sh [-o] [-c CYCLES] [-r ROM.pce] [-w WORKDIR]
#
#   -o   original PCEHeroTN sources (default: with patches/0002 to 0006 and patches/sdpram.vhd, the block-RAM version)
#   -c   clk_sys cycles to simulate after reset (default 4500000, about 5 frames; ~1 minute per million cycles)
#   -r   ROM to run (default sim/testrom/pcehero-testpic.pce, the repo's own test picture)
#   -w   work folder (default sim/work, created; frames and logs end up in it)
#
# Needs: TN = path of a PCEHeroTN checkout (rtl/ and source/mister/ are read, nothing is written there),
#        OSS_CAD = the OSS CAD Suite folder (GHDL with the llvm backend), python3 with Pillow for the PNGs.
# The core sources are not in this repo; only the patches are. Nothing is published or copied back.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE")
PATCHED=1; CYCLES=4500000; ROM="$HERE/testrom/pcehero-testpic.pce"; WORK="$HERE/work"
while getopts "oc:r:w:" o; do case $o in
  o) PATCHED=0;; c) CYCLES=$OPTARG;; r) ROM=$OPTARG;; w) WORK=$OPTARG;; *) exit 2;; esac; done
ROM=$(cd "$(dirname "$ROM")" && pwd)/$(basename "$ROM"); mkdir -p "$WORK"; WORK=$(cd "$WORK" && pwd)      # absolute: the script changes directory
[ -d "$TN/rtl" ] && [ -d "$TN/source/mister/HUC6280" ] || { echo "set TN to a PCEHeroTN checkout"; exit 2; }
[ -x "$OSS_CAD/bin/ghdl" ] || { echo "set OSS_CAD to the OSS CAD Suite folder"; exit 2; }
export GHDL_PREFIX="$OSS_CAD/lib/ghdl" PATH="$OSS_CAD/bin:$PATH"
D="$WORK/$([ $PATCHED = 1 ] && echo patched || echo original)"
rm -rf "$D"; mkdir -p "$D/tn" "$D/run/sim/frames" "$D/run/roms"
cp -R "$TN/rtl" "$D/tn/rtl"; mkdir -p "$D/tn/source"; cp -R "$TN/source/mister" "$D/tn/source/mister"
if [ $PATCHED = 1 ]; then
  for p in 0002 0003 0004 0005 0006 0008 0009; do for f in "$REPO"/patches/$p-*.patch; do patch -s -p1 -d "$D/tn" < "$f"; done; done
  cp "$REPO/patches/sdpram.vhd" "$D/tn/rtl/sdpram.vhd"
fi
cp "${TB_FILE:-$HERE/pce_tb_ghdl_llvm.vhd}" "$D/pce_tb_ghdl_llvm.vhd"      # TB_FILE: another testbench (sim/run-rom-map-sim.sh)
cd "$D"       # from here on only relative names: GHDL and the shell split paths at the space in "External II"
T=tn; M=$T/source/mister; H=$M/HUC6280
FILES="$T/rtl/init_pkg.vhd $([ $PATCHED = 1 ] && echo "$T/rtl/sdpram.vhd") $T/rtl/dpram.vhd $T/rtl/dprom.vhd $M/CEGen.vhd $T/rtl/huc6260.vhd $T/rtl/huc6270.vhd $T/rtl/psg.vhd
 $H/HUC6280_PKG.vhd $H/AddSubBCD.vhd $H/HUC6280_ALU.vhd $H/HUC6280_AG.vhd $H/HUC6280_MC.vhd $H/HUC6280_CPU.vhd $H/HUC6280.vhd
 $M/huc6202.vhd $T/rtl/cd_stub.vhd $T/rtl/pce_top_extram.vhd pce_tb_ghdl_llvm.vhd"
for f in $FILES; do ghdl -a --std=08 -frelaxed -fsynopsys $f 2>&1 | grep -i "error" || true; done
ghdl -e --std=08 -frelaxed -fsynopsys -o run/pce_tb pce_tb 2>&1 | grep -i "error" || true
cp "$ROM" run/roms/rom.pce; cd run
echo "running $CYCLES cycles ($([ $PATCHED = 1 ] && echo patched || echo original) core) ..."
./pce_tb --ieee-asserts=disable -gROM_PATH=roms/rom.pce -gSIM_CYCLES="$CYCLES" > sim.log 2>&1
grep -E "SIM_DONE|VRAM DUMP" sim.log | sed 's/.*note): //'
python3 -I "$HERE/tools/frames2png.py" sim/frames frames_ | tee frames.hashes | tail -3
echo "frame hashes: $D/run/frames.hashes   VRAM dump: $D/run/sim/vram_golden.txt"
