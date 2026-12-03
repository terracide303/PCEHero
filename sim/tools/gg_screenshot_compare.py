#!/usr/bin/env python3
"""gg_screenshot_compare.py ROM SIM_FRAME.txt [GG_FRAMES]: run ROM in Geargrafx (headless, via PCEStudio's tools/ggmcp.py,
folder in env GGMCP_DIR), take its screenshot after GG_FRAMES frames (default 8) and compare it pixel for pixel with one
captured simulation frame (sim/frames/frame_N.txt: 3 chars per pixel, R G B 0..7). The two pictures have different borders, so the
offset is searched first. Prints the offset, the compared area and the number of differing pixels; exit 0 only if there are none."""
import sys, os, json, base64, io
sys.path.insert(0, os.environ.get("GGMCP_DIR", "/Volumes/External II/agent-workshop-demo/PCEStudio/tools"))
from ggmcp import GG
from PIL import Image
rom, simf = sys.argv[1], sys.argv[2]
frames = int(sys.argv[3]) if len(sys.argv) > 3 else 8
g = GG(rom)
g.tool("debug_step_frame", {"frames": frames, "mode": "sync"})
d = g.rpc("tools/call", {"name": "get_screenshot", "arguments": {}})
g.close()
png = next(base64.b64decode(x["data"]) for x in d["result"]["content"] if "data" in x)
G = Image.open(io.BytesIO(png)).convert("RGB")
rows = [r for r in open(simf).read().split("\n") if r]
w = max(len(r) for r in rows) // 3
S = Image.new("RGB", (w, len(rows)))
for y, r in enumerate(rows):
    for x in range(len(r) // 3):
        S.putpixel((x, y), tuple(int(c) * 255 // 7 for c in r[3*x:3*x+3]))
gp, sp = G.load(), S.load()
def cmp(dx, dy, step):
    bad = n = 0
    for y in range(0, G.size[1], step):
        for x in range(0, G.size[0], step):
            sx, sy = x + dx, y + dy
            if 0 <= sx < S.size[0] and 0 <= sy < S.size[1]:
                n += 1; bad += gp[x, y] != sp[sx, sy]
    return bad, n
best = min(((cmp(dx, dy, 4)[0] / max(1, cmp(dx, dy, 4)[1]) if cmp(dx, dy, 4)[1] > 2000 else 9, dx, dy)
            for dy in range(-20, 30) for dx in range(-20, 30)))
_, dx, dy = best
bad, n = cmp(dx, dy, 1)
print("geargrafx %dx%d  simulation %dx%d  offset (%d,%d)  compared %d pixels  differing %d" % (*G.size, *S.size, dx, dy, n, bad))
sys.exit(0 if bad == 0 else 1)
