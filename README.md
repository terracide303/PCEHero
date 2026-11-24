# PCEHero

A PC Engine / TurboGrafx-16 core for the **Lattice ECP5**. Private, work in progress, nothing built yet.

It is the ECP5 port of **PCEHeroTN** (the core that runs on the Tang Nano 20K). The naming follows the
other cores: `MSXHeroTN` is the Tang Nano version and `MSXHero` the ECP5 port; here `PCEHeroTN` is the Tang
Nano version and `PCEHero` the ECP5 one.

## Two targets
| | chip | role |
|---|---|---|
| devboard | ECP5-45F (45k LUT), the MiniMistle / Icepi-based board | the core is developed and tested here first |
| `pce-fpga-board` | ECP5-85F, BG381, 32 MB 16-bit SDRAM | the drop-in PC Engine mainboard; **nothing is ordered until the core runs** |

## Where things are
- `docs/PORT_PLAN.md` — what has to change from the Tang Nano version, and the order of work.
- `docs/TODO.md` — the open items, including everything that came from the board project.
- Source core: `terracide303/PCEHeroTN` (private). Hardware: `terracide303/pce-fpga-board` (private). The CD card: `terracide303/pce-cd-expansion`.

## Rules
Add only, never delete. Facts carry where they came from; anything unchecked says so.
