#!/bin/sh
# Lay out PCEHeroTN's core sources, patched for the open flow, in a work folder (the core is not in this repo, only the patches).
#   TN=/path/to/PCEHeroTN sh rtl/prep-core.sh WORKDIR
# Writes WORKDIR/src/*.vhd, WORKDIR/src/core/*.vhd and WORKDIR/core.files (the file list, in analysis order). WORKDIR must have
# no spaces in its path (yosys' ghdl command splits on them). Applies patches 0001 to 0007 and adds patches/sdpram.vhd.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); W=$1
[ -d "$TN/rtl" ] && [ -n "$W" ] || { echo "usage: TN=<PCEHeroTN checkout> sh rtl/prep-core.sh WORKDIR"; exit 2; }
case "$W" in *" "*) echo "WORKDIR must not contain a space"; exit 2;; esac
rm -rf "$W/tn" "$W/src"; mkdir -p "$W/tn/source" "$W/src/core"
cp -R "$TN/rtl" "$W/tn/rtl"; cp -R "$TN/source/mister" "$W/tn/source/mister"
for p in "$REPO"/patches/000[1-7]-*.patch; do patch -s -p1 -d "$W/tn" < "$p"; done
T="$W/tn"; M="$T/source/mister"; H="$M/HUC6280"
cp "$REPO/patches/sdpram.vhd" "$T/rtl/init_pkg.vhd" "$T/rtl/dpram.vhd" "$T/rtl/dprom.vhd" "$M/CEGen.vhd" "$T/rtl/huc6260.vhd" "$T/rtl/huc6270.vhd" "$T/rtl/psg.vhd" "$W/src/"
cp "$H/HUC6280_PKG.vhd" "$H/AddSubBCD.vhd" "$H/HUC6280_ALU.vhd" "$H/HUC6280_AG.vhd" "$H/HUC6280_MC.vhd" "$H/HUC6280_CPU.vhd" "$H/HUC6280.vhd" "$M/huc6202.vhd" "$T/rtl/cd_stub_mist.vhd" "$T/rtl/pce_top_extram.vhd" "$W/src/core/"
echo "src/init_pkg.vhd src/sdpram.vhd src/dpram.vhd src/dprom.vhd src/CEGen.vhd src/huc6260.vhd src/huc6270.vhd src/psg.vhd src/core/HUC6280_PKG.vhd src/core/AddSubBCD.vhd src/core/HUC6280_ALU.vhd src/core/HUC6280_AG.vhd src/core/HUC6280_MC.vhd src/core/HUC6280_CPU.vhd src/core/HUC6280.vhd src/core/huc6202.vhd src/core/cd_stub_mist.vhd src/core/pce_top_extram.vhd" > "$W/core.files"
echo "core sources in $W/src, list in $W/core.files"
