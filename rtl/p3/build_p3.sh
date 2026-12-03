#!/bin/sh
# Phase 3 build for the Icepi Zero 45F (core + HDMI picture), open flow.
#   TN=<PCEHeroTN checkout> OSS_CAD=<suite> sh rtl/prep-core.sh WORK     (once)
#   OSS_CAD=<suite> sh rtl/p3/build_p3.sh WORK                            (WORK: no spaces in the path)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$(dirname "$HERE")"); W=$1
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
cd "$W"; mkdir -p p3; cp "$HERE"/pcehero_p3_top.vhd "$HERE"/testpic_rom_pkg.vhd "$HERE"/pll_video.v "$HERE"/p3.lpf p3/
cp "$REPO"/rtl/video/pce_scaler.vhd p3/; mkdir -p hdmi; cp "$REPO"/rtl/hdmi/*.sv hdmi/
python3 -I "$HERE/make_rom_pkg.py" "$REPO/sim/testrom/pcehero-testpic.pce" p3/testpic_rom_pkg.vhd
sv2v -DECP5 hdmi/tmds_channel.sv hdmi/serializer_ecp5_snes.sv hdmi/dvi_tx.sv -w p3/dvi_tx_sv2v.v
CORE=$(cat core.files)
yosys -m ghdl -p "read_verilog p3/pll_video.v; read_verilog -sv p3/dvi_tx_sv2v.v; ghdl --std=08 -frelaxed -fsynopsys $CORE p3/testpic_rom_pkg.vhd p3/pce_scaler.vhd p3/pcehero_p3_top.vhd -e pcehero_p3_top; synth_ecp5 -top pcehero_p3_top -json p3/p3.json; stat" > p3/synth.log
nextpnr-ecp5 --um5g-45k --package CABGA256 --speed 8 --json p3/p3.json --lpf p3/p3.lpf --seed 1 --textcfg p3/p3.cfg > p3/pnr.log 2>&1
ecppack --compress p3/p3.cfg p3/p3.bit
grep -E "Number of cells|LUT4|DP16KD|Max frequency|ERROR" p3/synth.log p3/pnr.log | tail -14
