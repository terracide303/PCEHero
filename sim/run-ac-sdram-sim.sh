#!/bin/sh
# Phase 8: the Arcade Card in the whole core, with the real two-port RAM client (CD RAM on the controller's BSRAM port, card RAM on its RV port) and the SDRAM model.
# yosys writes a Verilog netlist from the VHDL core (ARCADE_CARD = MiSTer's arcade.sv through sv2v), iverilog runs it. From the repo root:
#   TN=<PCEHeroTN checkout> sh rtl/prep-core.sh WORK       (once; WORK without spaces)
#   OSS_CAD=<suite> sh sim/run-ac-sdram-sim.sh WORK [noac|rvwN|overlap|cache|exec|execc]
#     (none: card on, must PASS; noac: the MCU does not switch the card on, the same program must then see no card: passes with the expectations of that case;
#      rvw1: the RV read wait is cut to 1 clock: must FAIL, a negative control for the timing of the RV read data;
#      overlap: the controller without PCEHERO_BSRAM_4MB, CD RAM inside the card RAM's window: must FAIL)
set -e
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE"); W=$1
export GHDL_PREFIX="$OSS_CAD/lib/ghdl"; export PATH="$OSS_CAD/bin:$PATH"
D="$W/acsdram"; rm -rf "$D"; mkdir -p "$D"; cd "$D"
DEF="-DPCEHERO_BSRAM_4MB"
[ "$2" = noac ] && DEF="$DEF -DNOAC"
case "$2" in cache|cachex) DEF="$DEF -DCACHE -DTMO=40000000000";; esac     # the cached client (rtl/p8/pce_ram_sdram3.v): the same test must PASS (gives up after 40 ms)                      # the cached RAM client (pce_ram_sdram3): the same test must PASS
[ "$2" = brm ] && DEF="$DEF -DBRM"                          # backup memory: the core writes and reads page $F7 (2 KB in logic, rtl/cd/pce_brm.v), the MCU's copy is checked
[ "$2" = brm0 ] && DEF="$DEF -DBRM -DBRMOFF"                  # negative control: the core reads zeros from the backup memory, as before the memory existed: must FAIL
[ "$2" = exec ] && DEF="$DEF -DEXEC"                        # speed test: a loop copied into CD RAM and run from there, uncached client; prints the finish time
[ "$2" = execc ] && DEF="$DEF -DEXEC -DCACHE"               # the same with the cached client
[ "$2" = e2 ] && DEF="$DEF -DEXEC"                          # speed test 2 (a 1.2 KB code body run 16 times from CD RAM): uncached client
[ "$2" = e2c ] && DEF="$DEF -DEXEC -DCACHE"                 # ... the 64-word cache client (pce_ram_sdram3)
[ "$2" = e24 ] && DEF="$DEF -DEXEC -DCACHE4"                # ... the block-RAM cache client (pce_ram_sdram4)
[ "$2" = t3 ] && DEF="$DEF -DEXEC"                          # block-copy test (TII into CD RAM, read back): uncached client
[ "$2" = t3c ] && DEF="$DEF -DEXEC -DCACHE"                 # ... the 64-word cache client
[ "$2" = t34 ] && DEF="$DEF -DEXEC -DCACHE4"                # ... the block-RAM cache client
[ "$2" = exec4 ] && DEF="$DEF -DEXEC -DCACHE4"             # the same with the block-RAM cache client (pce_ram_sdram4)
[ "$2" = cache4 ] && DEF="$DEF -DCACHE4 -DTMO=40000000000"    # the Arcade Card test with the block-RAM cache client: must PASS
[ "$2" = trace ] && DEF="$DEF -DPCTRACE -DTMO=20000000000"          # where is the CPU every 0.5 ms (debugging)
case "$2" in rvw[0-9]) DEF="$DEF -DRVW=${2#rvw} -DTMO=60000000000";; esac          # a hanging control gives up after 60 ms
[ "$2" = overlap ] && DEF="-DTMO=60000000000"          # controller as it was (BSRAM at 3 MB, inside the RV window): must FAIL
case "$2" in exec|execc|exec4) python3 -I "$HERE/testrom/make_ac_rom.py" ac.pce --exec >/dev/null;; t3|t3c|t34) python3 -I "$HERE/testrom/make_ac_rom.py" ac.pce --tii >/dev/null;; e2|e2c|e24) python3 -I "$HERE/testrom/make_ac_rom.py" ac.pce --exec2 >/dev/null;; brm|brm0) python3 -I "$HERE/testrom/make_ac_rom.py" ac.pce --brm >/dev/null;; *) python3 -I "$HERE/testrom/make_ac_rom.py" ac.pce >/dev/null;; esac
xxd -p -c1 ac.pce > rom.hex
for f in sc_fifo_fwft dc_fifo_fwft SCSI_FIFO CDDA_FIFO CDSUBC_FIFO cd_spi; do cp "$REPO/rtl/cd/$f.vhd" .; done
for f in cd SCSI MSM5205; do cp "$W/tn/source/mister/cd/$f.vhd" .; done
cp "$REPO/rtl/video/pce_scaler_crt.vhd" "$REPO/rtl/p8/pcehero_p8_core.vhd" .
sv2v "$W/tn/source/mister/arcade.sv" -w arcade.v
CDF="cd_spi.vhd sc_fifo_fwft.vhd dc_fifo_fwft.vhd SCSI_FIFO.vhd CDDA_FIFO.vhd CDSUBC_FIFO.vhd MSM5205.vhd SCSI.vhd cd.vhd"
LIST=$(cat "$W/core.files" | sed "s# src/core/cd_stub.vhd# CDFILES#" | sed "s#CDFILES#$CDF#" | sed "s#src/#$W/src/#g")
yosys -q -m ghdl -p "read_verilog -sv arcade.v; ghdl --std=08 -frelaxed -fsynopsys -gUART_DIV=8 -gRST_BITS=4 $LIST pce_scaler_crt.vhd pcehero_p8_core.vhd -e pcehero_p8_core; proc; opt_clean; write_verilog -noattr core_p8.v" 2>&1 | grep -i "error" || true
python3 -I - <<'PY'
import re
t = open("core_p8.v").read()
t = re.sub(r"^  reg (?:\[[^\]]+\] )?(?:\\\S+ |[A-Za-z_$][\w$.]*);$", lambda m: m.group(0)[:-1] + " = 0;", t, flags=re.M)
open("core_p8.v", "w").write(t)
PY
iverilog -B "$OSS_CAD/lib/ivl" -g2012 $DEF -o tb.vvp "$HERE/tb_ac_sdram.v" core_p8.v "$REPO/rtl/p8/pce_ram_sdram2.v" "$REPO/rtl/p8/pce_ram_sdram3.v" "$REPO/rtl/p8/pce_ram_sdram4.v" "$REPO/rtl/sdram/sdram_cl2_3ch.v" "$REPO/rtl/sdram/sdram_model.v" "$REPO/rtl/cd/pce_brm.v"
vvp -M "$OSS_CAD/lib/ivl" tb.vvp | grep -a -E "FAIL|PASS|lines:|cpu_a|stall:|finished at|first X|access |backup memory"
