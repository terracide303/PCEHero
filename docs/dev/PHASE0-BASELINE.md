# Phase 0: baseline numbers from PCEHeroTN's own build reports (card #2)

Source: `PCEHeroTN/docs/BUILD_NOTES.md`, the latest entry **`#256`** (2026-10-09), `build_nano.tcl` at commit `7f00de9` on `dev`, Gowin build for the **Tang Nano 20K (GW2AR-18)**, bitstream `compiled/pcehero_nano_tangnano20k_7f00de9_256_rawdefault_default.fs`, checksum `0xF4E5`, "NOT flashed". Lines 6868-6891 of that file. The numbers are the notes' own, copied here; nothing was rebuilt.

| item | value in `#256` | note |
|---|---|---|
| Logic (Gowin "logic units") | **12,000 (58%)** | of the chip's 20,736. `#252`: 12,029; the older `#240`-era entries had 9-11k |
| LUT4 / ALU split | about 10.5k LUT + 1.5k ALU | from an earlier entry (`#252`-era line 6795: Logic 12,026 = LUT 10,539 + ALU) |
| Registers | **5,687** | |
| CLS (slices) | **7,999 (78%)** | the notes treat CLS under 90% as the limit |
| DSP | 7 | |
| **Block RAM (BSRAM)** | **46 of 46 (all used)** | by kind: SP 36, SDPB 4, SDPX9B 2, DPB 3, DPX9B 1, no pROM. Per module: VRAM 32, WRAM 4, VCE 1, VDC0 2 (+13 SSRAM), SAT 1, sprite buffers 1+1, scandoubler 2, OSD 1, SD buffer 1 |
| `clk_sys` | target 43.2 MHz, **Fmax 53.29 MHz** (+10.1) | |
| `clk_ram` | target 86.4 MHz, **Fmax 165.6 MHz** (+79.2) | |
| `clk_pixel` | target 28.8 MHz, **Fmax 71.8 MHz** (+43.0) | |
| Timing | setup/hold TNS 0 on the functional clocks; 25 DQ I/O setup paths at -2.619 ns (known) | |

## What it means for the ECP5 (a first read, not a result)
- **Logic fits easily:** about 10.5k LUT4 plus carry logic against the ECP5-45F's LUT4 count (MiniMig's own report for the Icepi Zero XL says the 45F has **43,848 LUT4**, and 25F has 24,288: `MiSTle-Dev/MiniMig` `doc/VALIDATION.md`). That is roughly 25-30% of the 45F, before the extras. The 85F is about twice the 45F (from memory, not yet checked).
- **Block RAM is the thing to watch:** the Tang core uses all 46 BSRAM (18 Kb each, about 828 Kb). MiniMig's report says the 45F has **108 EBR** (also 18 Kb), so about 2.3 times as much. VRAM alone is 32 of the 46.
- **Fmax is not comparable:** Gowin and ECP5 numbers differ by tool and device. `clk_sys` is the slowest clock (Fmax 53 against 43.2), the one to expect trouble on.
- **Not yet checked:** the 45F and 85F figures against the Lattice datasheet (card #3 stays open; the 43,848 / 108 figures are second-hand, from MiniMig's report).
