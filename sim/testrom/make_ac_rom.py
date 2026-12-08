#!/usr/bin/env python3
"""make_ac_rom.py [OUT.pce [--noac]]: PCEHero's own Arcade Card + CD RAM test, an 8 KB image (one bank at $E000, no header). Original code, nothing from a commercial program.
What it does (the Arcade Card is four ports at $1A00-$1AFF; port 0 is used: $1A00 data, $1A02-04 base, $1A05-06 offset, $1A07-08 increment, $1A09 control; $1AFF reads $51; pages $40-$43 are direct windows):
  1. CD RAM (page $80 at $4000): write 255 bytes (X xor $5A);
  2. Arcade Card RAM, 255 bytes at base 0 (value X), 255 bytes at base $1FFF00 (value X xor $A5), 16 bytes at base $100000 (value X xor $3C): through the data port with auto-increment;
  3. ports 1 to 3 and the shift/rotate unit are checked as well (words 7 to 13);
  3b. read all back and count matches: low region again after the others were written (no aliasing of address bit 20 or 21), high region, the 1 MB region; read the card's id byte;
     read one byte through the direct window (page $40 at $6000, port 0 at offset 5: the byte at address 5 = 5);
  4. check the CD RAM again (the card RAM and CD RAM must not overlap in the SDRAM);
  5. results as VRAM words 0..13 (the first 32 VRAM writes go out through the core's UART logger), then BEEF pads.
Expected words: 0 = low matches $FF, 1 = high matches $FF, 2 = 1 MB region matches $10, 3 = CD RAM matches $FF, 4 = id byte $51, 5 = window byte $05, 6 = low region again $FF,
7 to 10 = shift unit (latch $12345678 shifted left 4: $6780 $2345; rotated left 4: $7802 $3456), 11 to 13 = ports 1, 2, 3 each read back 16 bytes written through port 0: $10.
--noac: the same program, for a run in which the MCU does not switch the card on (the card must then be absent: id byte $FF, matches 0 for the card regions)."""
import sys, struct
BASE = 0xE000
rom = bytearray([0xFF] * 0x2000)
c = bytearray(); labels = {}; fix = []
def op(*b): c.extend(b)
def label(n): labels[n] = len(c)
def br(opc, n): op(opc, 0); fix.append((len(c) - 1, n))
def lda_i(v): op(0xA9, v)
def sta(a): op(0x8D, a & 255, a >> 8)
def lda(a): op(0xAD, a & 255, a >> 8)
def stz(a): op(0x9C, a & 255, a >> 8)
n = [0]
def uid(): n[0] += 1; return "L%d" % n[0]
def setbase(base, off=0):
    for i, r in enumerate((0x1A02, 0x1A03, 0x1A04)): lda_i((base >> (8 * i)) & 255); sta(r)
    lda_i(off & 255); sta(0x1A05); lda_i(off >> 8); sta(0x1A06)
def fill(count_regs, xor):                                      # X = 0..count-1: STA data port; (value X xor xorv)
    l = uid(); op(0xA2, 0x00); label(l); op(0x8A, 0x49, xor); sta(0x1A00); op(0xE8, 0xE0, count_regs); br(0xD0, l)
def check(res, count, xor, port=0x1A00, hi=0):                  # matches of (read xor expect) over `count` bytes into RAM $2010+res
    l = uid(); k = uid(); stz(0x2010 + res); op(0xA2, 0x00)
    label(l); lda(port); sta(0x2030); op(0x8A, 0x49, xor); op(0xCD, 0x30, 0x20); br(0xD0, k); op(0xEE, 0x10 + res, 0x20); label(k); op(0xE8, 0xE0, count); br(0xD0, l)
def cdfill(xor):
    l = uid(); op(0xA2, 0x00); label(l); op(0x8A, 0x49, xor, 0x9D, 0x00, 0x40, 0xE8, 0xE0, 0xFF); br(0xD0, l)
def cdcheck(res, xor):
    l = uid(); k = uid(); stz(0x2010 + res); op(0xA2, 0x00)
    label(l); op(0xBD, 0x00, 0x40); sta(0x2030); op(0x8A, 0x49, xor); op(0xCD, 0x30, 0x20); br(0xD0, k); op(0xEE, 0x10 + res, 0x20); label(k); op(0xE8, 0xE0, 0xFF); br(0xD0, l)

