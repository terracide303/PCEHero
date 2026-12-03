#!/bin/sh
# Put the CD drive into a checkout of MiSTle-Dev/FPGA-Companion (the RP2350 build): sh firmware/apply.sh /path/to/FPGA-Companion
# Copies firmware/pcecd to <checkout>/src/pcecd and applies fpga-companion-pcecd.patch (hooks in main.c, sysctrl.c, sdc.c and rp2040/CMakeLists.txt).
# Built for the RP2350 with:  cd src/rp2040 && mkdir build && cd build && cmake -DBOARD=PICO2 .. && make   (needs the Pico SDK; not done on the development Mac)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); FC=$1
[ -f "$FC/src/sdc.c" ] || { echo "usage: sh firmware/apply.sh <FPGA-Companion checkout>"; exit 2; }
rm -rf "$FC/src/pcecd"; mkdir -p "$FC/src/pcecd"
(cd "$HERE/pcecd" && tar --exclude=host --exclude=shim_host.cpp --exclude=host_fpga.h -cf - .) | (cd "$FC/src/pcecd" && tar xf -)
(cd "$FC" && patch -p1 --binary < "$HERE/fpga-companion-pcecd.patch")
echo "done: src/pcecd added, 4 files patched"
