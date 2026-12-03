#!/bin/sh
# Simulate the phase 3 top (core + scaler, DVI stand-in writes the picture) with GHDL and check one output picture against the console's own frame.
#   TN=<PCEHeroTN checkout> sh rtl/prep-core.sh WORK        (once; WORK without spaces)
#   OSS_CAD=<suite> sh rtl/p3/sim_p3.sh WORK [SIM_US]       (default 125000 us of 50 MHz time = about 7 output frames, about 5 minutes)
# The raw frame comes from the same ROM run through sim/run-sim.sh (sim/work/patched/run/sim/frames/frame_4.txt), unless RAW is set.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$(dirname "$HERE")"); W=$1; US=${2:-125000}
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
RAW=${RAW:-"$REPO/sim/work/patched/run/sim/frames/frame_4.txt"}
ROM=${ROM:-"$REPO/sim/testrom/pcehero-testpic.pce"}; NAME=$(basename "$ROM" .pce)    # another test ROM: ROM=sim/testrom/pcehero-testpic-dot1.pce RAW=<its frame>
cd "$W"; mkdir -p "p3sim-$NAME"; cd "p3sim-$NAME"
python3 -I "$HERE/make_rom_pkg.py" "$ROM" testpic_rom_pkg.vhd
for f in ../$(cat ../core.files | sed 's# # ../#g') testpic_rom_pkg.vhd "$REPO/rtl/video/pce_scaler.vhd" "$HERE/pll_video_sim.vhd" "$HERE/dvi_tx_sim.vhd" "$HERE/pcehero_p3_top.vhd" "$HERE/tb_p3.vhd"; do
    ghdl -a --std=08 -frelaxed -fsynopsys "$f" 2>&1 | grep -i " error" || true
done
ghdl -e --std=08 -frelaxed -fsynopsys tb_p3 2>&1 | grep -i " error" || true
mkdir -p run/out; cp tb_p3 run/; cd run
./tb_p3 --ieee-asserts=disable -gSIM_US=$US 2>&1 | grep -E "SIM_DONE" || true
python3 -I "$HERE/check_hdmi.py" out/hdmi_6.txt "$RAW"
