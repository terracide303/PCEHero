#!/bin/sh
# Phase 4 build for the Icepi Zero 45F (core + HDMI picture + ROM in the SDRAM, loaded at start-up), open flow.
#   TN=<PCEHeroTN checkout> sh rtl/prep-core.sh WORK     (once)
#   OSS_CAD=<suite> sh rtl/p4/build_p4.sh WORK            (WORK: no spaces in the path)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$(dirname "$HERE")"); W=$1
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
cd "$W"; mkdir -p p4 hdmi; cp "$HERE"/pcehero_p4_core.vhd "$HERE"/pcehero_p4_top.v "$HERE"/pll_p4.v "$HERE"/p4.lpf "$HERE"/pce_rom_sdram3.v "$HERE"/rom_sdram_wrap.v p4/
cp "$REPO"/rtl/video/pce_scaler.vhd p4/; cp "$REPO"/rtl/sdram/sdram_cl2_3ch.v p4/; cp "$REPO"/rtl/hdmi/*.sv hdmi/
python3 -I "$HERE/../p3/make_rom_pkg.py" "$REPO/sim/testrom/pcehero-testpic.pce" p4/testpic_rom_pkg.vhd
sv2v -DECP5 hdmi/tmds_channel.sv hdmi/serializer_ecp5_snes.sv hdmi/dvi_tx.sv -w p4/dvi_tx_sv2v.v
CORE=$(cat core.files)
yosys -m ghdl -p "read_verilog -sv p4/pll_p4.v p4/dvi_tx_sv2v.v p4/sdram_cl2_3ch.v p4/pce_rom_sdram3.v p4/rom_sdram_wrap.v p4/pcehero_p4_top.v; ghdl --std=08 -frelaxed -fsynopsys $CORE p4/testpic_rom_pkg.vhd p4/pce_scaler.vhd p4/pcehero_p4_core.vhd -e pcehero_p4_core; synth_ecp5 -top pcehero_p4_top -json p4/p4.json; stat" > p4/synth.log
nextpnr-ecp5 --um5g-45k --package CABGA256 --speed 8 --json p4/p4.json --lpf p4/p4.lpf --seed 1 --textcfg p4/p4.cfg > p4/pnr.log 2>&1
ecppack --compress p4/p4.cfg p4/p4.bit
grep -E "Total LUT4s|Total DFFs|DP16KD:|TRELLIS_DPR16X4|Max frequency|ERROR" p4/pnr.log | tail -12
