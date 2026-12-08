#!/bin/sh
# Runs the quick simulations one after the other and prints one line each: PASS / FAIL (a script counts as PASS when its output has "PASS" and no "FAIL").
# The memtest with -DBREAK is a negative control: it must FAIL, and that counts as OK. About 10 to 15 minutes in all (each ADPCM run takes about 4; there are three). From the repo root:
#   TN=<PCEHeroTN checkout> OSS_CAD=<suite> SPACE_FREE_SUITE=<symlink to the suite without a space> WORK=<work folder without spaces> sh sim/run-all-quick.sh
# WORK is made with:  TN=... sh rtl/prep-core.sh WORK   (once). Not in the list (long or needs more): sim/run-sim.sh, rtl/p3/sim_p3.sh, the builds.
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE")
[ -n "$WORK" ] && [ -n "$OSS_CAD" ] && [ -n "$SPACE_FREE_SUITE" ] && [ -d "$TN/rtl" ] || { echo "set TN, WORK, OSS_CAD and SPACE_FREE_SUITE (see the header)"; exit 2; }
cd "$REPO"; BAD=0
run() {   # run NAME EXPECT(pass|fail) COMMAND...
    name=$1; want=$2; shift 2
    out=$("$@" 2>&1); p=$(echo "$out" | grep -c "PASS"); f=$(echo "$out" | grep -c "FAIL")
    if [ "$want" = pass ]; then [ "$p" -gt 0 ] && [ "$f" -eq 0 ] && r=PASS || r=FAIL; else [ "$f" -gt 0 ] && r="FAIL (expected, negative control)" || r="UNEXPECTED PASS"; fi
    echo "$r  $name"; case "$r" in PASS|"FAIL (expected"*) ;; *) BAD=$((BAD+1));; esac
}
run "cd_spi byte-level link"                 pass sh rtl/cd/sim_cd_spi.sh
run "CD path: TUR, dir info, READ(6), audio" pass sh rtl/cd/sim_cd_scsi.sh
run "pce_companion SPI handshake"            pass sh rtl/mistle/sim_companion_spi.sh
run "SDRAM memtest (snescore controller)"    pass sh rtl/p4/sim_memtest3.sh
run "SDRAM memtest, one bit broken"          fail sh rtl/p4/sim_memtest3.sh -DBREAK
run "ROM adapter, 384 KB image"              pass sh rtl/p4/sim_rom_big.sh 393216
run "CD RAM client"                          pass sh rtl/p6/sim_ram_sdram.sh
run "HDMI audio, stand-in raster"            pass sh rtl/p7/sim_hdmi_audio.sh
run "HDMI audio, real scaler raster"         pass sh rtl/p7/sim_hdmi_audio_real.sh
run "whole core + CD: TUR and CD RAM"        pass sh sim/run-cd-core-sim.sh "$WORK"
run "whole core + CD: READ(6) sector"        pass sh sim/run-cd-core-sim.sh "$WORK" read6
run "whole core + CD: CD-DA play"            pass sh sim/run-cd-core-sim.sh "$WORK" play
run "whole core + CD: real RAM client"       pass sh sim/run-cd-sdram-sim.sh "$WORK"
run "whole core + CD: ADPCM load and play"   pass sh sim/run-cd-sdram-sim.sh "$WORK" adpcm
run "whole core + CD: sector by DMA into ADPCM RAM, play" pass sh sim/run-cd-sdram-sim.sh "$WORK" adma
run "same, empty sector (negative control)"  fail sh sim/run-cd-sdram-sim.sh "$WORK" adma0
run "whole core + Arcade Card: card RAM and CD RAM" pass sh sim/run-ac-sdram-sim.sh "$WORK"
run "same, card switched off (card absent)"  pass sh sim/run-ac-sdram-sim.sh "$WORK" noac
run "same, RV read wait too short (negative control)" fail sh sim/run-ac-sdram-sim.sh "$WORK" rvw1
run "same, CD RAM overlapping card RAM (negative control)" fail sh sim/run-ac-sdram-sim.sh "$WORK" overlap
run "Arcade Card RAM client with read cache (unit bench)" pass sh rtl/p8/sim_ram_sdram3.sh
run "same, code-like traffic"                pass env SPACE_FREE_SUITE="$SPACE_FREE_SUITE" sh rtl/p8/sim_ram_sdram3.sh -DCODELIKE
run "whole core + Arcade Card with the cached client" pass sh sim/run-ac-sdram-sim.sh "$WORK" cache
run "code from CD RAM: cached client at least 25% faster" pass sh sim/check-cache-speed.sh "$WORK"
run "colour bars when the core gives no picture"   pass env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-small-rtl-sim.sh video
run "button filter: debounce and stuck button"      pass env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-small-rtl-sim.sh button
run "button filter: held at power-on"               pass env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-small-rtl-sim.sh boot
run "button filter, guard too long (negative control)" fail env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-small-rtl-sim.sh buttonctl
run "HDMI transmitter equals hdl-util on the standard raster" pass env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-hdmi-tx-compare.sh
run "HDMI transmitter equals hdl-util at 910 on the board raster" pass env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-hdmi-tx-compare2.sh
run "whole core: a PSG note moves the sound output"   pass sh sim/run-cd-core-sim.sh "$WORK" psg
run "same, channel never switched on (negative control)" fail env PSG_OFF=1 sh sim/run-cd-core-sim.sh "$WORK" psg
run "scaler raster never stops (idle bars, console on/off/on)" pass env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-scaler-continuous.sh
run "same, the scaler before this change (negative control)" fail env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-scaler-continuous.sh sim/ref/pce_scaler_before_continuous.vhd
run "same, without the re-align on a new line phase (negative control)" fail env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-scaler-continuous.sh sim/ref/pce_scaler_without_phase_check.vhd
run "second game does not read the first one's cache"      pass env SPACE_FREE_SUITE="$SPACE_FREE_SUITE" sh rtl/p4/sim_rom_reload.sh
run "same, adapter before the fix (negative control)"       fail env SPACE_FREE_SUITE="$SPACE_FREE_SUITE" ADAPTER=sim/ref/pce_rom_sdram3_before_reload_fix.v sh rtl/p4/sim_rom_reload.sh
run "CD RAM block-RAM cache client: random bench, 4 runs"     pass env SPACE_FREE_SUITE="$SPACE_FREE_SUITE" sh sim/run-ram4-bench.sh
run "same, client with the prefetch race (negative control)"  fail env SPACE_FREE_SUITE="$SPACE_FREE_SUITE" sh sim/run-ram4-bench.sh sim/ref/pce_ram_sdram4_prefetch_race.v
run "CRT scanlines stage (menu toggle)"                  pass env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-scanlines-sim.sh
run "same, the line parity never flips (negative control)" fail env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-scanlines-sim.sh sim/ref/pce_scanlines_no_flip.v
run "four-line CRT scaler: same picture, taps, no collisions" pass env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-scaler-crt.sh
run "same, the picture moves two rows when scanlines switch on (negative control)" fail env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-scaler-crt.sh sim/ref/pce_scaler_crt_picture_moves.vhd
run "four-line CRT scaler: raster never stops" pass env OSS_CAD="$SPACE_FREE_SUITE" sh sim/run-scaler-continuous-crt.sh
run "pad protocol: 2 buttons, Turbo Tap, 6 buttons, turbo" pass env OSS_CAD="$OSS_CAD" sh sim/run-joypad-sim.sh
run "same, the 6-button toggle never happens (negative control)" fail env OSS_CAD="$OSS_CAD" sh sim/run-joypad-sim.sh sim/ref/joypad_no_six.v
run "OSD audio mixer: levels, main volume, clamping" pass env OSS_CAD="$OSS_CAD" sh sim/run-audio-mix-sim.sh
run "same, no clamping (negative control)" fail env OSS_CAD="$OSS_CAD" sh sim/run-audio-mix-sim.sh sim/ref/pce_audio_mix_noclip.v
run "backup memory: the core writes and reads page $F7, the MCU copy matches"   pass env OSS_CAD="$OSS_CAD" sh sim/run-ac-sdram-sim.sh "$WORK" brm
run "same, the core reads zeros from the backup memory (negative control)"   fail env OSS_CAD="$OSS_CAD" sh sim/run-ac-sdram-sim.sh "$WORK" brm0
run "HDMI sound across game switches (real four-line scaler, re-align in blanking)" pass env SPACE_FREE_SUITE="$SPACE_FREE_SUITE" sh rtl/p7/sim_hdmi_audio_switch.sh
run "same, the scaler that re-aligns inside the picture (negative control)" fail env SPACE_FREE_SUITE="$SPACE_FREE_SUITE" HS_TO_DE=0 sh rtl/p7/sim_hdmi_audio_switch.sh sim/ref/pce_scaler_crt_picture_moves.vhd
run "firmware: CD drive code on the PC (host test)" pass make -C firmware/pcecd/host test
[ $BAD -eq 0 ] && echo "ALL OK" || echo "$BAD PROBLEM(S)"
exit $BAD