TII = "--tii" in sys.argv                                        # block-copy test: TII from ROM into CD RAM (cold, then over cached data), CD RAM to CD RAM, each read back and compared against the ROM with (zp),Y reads
if TII:
    import random
    rnd = random.Random(12345)
    A = bytes(rnd.randrange(256) for _ in range(0x800)); B = bytes(rnd.randrange(256) for _ in range(0x800))
    OFA, OFB = 0x400, 0xC00
    absfix = []
    def jmp(nm): op(0x4C, 0, 0); absfix.append((len(c) - 2, nm))
    def tii(src, dst, ln): op(0x73, src & 255, src >> 8, dst & 255, dst >> 8, ln & 255, ln >> 8)
    def verify(code, cd, rom, pages):                           # compare CD RAM [cd..] with ROM [rom..]: ($20) = cd, ($22) = rom
        k = uid(); f = uid(); ok = uid()
        lda_i(cd & 255); op(0x85, 0x20); lda_i(cd >> 8); op(0x85, 0x21); lda_i(rom & 255); op(0x85, 0x22); lda_i(rom >> 8); op(0x85, 0x23)
        op(0xA2, pages); label(k + "o"); op(0xA0, 0x00); label(k)
        op(0xB1, 0x20, 0xD1, 0x22); br(0xD0, f); op(0xC8); br(0xD0, k); op(0xE6, 0x21, 0xE6, 0x23, 0xCA); br(0xD0, k + "o"); br(0x80, ok)
        label(f); lda_i(code); sta(0x2011); jmp("res"); label(ok)
    op(0x78, 0xD4, 0xD8, 0xA9, 0xFF, 0x53, 0x01, 0xA9, 0xF8, 0x53, 0x02, 0xA2, 0xFF, 0x9A)
    op(0x03, 0x05, 0x13, 0x00, 0x23, 0x00); op(0x03, 0x00, 0x13, 0x00, 0x23, 0x00); op(0x03, 0x02)
    stz(0x2010); stz(0x2011)
    op(0xA9, 0x80, 0x53, 0x04)                                  # MPR2 = CD RAM page at $4000
    tii(BASE + OFA, 0x4000, 0x800); verify(1, 0x4000, BASE + OFA, 8)       # 1. cold copy, read back
    tii(BASE + OFB, 0x4000, 0x800); verify(2, 0x4000, BASE + OFB, 8)       # 2. copy over data that is cached now, read back
    tii(0x4000, 0x4800, 0x800); verify(3, 0x4800, BASE + OFB, 8)           # 3. CD RAM to CD RAM, read back
    verify(4, 0x4000, BASE + OFB, 8)                                       # 4. the source again (after the copy's reads)
    tii(BASE + OFA, 0x4400, 0x100); verify(5, 0x4400, BASE + OFA, 1); verify(6, 0x4500, BASE + OFB + 0x500, 3)   # 5. a short copy into the middle, the rest untouched
    lda_i(0xAA); sta(0x2010)
    label("res")
    for src in [0x2010] + [0x2011] * 31:
        lda(src); sta(0x0002); stz(0x0003)
    label("end"); br(0x80, "end")
    for pos, nm in fix:
        c[pos] = (labels[nm] - (pos + 1)) & 255
    for pos, nm in absfix:
        c[pos:pos + 2] = struct.pack("<H", BASE + labels[nm])
    assert len(c) < OFA, "program overlaps the data"
    rom[0:len(c)] = bytes(c); rom[OFA:OFA + 0x800] = A; rom[OFB:OFB + 0x800] = B
    rom[0x1FE0:0x1FE1] = bytes([0x40]); rom[0x1FF6:0x2000] = struct.pack("<HHHHH", 0xFFE0, 0xFFE0, 0xFFE0, 0xFFE0, 0xE000)
    out = [a for a in sys.argv[1:] if not a.startswith("--")]
    open(out[0] if out else "pcehero-actii.pce", "wb").write(rom); print("tii rom", len(c), "bytes"); sys.exit(0)

