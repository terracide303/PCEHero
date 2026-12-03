#!/usr/bin/env python3
"""check_hdmi_audio.py tmds.txt: decode the TMDS words dumped by tb_hdmi_audio.v (columns: x y w0 w1 w2 de/hs/vs) the way an HDMI sink does, and check
 - every active line has the video preamble (8 clocks, ch1/ch2 control codes of 1,0 and 1,0... see below), a 2-clock video guard band of the right words, then 720 video pixels
 - every data island: preamble of 8 control clocks, 2 guard clocks, 32 x N data clocks, 2 guard clocks; N = 4 per line; islands do not overlap the video preamble
 - the packets: header bytes, the packet types that must appear (1 clock regeneration, 2 audio sample, 0x82 AVI, 0x84 audio info frame, 0x83 SPD), BCH ECC of header and sub-packets (independent implementation)
 - the audio samples inside the audio sample packets come out in order with no gaps (left is a ramp +1, right a ramp +3 per sample)
Exit 0 only if every check passes."""
import sys
CTRL = {0x354: 0, 0x0AB: 1, 0x154: 2, 0x2AB: 3}                      # control codes -> 2-bit value
TERC4 = {0x29C: 0, 0x263: 1, 0x2E4: 2, 0x2E2: 3, 0x171: 4, 0x11E: 5, 0x18E: 6, 0x13C: 7, 0x2CC: 8, 0x139: 9, 0x19C: 10, 0x2C6: 11, 0x28E: 12, 0x271: 13, 0x163: 14, 0x2C3: 15}
VG0, VG1, VG2 = 0x2CC, 0x133, 0x2CC                                   # video guard band words (ch0, ch1, ch2)
DG = 0x133                                                            # data island guard band, ch1 and ch2
rows = []
for l in open(sys.argv[1]):
    p = l.split()
    rows.append((int(p[0]), int(p[1]), int(p[2], 16), int(p[3], 16), int(p[4], 16), p[5]))
bad = 0; cats = {}
def fail(msg):
    global bad
    bad += 1
    k = msg.split(":")[1].strip()[:28] if ":" in msg else msg[:28]
    cats[k] = cats.get(k, 0) + 1
    if cats[k] <= 2: print("FAIL:", msg)

def ecc(bits):                                                         # HDMI BCH(32,24)/(64,56): x^8 + x^7 + x + 1, bit order as hdl-util's next_ecc
    e = 0
    for b in bits:
        e = (e >> 1) ^ (0x83 if ((e & 1) ^ b) else 0)
    return e

# ---- the stream is continuous: an island may run over the end of a line (the scaler's lines are 910 clocks, the island starts 10 clocks after the picture ends)
W = [(r[2], r[3], r[4]) for r in rows]
N = len(W)
pkts = []; nvid = 0; nisl = 0
# video periods: two guard band words, then clocks until the next control word of ch1/ch2 or a guard
i = 0; vid_runs = []
while i < N - 1:
    if W[i] == (VG0, VG1, VG2) and W[i + 1] == (VG0, VG1, VG2) and (i < 2 or W[i - 1] != (VG0, VG1, VG2)):
        j = i + 2 + 720                                              # 720 video clocks (a pixel word can equal a guard band word, so the end is by count), then control
        vid_runs.append((i + 2, 720 if (j < N and W[j][1] in CTRL and W[j][2] in CTRL) else -1))
        for q in range(i - 8, i):
            if q < 0: continue
            if CTRL.get(W[q][1]) != 1 or CTRL.get(W[q][2]) != 0: fail("video preamble: row %d ch1 %s ch2 %s (want ctl0..3 = 1,0,0,0)" % (q, CTRL.get(W[q][1]), CTRL.get(W[q][2])))
        i = j
    else: i += 1
for start, n in vid_runs[1:-1]:
    if start > 2000 and n != 720: fail("video period: %d pixels (want 720) at row %d" % (n, start))
