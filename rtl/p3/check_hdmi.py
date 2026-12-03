#!/usr/bin/env python3
"""check_hdmi.py HDMI_FRAME.txt RAW_FRAME.txt: compare one picture from the scaler (out/hdmi_N.txt written by dvi_tx_sim.vhd: one text line
per active output line, 6 hex digits per pixel) with the console's own frame (sim/frames/frame_N.txt: 3 chars per pixel, R G B 0..7).
The scaler shows each source line twice and stretches the dots over 720 pixels (output pixel x shows dot floor(x*N/720), N = 270, 360 or 512);
this checks every output pixel of every other content line against that and counts the pixels that differ. Exit 0 only if none do and the shape is as expected."""
import sys
hd = [l.strip() for l in open(sys.argv[1]) if l.strip()]
raw = [l.rstrip("\n") for l in open(sys.argv[2]) if l.strip()]
W = len(raw[0]) // 3
N = min(W, 512)                            # the scaler buffers 512 dots per line; the last dots of the 10.74 MHz mode (540) are not shown
def px(line, x): return tuple(int(line[6*x + 2*i:6*x + 2*i + 2], 16) >> 5 for i in range(3))
content = [l for l in hd if any(c != "0" for c in l)]
print("output lines %d, content lines %d (expected %d), raw lines %d, raw width %d (compared %d), output width %d" % (len(hd), len(content), 2*len(raw), len(raw), W, N, len(hd[0])//6))
bad = 0; n = 0
rows = content[0::2]                       # one of each pair
if len(content) != 2 * len(raw): bad += 10**6
for y, (hl, rl) in enumerate(zip(rows, raw)):
    for x in range(720):                   # every output pixel x shows source dot floor(x * N / 720), N = dots the scaler stretches
        d = x * N // 720
        n += 1
        if px(hl, x) != tuple(int(c) for c in rl[3*d:3*d+3]): bad += 1
print("compared %d pixels, differing %d" % (n, bad))
# the second line of each pair must equal the first
pair_bad = sum(1 for a, b in zip(content[0::2], content[1::2]) if a != b)
print("line pairs that differ: %d of %d" % (pair_bad, len(content) // 2))
sys.exit(0 if bad == 0 and pair_bad == 0 else 1)