EXEC2 = "--exec2" in sys.argv                                    # speed test 2: a 1.2 KB code body (more than the old 128-byte cache holds) is copied into CD RAM and run 16 times from there
if EXEC2:
    body = 1200
    code = bytes([0xA0, 0x10, 0x20, 0x10, 0x40, 0x88, 0xD0, 0xFA, 0x60] + [0xEA] * 7 + [0xEA] * body + [0x60])      # LDY #16; JSR $4010; DEY; BNE; RTS ... $4010: NOP x1200; RTS
    op(0x78, 0xD4, 0xD8, 0xA9, 0xFF, 0x53, 0x01, 0xA9, 0xF8, 0x53, 0x02, 0xA2, 0xFF, 0x9A)
    op(0x03, 0x05, 0x13, 0x00, 0x23, 0x00); op(0x03, 0x00, 0x13, 0x00, 0x23, 0x00); op(0x03, 0x02)
    stz(0x2011)
    op(0xA9, 0x80, 0x53, 0x04)                                  # MPR2 = CD RAM page at $4000
    TBL = 0x1800
    pages = (len(code) + 255) // 256
    for k in range(pages):                                      # copy page k: LDX #0; l: LDA tbl+256k,X; STA $4000+256k,X; INX; BNE l
        op(0xA2, 0x00); label("cp%d" % k)
        op(0xBD, (BASE + TBL + 256 * k) & 255, ((BASE + TBL + 256 * k) >> 8) & 255)
        op(0x9D, 0x00, 0x40 + k, 0xE8); br(0xD0, "cp%d" % k)
    op(0x20, 0x00, 0x40)                                        # JSR $4000
    lda_i(0xAA); sta(0x2010)
    label("res")
    for src in [0x2010] + [0x2011] * 31:
        lda(src); sta(0x0002); stz(0x0003)
    label("end"); br(0x80, "end")
    for pos, nm in fix:
        c[pos] = (labels[nm] - (pos + 1)) & 255
    assert len(c) < TBL, "program overlaps the code table"
    rom[0:len(c)] = bytes(c); rom[TBL:TBL + len(code)] = code
    rom[0x1FE0:0x1FE1] = bytes([0x40]); rom[0x1FF6:0x2000] = struct.pack("<HHHHH", 0xFFE0, 0xFFE0, 0xFFE0, 0xFFE0, 0xE000)
    out = [a for a in sys.argv[1:] if not a.startswith("--")]
    open(out[0] if out else "pcehero-acexec2.pce", "wb").write(rom); print("exec2 rom", len(c), "bytes"); sys.exit(0)

BRM = "--brm" in sys.argv                                       # backup memory test (CD unit's 2 KB at page $F7): unlock it, write two 255-byte regions, read them back through the core
if BRM:
    def fillabs(addr, xor):
        l = uid(); op(0xA2, 0x00); label(l); op(0x8A, 0x49, xor, 0x9D, addr & 255, addr >> 8, 0xE8, 0xE0, 0xFF); br(0xD0, l)
    def checkabs(res, addr, xor):
        l = uid(); k = uid(); stz(0x2010 + res); op(0xA2, 0x00)
        label(l); op(0xBD, addr & 255, addr >> 8); sta(0x2030); op(0x8A, 0x49, xor); op(0xCD, 0x30, 0x20); br(0xD0, k); op(0xEE, 0x10 + res, 0x20); label(k); op(0xE8, 0xE0, 0xFF); br(0xD0, l)
    op(0x78, 0xD4, 0xD8, 0xA9, 0xFF, 0x53, 0x01, 0xA9, 0xF8, 0x53, 0x02, 0xA2, 0xFF, 0x9A)
    op(0x03, 0x05, 0x13, 0x00, 0x23, 0x00); op(0x03, 0x00, 0x13, 0x00, 0x23, 0x00); op(0x03, 0x02)
    for a in range(0x2010, 0x2020): stz(a)
    lda_i(0x80); sta(0x1807)                                    # bit 7 = 1: unlock the backup memory (cd.vhd: BRAM_LOCK)
    op(0xA9, 0xF7, 0x53, 0x04)                                  # MPR2 = page $F7 at $4000: the backup memory is its first 2 KB ($4000-$47FF)
    fillabs(0x4000, 0x5C)                                       # region A: $4000..$40FE
    fillabs(0x4700, 0xA3)                                       # region B: $4700..$47FE (top of the 2 KB)
    checkabs(0, 0x4000, 0x5C)                                   # word 0 = matches in A
    checkabs(1, 0x4700, 0xA3)                                   # word 1 = matches in B (a copy of A's address bits would show here)
    checkabs(2, 0x4000, 0x5C)                                   # word 2 = A again after B was written (no aliasing)
    label("res")
    for src in (0x2010, 0x2011, 0x2012):
        lda(src); sta(0x0002); stz(0x0003)
    op(0xA2, 29)
    label("pad"); lda_i(0xEF); sta(0x0002); lda_i(0xBE); sta(0x0003); op(0xCA); br(0xD0, "pad")
    label("end"); br(0x80, "end")
    for pos, nm in fix:
        d = labels[nm] - (pos + 1)
        assert -128 <= d <= 127, (nm, d)
        c[pos] = d & 255
    rom[0:len(c)] = bytes(c)
    rom[0x1FE0:0x1FE1] = bytes([0x40]); rom[0x1FF6:0x2000] = struct.pack("<HHHHH", 0xFFE0, 0xFFE0, 0xFFE0, 0xFFE0, 0xE000)
    out = [a for a in sys.argv[1:] if not a.startswith("--")]
    open(out[0] if out else "pcehero-brm.pce", "wb").write(rom); print("brm rom", len(c), "bytes"); sys.exit(0)
