# AI disclosure

This page says how PCEHero is made.

## These are ports

I did not invent any of this. PCEHero takes work that other people made and brings it to one more platform, the Icepi Zero 45F:

- the PC Engine core is Gregory Estrade's (Torlus) FPGAPCE, with the CPU, sound chip, CD-ROM2 unit and Arcade Card of the MiSTer TurboGrafx16 core (Sorgelig, srg320, greyrogue, Kitrinx, dshadoff) and the video chips of the MiST TurboGrafx16 core
- the SDRAM controller comes from nand2mario and m1nl (MiSTle-Dev's snescore), which grew out of the controller of Till Harbaum and Mateusz Nalewajski; Alastair M. Robinson's PC Engine work and write-ups showed how to feed the PC Engine from SDRAM
- the framework, the menu, the SD card and USB link and the RP2350 firmware come from Till Harbaum and the MiSTle-Dev family (FPGA-Companion); the CD drive code comes from the MiSTer main program
- the SD card reader is WangXuan95's (with writing added by lfantoniosi) and the HDMI video and sound is Sameer Puri's
- the PC Engine and its games belong to NEC, Hudson Soft and the game makers

I stand on the shoulders of giants, and all the credit goes to them. The full list is in [CREDITS.md](CREDITS.md). If I have forgotten someone, tell me and I will add them.

## I use Claude

I use Claude (Anthropic's AI, through Claude Code) wherever I can, because it lets me bring more cores to this platform than I could on my own. Claude wrote most of the code, the tests and these pages. By my estimate that is roughly 80% of the work. What I do:

- decide what to build, and in what order
- run the builds on real hardware (the Icepi Zero 45F)
- test everything I am able to test, and say what I could not
- correct what is wrong and make the small changes myself

## How well it is tested

I only say that something works when I have seen it work on my board. The Status section of the [README](README.md) lists what I have seen and what I have not, and many checks in `sim/` are simulations only. A simulation that passes is not proof that it works on the board. AI-written code can contain mistakes that I did not notice. If you find one, please open an issue.

## The commits are the record

Before the clean-up for publication this repository had 171 commits. 167 of them carry a `Co-Authored-By: Claude` line; the other four only changed notes in `docs/`. So the history shows which changes Claude worked on, and the four that it did not are small. I would rather you can check it than take my word for it. `git log --format=%B | grep -c '^Co-Authored-By: Claude'` counts them.

## If you do not want AI-assisted work

That is fair. You do not have to use it. The licences are in [NOTICE](NOTICE) and the `licenses` folder, so you can read exactly what it is. The documents in `docs/dev/` were written with Claude as well. Earlier working notes were taken out of the current tree, but they are still in the history of this repository.
