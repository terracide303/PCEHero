#!/bin/sh
# Phase 2 build for the Icepi Zero 45F, open flow (OSS CAD Suite: yosys + GHDL plugin, nextpnr-ecp5).
# Run from a work folder WITHOUT SPACES in its path that has the patched core sources laid out as in
# core.files (src/*.vhd and src/core/*.vhd: PCEHeroTN's rtl/ and source/ files with patches/0002 to 0006 and
# patches/sdpram.vhd applied; see docs/PHASE0-TOOLCHAIN-RESULTS.md) and a p2/ folder holding the files next to this script.
# Not run from the repo itself: the core sources are not in this repo. OSS_CAD = the suite's folder.
set -e
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
python3 -I p2/make_test_rom.py                      # writes test_rom.bin, test_rom_pkg.vhd, expected_writes.txt (in cwd)
CORE=$(cat core.files)
yosys -m ghdl -p "read_verilog p2/pll.v; ghdl --std=08 -frelaxed -fsynopsys $CORE p2/test_rom_pkg.vhd p2/pcehero_p2_top.vhd -e pcehero_p2_top; synth_ecp5 -top pcehero_p2_top -json p2/p2.json; stat" > p2/synth.log
nextpnr-ecp5 --um5g-45k --package CABGA256 --speed 8 --json p2/p2.json --lpf p2/p2.lpf --seed 1 --textcfg p2/p2.cfg > p2/pnr.log
# bitstream (keep local, do not publish): ecppack --compress p2/p2.cfg p2/p2.bit
# simulation: ghdl -a ... $CORE p2/test_rom_pkg.vhd p2/pll_sim.vhd p2/pcehero_p2_top.vhd p2/tb_p2.vhd; ghdl -e tb_p2; ./tb_p2 --ieee-asserts=disable