EXEC = "--exec" in sys.argv                                     # speed test: copy a 14-byte loop into CD RAM, run it from there (8 x 256 iterations), report $AA in word 0
if EXEC:
    code = bytes([0xA0, 0x08, 0xA2, 0x00, 0xE8, 0xEA, 0xEA, 0xEA, 0xD0, 0xFA, 0x88, 0xD0, 0xF5, 0x60])   # LDY #8; outer: LDX #0; inner: INX NOP NOP NOP BNE inner; DEY; BNE outer; RTS
    op(0x78, 0xD4, 0xD8, 0xA9, 0xFF, 0x53, 0x01, 0xA9, 0xF8, 0x53, 0x02, 0xA2, 0xFF, 0x9A)
    op(0x03, 0x05, 0x13, 0x00, 0x23, 0x00); op(0x03, 0x00, 0x13, 0x00, 0x23, 0x00); op(0x03, 0x02)
    stz(0x2011)
    op(0xA9, 0x80, 0x53, 0x04)                                  # MPR2 = CD RAM page at $4000
    op(0xA2, 0x00)
    label("cp"); op(0xBD, 0x00, 0xFF - 0x00)                    # LDA table,X (the table is at $FF00 + X... placed below)
    fix_tbl = len(c) - 2
    op(0x9D, 0x00, 0x40, 0xE8, 0xE0, len(code)); br(0xD0, "cp")
    op(0x20, 0x00, 0x40)                                        # JSR $4000
    lda_i(0xAA); sta(0x2010)
    label("res")
    for src in [0x2010] + [0x2011] * 31:
        lda(src); sta(0x0002); stz(0x0003)
    label("end"); br(0x80, "end")
    TBL = 0x1F00
    c[fix_tbl:fix_tbl + 2] = struct.pack("<H", BASE + TBL)
    for pos, nm in fix:
        c[pos] = (labels[nm] - (pos + 1)) & 255
    rom[0:len(c)] = bytes(c); rom[TBL:TBL + len(code)] = code
    rom[0x1FE0:0x1FE1] = bytes([0x40]); rom[0x1FF6:0x2000] = struct.pack("<HHHHH", 0xFFE0, 0xFFE0, 0xFFE0, 0xFFE0, 0xE000)
    out = [a for a in sys.argv[1:] if not a.startswith("--")]
    open(out[0] if out else "pcehero-acexec.pce", "wb").write(rom); print("exec rom", len(c), "bytes"); sys.exit(0)
