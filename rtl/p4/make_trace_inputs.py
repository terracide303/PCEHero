#!/usr/bin/env python3
"""make_trace_inputs.py ROM.pce OUTDIR: writes the files tb_rom_sdram.v reads from its working folder: testpic_words.hex (the SDRAM image, 16-bit words,
little endian) and testpic_bytes.hex (the expected bytes). The read trace rom_trace.txt comes from the core simulation (see docs/dev/PHASE0-TOOLCHAIN-RESULTS.md)."""
import sys, os
rom = open(sys.argv[1], "rb").read(); out = sys.argv[2]
open(os.path.join(out, "testpic_words.hex"), "w").write("".join("%04X\n" % (rom[2*i] | (rom[2*i+1] << 8)) for i in range(len(rom) // 2)))
open(os.path.join(out, "testpic_bytes.hex"), "w").write("".join("%02X\n" % b for b in rom))
