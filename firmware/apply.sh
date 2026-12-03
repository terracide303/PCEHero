#!/bin/sh
# Put the CD drive into a checkout of MiSTle-Dev/FPGA-Companion (the RP2350 build): sh firmware/apply.sh /path/to/FPGA-Companion
# Copies firmware/pcecd to <checkout>/src/pcecd and applies fpga-companion-pcecd.patch (hooks in main.c, sysctrl.c, sdc.c and rp2040/CMakeLists.txt).
# Built for the RP2350 with:  cd src/rp2040 && mkdir build && cd build && cmake -DBOARD=PICO2 .. && make   (needs the Pico SDK; not done on the development Mac)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); FC=$1
[ -f "$FC/src/sdc.c" ] || { echo "usage: sh firmware/apply.sh <FPGA-Companion checkout>"; exit 2; }
rm -rf "$FC/src/pcecd"; mkdir -p "$FC/src/pcecd"
(cd "$HERE/pcecd" && tar --exclude=host --exclude=shim_host.cpp --exclude=host_fpga.h -cf - .) | (cd "$FC/src/pcecd" && tar xf -)
(cd "$FC" && patch -p1 --binary --forward --batch < "$HERE/fpga-companion-pcecd.patch")   # --forward: skip hunks that are already there instead of reversing them
# one local change to the COPY of MiSTer's pcecdd.cpp (the vendored original in the repo stays as it is): the .cue text buffer in LoadCUE is a static 100 KB; a .cue file is a few hundred bytes
sed -i.bak 's/static char toc\[100 \* 1024\];/static char toc[16 * 1024];/' "$FC/src/pcecd/support/pcecd/pcecdd.cpp" && rm -f "$FC/src/pcecd/support/pcecd/pcecdd.cpp.bak"
grep -q "toc\[16 \* 1024\]" "$FC/src/pcecd/support/pcecd/pcecdd.cpp" || { echo "the .cue buffer line was not found"; exit 1; }
echo "done: src/pcecd added, 4 files patched, .cue buffer 16 KB"