op(0x78, 0xD4, 0xD8)                                            # SEI, CSH, CLD
op(0xA9, 0xFF, 0x53, 0x01)                                      # MPR0 = I/O page at $0000
op(0xA9, 0xF8, 0x53, 0x02)                                      # MPR1 = RAM at $2000
op(0xA2, 0xFF, 0x9A)                                            # LDX #$FF, TXS
op(0x03, 0x05, 0x13, 0x00, 0x23, 0x00); op(0x03, 0x00, 0x13, 0x00, 0x23, 0x00); op(0x03, 0x02)   # VDC: CR = 0, MAWR = 0, VWR selected
for a in range(0x2010, 0x2020): stz(a)
op(0xA9, 0x80, 0x53, 0x04)                                      # MPR2 = page $80 (CD RAM) at $4000
cdfill(0x5A)                                                    # 1. CD RAM
lda_i(1); sta(0x1A07); stz(0x1A08); lda_i(0x03); sta(0x1A09)     # port 0: increment 1, control: increment the offset after each access, address = base + offset
setbase(0x000000); fill(0xFF, 0x00)                             # 2. card RAM: 255 bytes at 0 (value X)
setbase(0x1FFF00); fill(0xFF, 0xA5)                             #    255 bytes at $1FFF00
setbase(0x100000); fill(0x10, 0x3C)                             #    16 bytes at $100000
setbase(0x1FFF00); check(1, 0xFF, 0xA5)                         # 3. read back: high region (word 1)
setbase(0x100000); check(2, 0x10, 0x3C)                         #    1 MB region (word 2)
setbase(0x000000); check(6, 0xFF, 0x00)                         #    low region after the rest was written (word 6, goes to word 0 as well)
lda(0x2016); sta(0x2010)
lda(0x1AFF); sta(0x2014)                                        #    the card's id byte (word 4)
setbase(0x000000, 5); op(0xA9, 0x40, 0x53, 0x08)                #    window: MPR3 ($6000) = page $40 = port 0; its address is base + offset = 5
lda(0x6000); sta(0x2015)                                        #    (word 5)
cdcheck(3, 0x5A)                                                # 4. CD RAM again (word 3)
def setport(p, base, off, inc, ctl):                            # registers of port p at $1A02+16p ..: base (3), offset (2), increment (2), control
    r = 0x1A00 + 16 * p
    for i in range(3): lda_i((base >> (8 * i)) & 255); sta(r + 2 + i)
    lda_i(off & 255); sta(r + 5); lda_i(off >> 8); sta(r + 6)
    lda_i(inc & 255); sta(r + 7); lda_i(inc >> 8); sta(r + 8); lda_i(ctl); sta(r + 9)
setport(1, 0x40, 0, 1, 0x03); check(11, 0x10, 0x40, 0x1A10)    # 5. the other ports read the bytes port 0 wrote (value = address, X < $40): ports 1, 2, 3 (words 11, 12, 13)
setport(2, 0x20, 0, 1, 0x03); check(12, 0x10, 0x20, 0x1A20)
setport(3, 0x80, 0, 1, 0x11); check(13, 0x10, 0x80, 0x1A30)     #    port 3: control $11 = the increment goes to the base, the address is the base alone
for i, v in enumerate((0x78, 0x56, 0x34, 0x12)): lda_i(v); sta(0x1AE0 + i)   # 6. shift unit: latch = $12345678, shift left 4 ($1AE4 = 4), read the latch (words 7, 8), rotate left 4 ($1AE5 = 4), read (words 9, 10)
lda_i(4); sta(0x1AE4)
for i in range(4): lda(0x1AE0 + i); sta(0x2021 + i)
lda_i(4); sta(0x1AE5)
for i in range(4): lda(0x1AE0 + i); sta(0x2025 + i)
label("res")
for src in (0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2015, 0x2016):
    lda(src); sta(0x0002); stz(0x0003)
for lo in (0x2021, 0x2023, 0x2025, 0x2027):                     # words 7 to 10: shift and rotate results (two bytes each, low byte first)
    lda(lo); sta(0x0002); lda(lo + 1); sta(0x0003)
for src in (0x201B, 0x201C, 0x201D):                            # words 11 to 13: ports 1, 2, 3
    lda(src); sta(0x0002); stz(0x0003)
op(0xA2, 32 - 14)
label("pad"); lda_i(0xEF); sta(0x0002); lda_i(0xBE); sta(0x0003); op(0xCA); br(0xD0, "pad")
label("end"); br(0x80, "end")
for pos, nm in fix:
    d = labels[nm] - (pos + 1)
    assert -128 <= d <= 127, (nm, d)
    c[pos] = d & 255
assert len(c) < 0x1FE0, len(c)
rom[0:len(c)] = bytes(c)
rom[0x1FE0:0x1FE1] = bytes([0x40])                              # RTI at $FFE0, the interrupt vectors point to it
rom[0x1FF6:0x2000] = struct.pack("<HHHHH", 0xFFE0, 0xFFE0, 0xFFE0, 0xFFE0, 0xE000)
out = [a for a in sys.argv[1:] if not a.startswith("--")]
out = out[0] if out else "pcehero-actest.pce"
open(out, "wb").write(rom)
print(out, len(rom), "bytes, code", len(c), "bytes")
