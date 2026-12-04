#!/usr/bin/env python3
"""make_cd_rom.py [OUT.pce]: PCEHero's own CD register test, an 8 KB HuCard-style image (one bank at $E000, no header). Original code, nothing from a commercial program.
It does what the System Card BIOS does at the CD unit's registers ($1800 to $1802), in this order:
  1. select the drive ($81 to $1801, then a write to $1800), send a 6-byte TEST UNIT READY command byte by byte with REQ / ACK, wait for the status phase and read the status byte,
     acknowledge, wait for the message phase and read the message byte, acknowledge, wait for the bus to go free;
  2. map CD RAM (page $80) at $4000, write 255 bytes, read them back and count the matches;
  3. write the results as VRAM words 0 to 5 (the first 32 VRAM writes are what the core's UART logger sends), then pad to 32 writes with $BEEF.
Expected VRAM words: 0 = $1800 in the command phase ($D0), 1 = in the status phase ($D8), 2 = status byte ($00), 3 = in the message phase ($F8), 4 = message byte ($00), 5 = CD RAM matches ($FF)."""
import sys, struct, os
BASE = 0xE000
rom = bytearray([0xFF] * 0x2000)
c = bytearray(); labels = {}; fix = []
def op(*b): c.extend(b)
def label(n): labels[n] = len(c)
def br(opc, n): op(opc, 0); fix.append((len(c) - 1, n))               # relative branch to a label
def st0(reg): op(0x03, reg)
def st(reg, val): op(0x03, reg, 0x13, val & 255, 0x23, val >> 8)
ADPCM = "--adpcm" in sys.argv                                           # ADPCM: load 64 bytes of $77 into the ADPCM RAM through $180A, set the read address, play until the length runs out; no SCSI, no CD RAM part
sys.argv = [a for a in sys.argv if a != "--adpcm"]
PLAY = "--play" in sys.argv                                             # SAPSP (play audio, opcode $D8, 10 command bytes) instead of TEST UNIT READY; no CD RAM part
sys.argv = [a for a in sys.argv if a != "--play"]
READ6 = "--read6" in sys.argv                                           # READ(6) of one sector (LBA 0), the data phase read byte by byte, checksum; no CD RAM part
sys.argv = [a for a in sys.argv if a != "--read6"]
ADMA = "--adpcm-dma" in sys.argv                                        # READ(6) with the CD block's ADPCM DMA on: the sector goes straight into ADPCM RAM, then it is played; the MCU model must send $77 bytes (tb_cd_sdram.v -DADMA)
sys.argv = [a for a in sys.argv if a != "--adpcm-dma"]
RAM_ONLY = "--ram-only" in sys.argv or ADPCM                                     # skip the SCSI part (shorter simulation: used with the real SDRAM client)
sys.argv = [a for a in sys.argv if a != "--ram-only"]
def lda_i(v): op(0xA9, v)
def sta(a): op(0x8D, a & 255, a >> 8)
def lda(a): op(0xAD, a & 255, a >> 8)
def stz(a): op(0x9C, a & 255, a >> 8)
def and_i(v): op(0x29, v)
def cmp_i(v): op(0xC9, v)
def wait_bus(mask, value, n):                                           # loop until ($1800 & mask) == value; the raw value of the last read is left at RAM $2010 + n
    label("w%d" % n); lda(0x1800); sta(0x2010 + n); and_i(mask); cmp_i(value); br(0xD0, "w%d" % n)
def ack():                                                              # ACK on, wait for REQ to drop, ACK off
    lda_i(0x80); sta(0x1802)
    k = len(fix); label("a%d" % k); lda(0x1800); and_i(0x40); br(0xD0, "a%d" % k); stz(0x1802)

op(0x78, 0xD4, 0xD8)                                                    # SEI, CSH, CLD
op(0xA9, 0xFF, 0x53, 0x01)                                              # MPR0 = I/O page at $0000
op(0xA9, 0xF8, 0x53, 0x02)                                              # MPR1 = RAM at $2000
op(0xA2, 0xFF, 0x9A)                                                    # LDX #$FF, TXS
st(5, 0x0000); st(0, 0x0000); st0(0x02)                                 # VDC: no display, MAWR = 0, register VWR selected
PSG = "--psg" in sys.argv                                               # PSG test (no CD): channel 0 plays a square wave at full volume, then the program idles; the testbench (tb_cd_core MODE 4) watches psg_l / psg_r
sys.argv = [a for a in sys.argv if a != "--psg"]
if PSG:
    lda_i(0x00); sta(0x0800)                                            # channel select 0
    lda_i(0xFF); sta(0x0801)                                            # main amplitude: left and right at maximum
    lda_i(0x40); sta(0x0804); lda_i(0x00); sta(0x0804)                  # channel control: DDA on, then off = waveform write index reset (psg.vhd: the reset fires on the falling edge of DDA; writes go to the waveform only while DDA = 0)
    op(0xA2, 16); label("pw1"); lda_i(0x1F); sta(0x0806); op(0xCA); br(0xD0, "pw1")   # 16 samples of $1F ...
    op(0xA2, 16); label("pw2"); lda_i(0x00); sta(0x0806); op(0xCA); br(0xD0, "pw2")   # ... and 16 of 0: a square wave
    lda_i(0x00); sta(0x0802); lda_i(0x01); sta(0x0803)                  # frequency period $100
    lda_i(0xFF); sta(0x0805)                                            # pan: both sides at maximum
    if not os.environ.get("PSG_OFF"): lda_i(0x9F); sta(0x0804)         # channel on (bit 7), volume 31 (PSG_OFF=1 leaves it out: negative control)
    if os.environ.get("PSG_DDA"):                                       # debugging aid: direct-D/A mode, the CPU writes the output sample itself ($1F, $00, ...); no waveform, no frequency
        lda_i(0xDF); sta(0x0804)                                        # channel on, DDA, volume 31
        label("dda"); lda_i(0x1F); sta(0x0806); lda_i(0x00); sta(0x0806); br(0x80, "dda")
    label("psgidle"); br(0x80, "psgidle")                               # BRA *
