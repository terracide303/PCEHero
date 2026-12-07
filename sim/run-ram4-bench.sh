#!/bin/sh
# The block-RAM cache client (rtl/p8/pce_ram_sdram4.v) against the unit bench (rtl/p8/tb_ram_sdram3.v: random reads, writes and read-modify-write in a golden-array check), two traffic mixes, two seeds each.
#   SPACE_FREE_SUITE=<suite without a space> sh sim/run-ram4-bench.sh [CLIENT.v]       (CLIENT.v: another copy of the client, e.g. sim/ref/pce_ram_sdram4_prefetch_race.v: must FAIL)
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); S=$SPACE_FREE_SUITE; export PATH="$S/bin:$PATH"
CL=${1:-$REPO/rtl/p8/pce_ram_sdram4.v}; T=$(mktemp -d); BAD=0
for seed in 1 2; do for mix in "" "-DCODELIKE"; do
    iverilog -B "$S/lib/ivl" -g2012 -DPCEHERO_BSRAM_4MB -DCLIENT4 $mix -DSEEDV=$seed -Ptb_ram_sdram3.N=20000 -o "$T/tb.vvp" "$REPO/rtl/p8/tb_ram_sdram3.v" "$CL" "$REPO/rtl/p8/pce_ram_sdram3.v" "$REPO/rtl/p8/pce_ram_sdram2.v" "$REPO/rtl/sdram/sdram_cl2_3ch.v" "$REPO/rtl/sdram/sdram_model.v" || exit 2
    r=$(vvp -M "$S/lib/ivl" "$T/tb.vvp" | grep -a "RAM CLIENT"); echo "seed $seed $mix: $r" | cut -c1-170
    echo "$r" | grep -q "PASS" || BAD=1
done; done
rm -rf "$T"
[ $BAD -eq 0 ] && echo "RAM4 BENCH: PASS" || echo "RAM4 BENCH: FAIL"