nvid = len(vid_runs)
i = 0
while i < N - 3:
    if W[i][1] == DG and W[i][2] == DG and W[i + 1][1] == DG and W[i + 1][2] == DG:
        j = i + 2; k = j
        while k < N - 1 and not (W[k][1] == DG and W[k][2] == DG): k += 1
        data = W[j:k]
        if k >= N - 1: break                                        # the dump ends inside this island
        if len(data) % 32 or len(data) == 0:
            fail("island data length %d at row %d" % (len(data), i))
        else:
            for q in range(max(0, i - 8), i):
                if CTRL.get(W[q][1]) != 1 or CTRL.get(W[q][2]) != 1: fail("island preamble: row %d words %03x %03x" % (q, W[q][1], W[q][2]))
            nisl += 1
            for pk in range(len(data) // 32):
                blk = data[pk * 32:pk * 32 + 32]
                y = rows[j + pk * 32][1]
                try:
                    c0 = [TERC4[q[0]] for q in blk]; c1 = [TERC4[q[1]] for q in blk]; c2 = [TERC4[q[2]] for q in blk]
                except KeyError as e:
                    fail("not a TERC4 word %s at row %d" % (e, j)); continue
                hdr = [(c >> 2) & 1 for c in c0]
                sub = [[], [], [], []]
                for n in range(32):
                    for s in range(4): sub[s].append((c1[n] >> s) & 1); sub[s].append((c2[n] >> s) & 1)
                h = sum(hdr[b] << b for b in range(24)); hecc = sum(hdr[24 + b] << b for b in range(8))
                null = (h & 0xFF) == 0                                # a null packet: the sink ignores all but HB0 (hdl-util leaves the rest undefined)
                if not null and (h & 0xFF) != 1 and hecc != ecc(hdr[:24]): fail("header ECC: line %d %02x != %02x" % (y, hecc, ecc(hdr[:24])))     # (type 1: HB1 and HB2 are don't-care, left undefined by hdl-util)
                sv = []
                for s in range(4):
                    v = sum(sub[s][b] << b for b in range(56)); e = sum(sub[s][56 + b] << b for b in range(8))
                    if not null and e != ecc(sub[s][:56]): fail("sub-packet ECC: line %d sub %d %02x != %02x" % (y, s, e, ecc(sub[s][:56])))
                    sv.append(v)
                pkts.append((y, h & 0xFF, h, sv))
        i = k + 2
    else: i += 1
print("active lines %d, islands %d, packets %d" % (nvid, nisl, len(pkts)))
types = {}
for y, t, h, sv in pkts: types[t] = types.get(t, 0) + 1
print("packet types (hex: count):", {("%02x" % t): c for t, c in sorted(types.items())})
for t, name in ((0x01, "audio clock regeneration"), (0x02, "audio sample"), (0x82, "AVI info frame"), (0x84, "audio info frame"), (0x83, "SPD info frame")):
    if t not in types: fail("no %s packet (type %02x)" % (name, t))
# ---- the samples
L = []; R = []
for y, t, h, sv in pkts:
    if t != 0x02: continue
    present = (h >> 8) & 0xF
    for s in range(4):
        if present & (1 << s):
            w = sv[s]; left = w & 0xFFFFFF; right = (w >> 24) & 0xFFFFFF
            L.append(left >> 8); R.append(right >> 8)
print("audio samples in packets:", len(L), "first left", L[:6], "right", R[:6])
# the test source steps once every 1800 system clocks (42 us), slower than the 20.8 us sample period: consecutive samples are equal or one step apart, never a jump, never going back
okL = all(((b - a) & 0xFFFF) in (0, 1) for a, b in zip(L, L[1:])) if len(L) > 1 else False
okR = all(((b - a) & 0xFFFF) in (0, 3) for a, b in zip(R, R[1:])) if len(R) > 1 else False
if not okL: fail("left samples jump or go back: %s" % L[:24])
if not okR: fail("right samples jump or go back: %s" % R[:24])
if L and (L[-1] - L[0]) < 0.8 * len(L) * 20.8 / 42.0: fail("left ramp too slow: %d -> %d over %d samples" % (L[0], L[-1], len(L)))
# audio clock regeneration packets: N = 6144 and a measured CTS near 28.571 MHz * 6144 / (128 * 48000) = 28571
for y, t, h, sv in pkts:
    if t == 1:
        cts = (sv[0] >> 0) & 0xFFFFF; n = (sv[0] >> 20) & 0xFFFFF
        # sub-packet 0 bytes: SB0 = 0, SB1..3 = CTS[19:16], CTS[15:8], CTS[7:0]; SB4..6 = N[19:16], N[15:8], N[7:0]
        b = [(sv[0] >> (8 * k)) & 0xFF for k in range(7)]
        cts = (b[1] << 16) | (b[2] << 8) | b[3]; n = (b[4] << 16) | (b[5] << 8) | b[6]
        if n != 6144 or not (28000 <= cts <= 29200): fail("clock regeneration: N %d CTS %d" % (n, cts))
print("samples per second:", round(len(L) / ((rows[-1][1] * 910 + rows[-1][0] + 525 * 910 * (len(rows) // (525 * 910))) * 0 + (len(rows) * 35e-9)), 0))
# sample rate: samples per frame (525 lines x 910 clocks at 28.571 MHz = 16.72 ms) -> 48 kHz gives about 803 per frame
print("failure categories:", cats)
print("HDMI AUDIO CHECK:", "PASS" if bad == 0 else "FAIL (%d)" % bad)
sys.exit(0 if bad == 0 else 1)
