#!/usr/bin/env python3
"""frames2png.py DIR OUT_PREFIX: turn sim/frames/frame_N.txt (3 chars per pixel, R G B 0..7)
into PNGs (3 bits -> 8 bits by x*255//7, 2x wide scaled to 4:3-ish isn't done: raw pixels)
and print one SHA-256 per frame (of the raw text file) plus a combined hash."""
import sys, os, re, hashlib
from PIL import Image
d, prefix = sys.argv[1], sys.argv[2]
files = sorted((f for f in os.listdir(d) if re.fullmatch(r"frame_\d+\.txt", f)), key=lambda f: int(re.findall(r"\d+", f)[0]))
comb = hashlib.sha256()
for f in files:
    raw = open(os.path.join(d, f), "rb").read()
    h = hashlib.sha256(raw).hexdigest()
    comb.update(h.encode())
    rows = [r for r in raw.decode().split("\n") if r]
    if not rows:
        print(f, "empty"); continue
    w = max(len(r) for r in rows) // 3
    img = Image.new("RGB", (w, len(rows)))
    px = img.load()
    for y, r in enumerate(rows):
        for x in range(len(r) // 3):
            R, G, B = (int(c) * 255 // 7 for c in r[3*x:3*x+3])
            px[x, y] = (R, G, B)
    if prefix != "-":
        img.save(f"{prefix}{f[:-4]}.png")
    print(f, f"{w}x{len(rows)}", h[:16])
print("ALL", comb.hexdigest())