# 1. the SCSI transaction
if RAM_ONLY:
    for a in (0x2010, 0x2011, 0x2012, 0x2013, 0x2014): stz(a)
STAGE = int(os.environ.get("ADPCM_STAGE", "0"))                          # debugging aid: stop the ADPCM program after stage 1..4 and report $180C in word 0
jabs = []
def stage_end(k):
    if STAGE == k: lda(0x180C); sta(0x2010); lda(0x180D); sta(0x2011); lda(0x1803); sta(0x2012); lda(0x180E); sta(0x2013); lda(0x180C); sta(0x2014); op(0x4C, 0, 0); jabs.append((len(c) - 2, "res"))
if ADPCM:
    stage_end(5)
    lda_i(0x80); sta(0x180D); stz(0x180D)                               # control: reset the ADPCM block, then release it
    stz(0x1808); stz(0x1809)                                            # address offset 0
    lda_i(0x03); sta(0x180D); stz(0x180D)                               # write address := offset (falling edge of bit 0 with bit 1 set)
    stage_end(1)
    op(0xA2, 64)                                                        # LDX #64
    label("awr"); lda_i(int(os.environ.get("ADPCM_BYTE", "0x77"), 0)); sta(0x180A)                              # one data byte = two nibbles of the largest step up
    stage_end(2)
    label("awb"); lda(0x180C); and_i(0x04); br(0xD0, "awb")             # wait while the write is pending
    op(0xCA); br(0xD0, "awr")                                           # DEX, BNE
    stage_end(3)
    lda_i(0x0C); sta(0x180D); stz(0x180D)                               # read address := offset
    lda_i(0x0A); sta(0x180E)                                            # sample rate divisor
    lda_i(0x60); sta(0x180D)                                            # play, stop at the end of the data
    stage_end(4)
    lda(0x180C); and_i(0x0C); sta(0x2010)                               # status: play bit (0x08) set, write pending (0x04) clear
    label("apw"); lda(0x180C); and_i(0x08); br(0xD0, "apw")             # wait until the play bit drops
    lda(0x180C); and_i(0x0D); sta(0x2011)                               # status after the end: end flag (0x01) only
if ADMA:
    for a in (0x2010, 0x2011, 0x2012, 0x2013, 0x2014): stz(a)
    lda_i(0x80); sta(0x180D); stz(0x180D)                               # reset the ADPCM block, then release it
    stz(0x1808); stz(0x1809)                                            # address offset 0
    lda_i(0x03); sta(0x180D); stz(0x180D)                               # write address := offset
    lda_i(0x01); sta(0x180B)                                            # DMA run: data-in bytes of the next sector go into ADPCM RAM (the run bit clears itself after 2048 bytes)
