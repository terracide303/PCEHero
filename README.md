# PCEHero

A PC Engine / TurboGrafx-16 core for the **Lattice ECP5**. Private, work in progress, nothing built yet.

It is the ECP5 port of **PCEHeroTN** (the core that runs on the Tang Nano 20K). The naming follows the
other cores: `MSXHeroTN` is the Tang Nano version and `MSXHero` the ECP5 port; here `PCEHeroTN` is the Tang
Nano version and `PCEHero` the ECP5 one.

## Status (2026-12-03)
The core builds and simulates for the ECP5 in the open flow, with a test picture over HDMI (simulation, place and route); nothing has run on a board yet. See `docs/RESUME_HERE.md`. (The line above, "nothing built yet", is the 2026-11-24 text.)

## Board (confirmed 2026-12-03)
The devboard is the **IcePi Zero 45F**, the board MiSTle-Dev's MiniMig and snescore call `icepi-zero-xl`. Their `icepi-zero-xl` pin files, clocks and top levels are the reference; the "confirm the carrier" note below is settled.

## Two targets
| | chip | role |
|---|---|---|
| devboard | **Icepi Zero 45F** (ECP5-45F, 45k LUT; "IcePi Zero XL" in the MSXHero notes, the XL per MiniMig, *confirm the carrier*), 32 MB 16-bit SDRAM (W9825G6KH), GPDI/HDMI, microSD | the core is developed and tested here first (owner, 2026-11-24) |
| `SeeSix` (**SeeSix+** is the version with extras fitted; GitHub repo renamed from pce-fpga-board on 2026-11-24) | ECP5-85F, BG381, 32 MB 16-bit SDRAM | the drop-in PC Engine mainboard; **not the focus for now**: this port targets the Icepi Zero 45F only. Nothing is ordered until the core runs |

## Workshop project
This repo is run the Workshop way: the board is `docs/PLAN.md`, decisions are in `docs/DECISIONS.md`, and `RESUME_HERE.md` has the line that starts a seat.

## Where things are
- `docs/PLAN.md` — the phased porting plan with an exit check for each phase.
- `docs/PORT_PLAN.md` — what has to change from the Tang Nano version, and the order of work.
- `docs/TODO.md` — the open items, including everything that came from the board project.
- Source core: `terracide303/PCEHeroTN` (private). Hardware: `terracide303/SeeSix` (private). The CD card: `terracide303/pce-cd-expansion`.

## Licence
GPL-3 (`LICENSE`).

## Rules
Add only, never delete. Facts carry where they came from; anything unchecked says so.

## Community and support

- **Discord:** join the PC Engine FPGA community: https://discord.gg/zsYdGqHXS
- **Ko-fi:** this is an open project I build in my spare time. If it helps you, a coffee on [Ko-fi](https://ko-fi.com/terracide) helps me keep going.
