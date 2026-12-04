#!/bin/sh
# Speed of code running from CD RAM through the whole core, uncached client (pce_ram_sdram2) against the cached one (pce_ram_sdram3): the same 14-byte loop (8 x 256 iterations) is copied
# into CD RAM and run from there (sim/testrom/make_ac_rom.py --exec). PASS when both give the right result and the cached run is at least 25% shorter. Prints both finish times.
#   OSS_CAD=<suite> sh sim/check-cache-speed.sh WORK
HERE=$(cd "$(dirname "$0")" && pwd); W=$1
a=$(sh "$HERE/run-ac-sdram-sim.sh" "$W" exec 2>&1); b=$(sh "$HERE/run-ac-sdram-sim.sh" "$W" execc 2>&1)
ta=$(echo "$a" | sed -n 's/.*finished at \([0-9]*\) ns.*/\1/p'); tb=$(echo "$b" | sed -n 's/.*finished at \([0-9]*\) ns.*/\1/p')
echo "uncached: $ta ns, cached: $tb ns"
if echo "$a" | grep -q "SIM: PASS" && echo "$b" | grep -q "SIM: PASS" && [ -n "$ta" ] && [ -n "$tb" ] && [ $((tb * 100)) -lt $((ta * 75)) ]; then echo "PASS: cached client at least 25% faster ($ta -> $tb ns)"; else echo "FAIL: cache speed check"; fi
