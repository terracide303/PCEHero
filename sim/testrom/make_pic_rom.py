#!/usr/bin/env python3
"""make_pic_rom.py [OUT.pce [DOT]]: DOT = VCE dot clock 0 (5.37 MHz, default), 1 (7.16 MHz) or 2 (10.74 MHz); the picture is the same
256 dots wide in all three, so modes 1 and 2 show it with a wider border. Writes PCEHero's own test picture ROM (8 KB, one bank at $E000, no header).
Original code, nothing from a commercial game. It sets a palette, loads 18 background tiles, a 32x32 map
and 8 sprites, then turns the VDC on and loops. Shows: 16 colour bars, a checker, a gradient tile (all four
bit planes), and sprites on shared lines (sprite attribute table and line buffers)."""
import sys, struct

BASE = 0xE000
rom = bytearray([0xFF] * 0x2000)
def put(addr, data): rom[addr - BASE:addr - BASE + len(data)] = bytes(data)

def rgb(r, g, b): return (g << 6) | (r << 3) | b            # VCE word: GGGRRRBBB
bg_pal = [rgb(0,0,2), rgb(7,7,7), rgb(7,0,0), rgb(0,7,0), rgb(0,0,7), rgb(7,7,0), rgb(0,7,7), rgb(7,0,7),
          rgb(4,4,4), rgb(2,2,2), rgb(7,4,0), rgb(4,0,7), rgb(0,4,7), rgb(7,0,4), rgb(3,7,3), rgb(0,0,0)]
sp_pal = [[0, rgb(7,7,7), bg_pal[p + 1], bg_pal[(p + 9) % 16]] + [rgb(5,5,5)] * 12 for p in range(8)]   # 8 sprite palettes
PAL, SPAL, TILES, BAT, SPR, SAT = 0xE200, 0xE240, 0xE400, 0xE700, 0xEF00, 0xEFC0

put(PAL, b"".join(struct.pack("<H", c) for c in bg_pal))
put(SPAL, b"".join(struct.pack("<H", c) for pal in sp_pal for c in pal))

def tile(rows):                                              # rows: 8 lists of 8 colours -> 16 words (32 bytes)
    p = [[0] * 8 for _ in range(4)]
    for r, row in enumerate(rows):
        for pl in range(4):
            p[pl][r] = sum(((row[x] >> pl) & 1) << (7 - x) for x in range(8))
    return bytes(b for r in range(8) for b in (p[0][r], p[1][r])) + bytes(b for r in range(8) for b in (p[2][r], p[3][r]))
tiles = [tile([[i] * 8] * 8) for i in range(16)]
tiles.append(tile([[1 if (x + y) & 1 else 0 for x in range(8)] for y in range(8)]))
tiles.append(tile([[2 * x for x in range(8)] for y in range(8)]))
put(TILES, b"".join(tiles))                                 # VRAM $1000, tile numbers $100..$111

bat = []
for y in range(32):
    for x in range(32):
        n = 0x100 + (x % 16) if y < 14 else (0x110 if (x + y) & 1 else 0x111) if y < 28 else 0x100
        bat.append(n)
put(BAT, b"".join(struct.pack("<H", n) for n in bat))

def sprite16(planes):                                        # 4 planes x 16 rows of 16 bits -> 64 words
    return b"".join(struct.pack("<H", w) for pl in planes for w in pl)
put(SPR, sprite16([[0xAAAA if r & 1 else 0x5555 for r in range(16)], [0xFFFF] * 16, [0] * 16, [0] * 16]))  # VRAM $2000

sat = b""
for i in range(8):                                           # Y+64, X+32, pattern code, attributes (palette i)
    sat += struct.pack("<HHHH", 64 + 40 + 6 * i, 32 + 20 + 22 * i, 0x100, 0x80 | i)
put(SAT, sat)                                                # VRAM $7F00

c = bytearray()
def op(*b): c.extend(b)
def st(reg, val): op(0x03, reg, 0x13, val & 255, 0x23, val >> 8)          # ST0 reg, ST1 lo, ST2 hi
def tia(src, dst, n): op(0xE3, src & 255, src >> 8, dst & 255, dst >> 8, n & 255, n >> 8)
op(0x78, 0xD4, 0xD8)                                         # SEI, CSH, CLD
op(0xA9, 0xFF, 0x53, 0x01)                                   # LDA #$FF, TAM #1: MPR0 = I/O page, at $0000
op(0xA9, 0xF8, 0x53, 0x02)                                   # LDA #$F8, TAM #2: MPR1 = RAM at $2000 (the stack lives here)
op(0xA2, 0xFF, 0x9A)                                         # LDX #$FF, TXS
st(5, 0x0000)                                                # CR: display off, increment +1 (power-on state is undefined)
DOT = int(sys.argv[2]) if len(sys.argv) > 2 else 0
if DOT == 0: op(0x9C, 0x00, 0x04)                            # STZ $0400 (VCE control: 5.37 MHz dot clock)
else: op(0xA9, DOT, 0x8D, 0x00, 0x04)                        # LDA #DOT, STA $0400 (VCE control: dot clock)
op(0x9C, 0x02, 0x04, 0x9C, 0x03, 0x04)                       # VCE colour address 0
tia(PAL, 0x0404, 32)                                         # 16 background colours
op(0xA9, 0x01, 0x8D, 0x03, 0x04, 0x9C, 0x02, 0x04)           # VCE colour address $100 (sprites)
tia(SPAL, 0x0404, 256)                                       # 8 sprite palettes
for reg, v in ((9, 0), (10, 0x0202), (11, 0x031F), (12, 0x0F02), (13, 0x00EF), (14, 0x0004), (7, 0), (8, 0)):
    st(reg, v)
st(0, 0x0000); op(0x03, 0x02); tia(BAT, 0x0002, 0x800)       # MAWR 0, then VWR: map
st(0, 0x1000); op(0x03, 0x02); tia(TILES, 0x0002, 18 * 32)
st(0, 0x2000); op(0x03, 0x02); tia(SPR, 0x0002, 128)
st(0, 0x7F00); op(0x03, 0x02); tia(SAT, 0x0002, 64)
st(0x13, 0x7F00); st(0x0F, 0x0010)                           # SATB address, auto SATB DMA
st(5, 0x00C0)                                                # CR: background and sprites on
op(0x80, 0xFE)                                               # BRA *
put(0xE000, c)
put(0xE0F0, [0x40])                                          # RTI
rom[0x1FF6:0x2000] = struct.pack("<HHHHH", 0xE0F0, 0xE0F0, 0xE0F0, 0xE0F0, 0xE000)
out = sys.argv[1] if len(sys.argv) > 1 else "pcehero-testpic.pce"
open(out, "wb").write(rom)
print(out, len(rom), "bytes, code", len(c), "bytes")
