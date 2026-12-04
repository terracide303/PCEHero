#!/bin/sh
# HuCard mapping check: run the tagged-bank ROM (testrom/make_rom_map.py) of SIZE_KB through the patched core in GHDL
# with the ROM size input set as the top does (ROM_SZ = size in 64 KB units), and print VRAM words 0..63 = which ROM bank
# each of the 128 ROM page numbers shows. sim/tools/gg_rom_map.py gives the same table from Geargrafx.
#   sh sim/run-rom-map-sim.sh WORK SIZE_KB        (WORK has no spaces; needs TN, OSS_CAD like run-sim.sh)
# The standard testbench has a 256 KB ROM and ROM_SZ 4; this copies it with a 1 MB ROM and the ROM_SZ of the size under test.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); WORK=$1; KB=$2
[ -n "$WORK" ] && [ -n "$KB" ] || { echo "usage: $0 WORK SIZE_KB"; exit 2; }
mkdir -p "$WORK/rommap"
SZ=$(python3 -c "print('%02x' % (($KB * 1024) >> 16))")
python3 "$HERE/testrom/make_rom_map.py" "$KB" "$WORK/rommap/map$KB.pce"
if [ "$KB" -gt 1024 ]; then AW=4194303; AB=21; NW=256; else AW=1048575; AB=19; NW=64; fi     # 2.5 MB: 4 MB array, 22-bit address
sed -e "s/array (0 to 262143)/array (0 to $AW)/" -e "s/ROM_A(17 downto 0)/ROM_A($AB downto 0)/g" \
    -e "s/signal ROM_SZ    : std_logic_vector(7 downto 0) := x\"04\"/signal ROM_SZ    : std_logic_vector(7 downto 0) := x\"$SZ\"/" \
    -e 's/signal ROM_POP   : std_logic := .1./signal ROM_POP   : std_logic := '"'0'"'/' \
    "$HERE/pce_tb_ghdl_llvm.vhd" > "$WORK/rommap/tb.vhd"
grep -c "x\"$SZ\"" "$WORK/rommap/tb.vhd" >/dev/null
TB_FILE="$WORK/rommap/tb.vhd" sh "$HERE/run-sim.sh" -c 600000 -r "$WORK/rommap/map$KB.pce" -w "$WORK/rommap/w$KB" > "$WORK/rommap/run$KB.log" 2>&1 || { tail -20 "$WORK/rommap/run$KB.log"; exit 1; }
V="$WORK/rommap/w$KB/patched/run/sim/vram_golden.txt"
python3 - "$V" $NW > "$WORK/rommap/sim$KB.txt" <<'P'
import sys
n = int(sys.argv[2]); w = [0] * n
for ln in open(sys.argv[1]):
    a, v = ln.strip().split(": "); a = int(a[1:], 16)
    if a < n: w[a] = int(v, 16)
print(" ".join("%d" % (w[i // 2] >> (8 * (i & 1)) & 255) for i in range(2 * n)))
P
cat "$WORK/rommap/sim$KB.txt"
