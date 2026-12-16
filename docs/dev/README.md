# Developer documentation

User guides (install, menu, controls, games) are in [PCEHero-Release](https://github.com/terracide303/PCEHero-Release). The project page is the [README](../../README.md).

The files below are working notes written during the project, many of them by Claude in the voice of a session log (see [../../AI-DISCLOSURE.md](../../AI-DISCLOSURE.md)). They were moved here with `git mv` on 2026-12-16 when the repository was prepared for publication. Their text is unchanged except for updated links, so they still say "the owner" for me, and some name local paths of my machine (`/Volumes/External II/...`, `/tmp/...`) and the private repositories the work started from (PCEHeroTN, SeeSix). "Public?" is my recommendation for the day the repository is made public: yes means fine as it is, yes with remarks means fine but see the remark, no means a working note kept for the record that I would rather not have in the public tree. The decision is mine, and it is open.

| File | What | Public? |
|---|---|---|
| [PLAN.md](PLAN.md) | The phased porting plan with an exit check for each phase, in the Workshop card format | yes with remarks (cards name seats and models such as `@design #opus`; mentions private repos) |
| [PORT_PLAN.md](PORT_PLAN.md) | What has to change from the Tang Nano version, and the order of work | yes with remarks (a local path, private repos) |
| [DECISIONS.md](DECISIONS.md) | Dated decisions with reasons (licence, board, toolchain) | yes with remarks ("owner" quotes; the licence entries are open questions, see SOURCES.md) |
| [SOURCES.md](SOURCES.md) | Licences of the code the port starts from, what the file headers say, the GPL-2.0 versus GPL-3 risk | yes with remarks (written 2026-12-02, partly superseded by NOTICE; says "I am not a lawyer") |
| [PHASE0-BASELINE.md](PHASE0-BASELINE.md) | Resource and Fmax numbers read from PCEHeroTN's build reports | yes |
| [PHASE0-TOOLCHAIN-RESULTS.md](PHASE0-TOOLCHAIN-RESULTS.md) | What the open flow (Yosys + GHDL + nextpnr) did with the PC Engine VHDL, step by step, with numbers | yes with remarks (a local toolchain path) |
| [phase0-core-file-list.txt](phase0-core-file-list.txt) | List of the core's source files | yes |
| [CD-DESIGN-NOTES.md](CD-DESIGN-NOTES.md) | How the CD-ROM2 and Arcade Card support works: options A and B, the link, the firmware, the tests | yes with remarks (a local SDK path) |
| [BOARD-DAY.md](BOARD-DAY.md) | Build steps and the log of the first board days (sections 1 to 51) | yes with remarks (local paths, "Owner's token budget" style remarks, bitstream names in /tmp) |
| [TODO.md](TODO.md) | Open and finished items, including ideas from the board project | yes |
| [RESUME_HERE.md](RESUME_HERE.md) | Hand-over notes for the next Claude session, newest block first | no (an internal hand-over; mentions the 68KHero project, memory notes and the Workshop) |
| [RESUME_HERE-start-line.md](RESUME_HERE-start-line.md) | The line that starts a Workshop seat (was `RESUME_HERE.md` in the repository root) | no (Workshop machinery) |
| [OLD-README-private-era.md](OLD-README-private-era.md) | The README of the private period (was `README.md`) | no (superseded by the new README; links to private repositories) |
| [PUBLISH-AUDIT.md](PUBLISH-AUDIT.md) | The audit before making the repository public: findings, checklist, blockers, open questions | no (a checklist for Dennis; it may be removed from the public tree at the moment of publishing, it stays in history) |

Scripts and tests are in `rtl/`, `sim/` and `firmware/`; each has a usage line at the top.
