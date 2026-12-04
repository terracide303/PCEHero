#!/usr/bin/env python3
"""gg_rom_map.py ROM [FRAMES]: run the tagged-bank ROM (testrom/make_rom_map.py) in Geargrafx (headless, via PCEStudio's
tools/ggmcp.py) and print console VRAM words 0..63 as 128 bytes (3rd argument: byte count), the same format as sim/run-rom-map-sim.sh."""
import sys, json
sys.path.insert(0, "/Volumes/External II/agent-workshop-demo/PCEStudio/tools")
from ggmcp import GG
rom = sys.argv[1]; frames = int(sys.argv[2]) if len(sys.argv) > 2 else 5
nbytes = int(sys.argv[3]) if len(sys.argv) > 3 else 128      # 512 for the 2.5 MB ROM
g = GG(rom)
g.tool("debug_step_frame", {"frames": frames, "mode": "sync"})
areas = {a["name"]: a for a in json.loads(g.tool("list_memory_areas"))["areas"]}
va = areas["VRAM"]
t = json.loads(g.tool("read_memory", {"area": va["id"], "offset": "0000", "size": nbytes}))
print(" ".join(str(b) for b in bytes.fromhex(t["data"].replace(" ", ""))))
g.close()