if not RAM_ONLY:
    lda_i(0x81); sta(0x1801); stz(0x1800)                                   # select
    op(0xA2, 0x0A if PLAY else 0x06)                                        # LDX #6 (10 for the play command)
    label("cmd")
    wait_bus(0xD8, 0xD0, 0)                                                 # command phase: BSY, REQ, C/D, not I/O, not MSG
    if READ6 or PLAY or ADMA: op(0xBD, 0xF0, 0xE1); sta(0x1801)                             # command byte from the table at $E1F0 (X = 6 is byte 0): READ(6) = 08 00 00 00 01 00
    else: stz(0x1801)                                                       # command byte 0 (TEST UNIT READY is all zeros)
    ack()
    op(0xCA); br(0xD0, "cmd")                                               # DEX, BNE
    if READ6:
        wait_bus(0xF8, 0xC8, 5)                                             # data-in phase: BSY, REQ, I/O
        for a in (0x2040, 0x2041, 0x2042, 0x2043): stz(a)
        label("dat"); lda(0x1800); and_i(0x40); br(0xF0, "dat")             # wait for REQ
        lda(0x1801); sta(0x2050)                                            # the data byte (the last one stays in $2050)
        op(0x18, 0x6D, 0x40, 0x20); sta(0x2040)                             # CLC, ADC $2040, STA $2040
        lda(0x2041); op(0x69, 0x00); sta(0x2041)                            # 16-bit sum
        ack()
        op(0xEE, 0x42, 0x20); br(0xD0, "nc"); op(0xEE, 0x43, 0x20)          # INC $2042 (carry into $2043)
        label("nc"); lda(0x2043); cmp_i(0x08); br(0xD0, "dat")              # until 2048 bytes
    if ADMA:
        label("dmw"); lda(0x180B); and_i(0x01); br(0xD0, "dmw")             # wait until the DMA run bit clears (2048 bytes done)
    wait_bus(0xF8, 0xD8, 1)                                                 # status phase
    lda(0x1801); sta(0x2012); ack()                                         # status byte
    wait_bus(0xF8, 0xF8, 3)                                                 # message phase
    lda(0x1801); sta(0x2014); ack()                                         # message byte
    label("free"); lda(0x1800); and_i(0x80); br(0xD0, "free")               # bus free
    if ADMA:
        lda(0x2012); sta(0x2010); lda(0x2014); sta(0x2011)                  # words 0, 1 = status byte, message byte (keep them: $2012/$2014 are reused below)
        stz(0x2012); stz(0x2014)
        lda_i(0x0C); sta(0x180D); stz(0x180D)                               # read address := offset 0
        lda_i(0x0A); sta(0x180E)                                            # sample rate divisor
        lda_i(0x20); sta(0x180D)                                            # play (no stop at the end: the program leaves the data by itself)
        op(0xA0, 0x18)                                                      # LDY #24: delay of about 7 ms (24 x 256 loops), the observer in the bench watches the output meanwhile
        label("dl0"); op(0xA2, 0x00)
        label("dl1"); op(0xCA); br(0xD0, "dl1"); op(0x88); br(0xD0, "dl0")
        lda(0x180C); and_i(0x08); sta(0x2012)                               # word 2: play bit still set (the sector is 4096 samples long)
# 2. CD RAM
if not (READ6 or PLAY or ADPCM or ADMA):
    op(0xA9, 0x80, 0x53, 0x04)                                              # TAM #4: MPR2 = page $80 (CD RAM) at $4000
    op(0xA2, 0x00)
    label("fill"); op(0x8A, 0x9D, 0x00, 0x40, 0xE8, 0xE0, 0xFF); br(0xD0, "fill")      # TXA, STA $4000,X, INX, CPX #$FF, BNE
    stz(0x2020); op(0xA2, 0x00)
    label("chk")
    op(0xBD, 0x00, 0x40, 0x8E, 0x30, 0x20, 0xCD, 0x30, 0x20); br(0xD0, "skip")          # LDA $4000,X, STX $2030, CMP $2030, BNE skip
    op(0xEE, 0x20, 0x20)                                                    # INC $2020
    label("skip"); op(0xE8, 0xE0, 0xFF); br(0xD0, "chk")                    # INX, CPX #$FF, BNE
label("res")
# 3. results as VRAM words
if READ6 and not ADMA:                                                  # words: $1800 in data phase, byte sum, last byte, status, message, byte count
    for lo, hi in ((0x2015, None), (0x2040, 0x2041), (0x2050, None), (0x2012, None), (0x2014, None), (0x2042, 0x2043)):
        lda(lo); sta(0x0002)
        if hi: lda(hi); sta(0x0003)
        else: stz(0x0003)
else:
  if PLAY or ADPCM or ADMA: stz(0x2020)
  for src in (0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2020):
    lda(src); sta(0x0002); stz(0x0003)
op(0xA2, 26)                                                            # 26 more words
label("pad"); lda_i(0xEF); sta(0x0002); lda_i(0xBE); sta(0x0003); op(0xCA); br(0xD0, "pad")
label("end"); br(0x80, "end")                                           # BRA *
for pos, n in jabs:
    c[pos:pos + 2] = struct.pack("<H", BASE + labels[n])
for pos, n in fix:
    d = labels[n] - (pos + 1)
    assert -128 <= d <= 127, (n, d)
    c[pos] = d & 255
rom[0:len(c)] = bytes(c)
if READ6 or ADMA: rom[0x1F0:0x1F7] = bytes([0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x08])   # command table, indexed by X = 6 - byte number, at $E1F0 + X
if PLAY: rom[0x1F0:0x1FB] = bytes(10) + bytes([0xD8])                                                  # command table: byte 0 = $D8 (X = 10), the rest 0
rom[0x200:0x201] = bytes([0x40])                                        # RTI at $E200
rom[0x1FF6:0x2000] = struct.pack("<HHHHH", 0xE200, 0xE200, 0xE200, 0xE200, 0xE000)
out = sys.argv[1] if len(sys.argv) > 1 else "pcehero-cdtest.pce"
assert len(c) < (0x1F0 if (READ6 or PLAY or ADMA) else 0x200), len(c)
open(out, "wb").write(rom)
print(out, len(rom), "bytes, code", len(c), "bytes")
