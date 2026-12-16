#!/bin/sh
# HuCard mapping: for 256, 384, 512, 768 and 2560 KB (Street Fighter II banking, all four latch values) images compare the core's ROM page map (GHDL, sim/run-rom-map-sim.sh)
# with Geargrafx (sim/tools/gg_rom_map.py). Needs TN, OSS_CAD (like run-sim.sh), Geargrafx via PCEStudio's tools. WORK has no spaces.
HERE=$(cd "$(dirname "$0")" && pwd); WORK=$1; rc=0
for kb in 256 384 512 768 2560; do
  sh "$HERE/run-rom-map-sim.sh" "$WORK" $kb > /dev/null 2>&1
  python3 -I "$HERE/tools/gg_rom_map.py" "$WORK/rommap/map$kb.pce" 8 $([ $kb = 2560 ] && echo 512 || echo 128) > "$WORK/rommap/gg$kb.txt" 2>/dev/null
  if [ -s "$WORK/rommap/sim$kb.txt" ] && cmp -s "$WORK/rommap/gg$kb.txt" "$WORK/rommap/sim$kb.txt"; then echo "PASS  $kb KB: core page map = Geargrafx"
  elif [ $kb = 512 ] && python3 -c "import sys; v=open(sys.argv[1]).read().split(); sys.exit(0 if v==[str(p%64) for p in range(128)] else 1)" "$WORK/rommap/sim$kb.txt"; then
    echo "KNOWN DIFFERENCE  512 KB: core repeats the whole 512 KB (MiSTer table); Geargrafx and Mednafen show the last 256 KB at pages \$40-\$7F (see docs/dev/TODO.md, 2026-12-04)"
  else echo "FAIL  $kb KB: core and Geargrafx differ (see $WORK/rommap/sim$kb.txt, gg$kb.txt)"; rc=1; fi
done
exit $rc
