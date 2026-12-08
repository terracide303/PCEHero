#!/bin/sh
# usage: mkseeds.sh p6|p8 PREFIX   (netlist build + seed 1, then seeds 2..9 in parallel)
P=$1; X=$2; export OSS_CAD=/tmp/oss-link PATH=/tmp/oss-link/bin:$PATH
cd /tmp/pcehero-link; SEED=1 sh rtl/$P/build_$P.sh /tmp/p8tt > /tmp/${P}${X}_build.out 2>&1
cd /tmp/p8tt
for s in 2 3 4 5 6 7 8 9; do ( nextpnr-ecp5 --45k --package CABGA256 --speed 8 --json $P/$P.json --lpf $P/$P.lpf --seed $s --tmg-ripup --textcfg $P/${X}_$s.cfg > $P/${X}_$s.log 2>&1 ) & done
wait; echo BUILD_DONE >> /tmp/${P}${X}_build.out
