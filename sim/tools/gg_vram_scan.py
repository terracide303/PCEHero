#!/usr/bin/env python3
"""gg_vram_scan.py ROM SIM_VRAM_TXT [MAXFRAMES]: step Geargrafx one frame at a time; after each frame
read the console VRAM and count how many 16-bit words differ from the simulation's VRAM dump
(sim/vram_golden.txt format: '$AAAA: VVVV' for non-zero words). Prints the best frames."""
import sys, json
sys.path.insert(0, "/Volumes/External II/agent-workshop-demo/PCEStudio/tools")
from ggmcp import GG
rom, simf = sys.argv[1], sys.argv[2]
maxf = int(sys.argv[3]) if len(sys.argv) > 3 else 120
sim = [0] * 32768
for ln in open(simf):
    a, v = ln.strip().split(": ")
    sim[int(a[1:], 16)] = int(v, 16)
g = GG(rom)
areas = {a["name"]: a for a in json.loads(g.tool("list_memory_areas"))["areas"]}
va = areas["VRAM"]
def vram():
    out = b""
    while len(out) < 65536:
        n = min(4096, 65536 - len(out))
        t = json.loads(g.tool("read_memory", {"area": va["id"], "offset": "%04X" % (len(out) // va["unit_size"]), "size": n}))
        out += bytes.fromhex(t["data"].replace(" ", ""))
    return [out[i] | (out[i+1] << 8) for i in range(0, 65536, 2)]
res = []
for f in range(1, maxf + 1):
    g.tool("debug_step_frame", {"frames": 1, "mode": "sync"})
    w = vram()
    diff = sum(1 for a, b in zip(w, sim) if a != b)
    nz = sum(1 for x in w if x)
    res.append((diff, f, nz))
    print(f, "diff", diff, "nonzero", nz, flush=True)
g.close()
print("BEST", sorted(res)[:5])
