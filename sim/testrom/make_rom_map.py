#!/usr/bin/env python3
"""make_rom_map.py SIZE_KB OUT.pce: PCEHero's own HuCard-mapping test ROM (original code, no game data).
SIZE_KB is the file size (a multiple of 8). Every 8 KB bank k holds the byte k at offset $1000. The program maps
MPR4 ($8000) to each of the 128 ROM page numbers 0..$7F in turn, reads $9000 and stores the byte; then it copies the 128
bytes to VRAM words 0..63 (byte 2w low, byte 2w+1 high), where a simulation or an emulator can read them.
So VRAM[0..63] is a map of 'which ROM bank does page N show', i.e. the console's HuCard mapping for that size."""
import sys
kb = int(sys.argv[1]); out = sys.argv[2]
rom = bytearray(kb * 1024)
for k in range(kb // 8):
    rom[k * 8192 + 0x1000] = k & 255
c = bytearray()
def op(*b): c.extend(b)
op(0x78, 0xD4, 0xD8)                         # SEI, CSH, CLD
op(0xA9, 0xFF, 0x53, 0x01)                   # MPR0 = I/O page at $0000
op(0xA9, 0xF8, 0x53, 0x02)                   # MPR1 = RAM at $2000
op(0xA2, 0xFF, 0x9A)                         # LDX #$FF, TXS
op(0xA2, 0x00)                               # LDX #0
loop = len(c)
op(0x8A, 0x53, 0x10)                         # TXA, TAM #$10 (MPR4)
op(0xAD, 0x00, 0x90)                         # LDA $9000
op(0x9D, 0x00, 0x22)                         # STA $2200,X
op(0xE8, 0xE0, 0x80)                         # INX, CPX #$80
op(0xD0, (loop - (len(c) + 2)) & 255)        # BNE loop
op(0x03, 0x05, 0x13, 0x00, 0x23, 0x00)       # ST0 #5 (CR), ST1 0, ST2 0: display off, increment +1
op(0x03, 0x00, 0x13, 0x00, 0x23, 0x00)       # MAWR = 0
op(0x03, 0x02)                               # ST0 #2 (VWR)
op(0xE3, 0x00, 0x22, 0x02, 0x00, 0x80, 0x00) # TIA $2200,$0002,128
op(0x80, 0xFE)                               # BRA *
assert len(c) < 0x1000
rom[0:len(c)] = c
rom[0x1FFE:0x2000] = bytes([0x00, 0xE0])     # reset vector $E000 (bank 0 is mapped at $E000 at reset)
open(out, "wb").write(rom)
