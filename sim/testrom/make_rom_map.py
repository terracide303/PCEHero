#!/usr/bin/env python3
"""make_rom_map.py SIZE_KB OUT.pce: PCEHero's own HuCard-mapping test ROM (original code, no game data).
SIZE_KB is the file size (a multiple of 8). Every 8 KB bank k holds the byte k at offset $1000. The program maps
MPR4 ($8000) to each of the 128 ROM page numbers 0..$7F in turn, reads $9000 and stores the byte; then it copies the 128
bytes to VRAM words 0..63 (byte 2w low, byte 2w+1 high), where a simulation or an emulator can read them.
So VRAM[0..63] is a map of 'which ROM bank does page N show', i.e. the console's HuCard mapping for that size."""
import sys
kb = int(sys.argv[1]); out = sys.argv[2]
rom = bytearray(kb * 1024)
sf2 = kb == 2560                             # 2.5 MB: Street Fighter II banking, latch at $1FF0-$1FF3, tag = 16 bit
for k in range(kb // 8):
    rom[k * 8192 + 0x1000] = k & 255
    rom[k * 8192 + 0x1001] = k >> 8
c = bytearray()
def op(*b): c.extend(b)
op(0x78, 0xD4, 0xD8)                         # SEI, CSH, CLD
op(0xA9, 0xFF, 0x53, 0x01)                   # MPR0 = I/O page at $0000
op(0xA9, 0xF8, 0x53, 0x02)                   # MPR1 = RAM at $2000
op(0xA2, 0xFF, 0x9A)                         # LDX #$FF, TXS
if not sf2:
    op(0xA2, 0x00)                           # LDX #0
    loop = len(c)
    op(0x8A, 0x53, 0x10)                     # TXA, TAM #$10 (MPR4)
    op(0xAD, 0x00, 0x90)                     # LDA $9000
    op(0x9D, 0x00, 0x22)                     # STA $2200,X
    op(0xE8, 0xE0, 0x80)                     # INX, CPX #$80
    op(0xD0, (loop - (len(c) + 2)) & 255)    # BNE loop
else:
    # for latch L = 0..3: write $9FF0+L (MPR4 = page 0), then pages $40..$7F: 16-bit tags into $2200 + 128 L + 2 i
    for L in range(4):
        op(0xA9, 0x00, 0x53, 0x10)           # LDA #0, TAM #$10
        op(0xA9, L, 0x8D, 0xF0 + L, 0x9F)    # LDA #L, STA $9FF0+L
        op(0xA2, 0x00)                       # LDX #0
        loop = len(c)
        op(0x8A, 0x4A, 0x18, 0x69, 0x40, 0x53, 0x10)   # TXA, LSR A, CLC, ADC #$40, TAM #$10
        base = 0x2200 + 128 * L
        op(0xAD, 0x00, 0x90, 0x9D, base & 255, base >> 8)          # LDA $9000, STA base,X
        op(0xAD, 0x01, 0x90, 0x9D, (base + 1) & 255, (base + 1) >> 8)   # LDA $9001, STA base+1,X
        op(0xE8, 0xE8, 0xE0, 0x80)           # INX, INX, CPX #$80
        op(0xD0, (loop - (len(c) + 2)) & 255)
op(0x03, 0x05, 0x13, 0x00, 0x23, 0x00)       # ST0 #5 (CR), ST1 0, ST2 0: display off, increment +1
op(0x03, 0x00, 0x13, 0x00, 0x23, 0x00)       # MAWR = 0
op(0x03, 0x02)                               # ST0 #2 (VWR)
n = 512 if sf2 else 128
op(0xE3, 0x00, 0x22, 0x02, 0x00, n & 255, n >> 8)   # TIA $2200,$0002,n
op(0x80, 0xFE)                               # BRA *
assert len(c) < 0x1000, len(c)
rom[0:len(c)] = c
rom[0x1FFE:0x2000] = bytes([0x00, 0xE0])     # reset vector $E000 (bank 0 is mapped at $E000 at reset)
open(out, "wb").write(rom)
