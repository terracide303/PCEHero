# firmware/pcecd: the CD-ROM² drive for the MCU (option A)

`support/pcecd/pcecdd.cpp`, `pcecd.h` and `seektime.cpp` are copied **unchanged** from MiSTer-devel/Main_MiSTer (GPL-3), `support/pcecd/`, commit
`f47acd3d71d302893d8ad49dde4268223cd4c9f8` (2026-11-16). They are the drive of MiSTer's TurboGrafx-16 CD: nine SCSI commands, the seek-time model, sector and
CD-DA sending, subcode Q. Everything MiSTer-specific they call (files, the SPI to the FPGA, CHD) goes through the small layer in this folder, which is new:

| file | role |
|---|---|
| `cd.h` | MiSTer's `cd.h` without libchdr (the TOC and track structures), track count set by `PCECD_MAX_TRACKS` |
| `file_io.h`, `user_io.h`, `support/chd/mister_chd.h` | the few functions the drive uses: `FileOpen`, `FileLoad`, `FileSeek`, `FileReadAdv`, `FileClose`, `getFullPath`, `spi_uio_cmd_cont`, `spi_w`, `DisableIO`; CHD is switched off |
| `shim_host.cpp` | the layer on a PC (stdio files; the "FPGA" is a recorder that can also play back requests): used by `host/test_pcecd.cpp` |
| `pcecd_link.cpp` (later) | the layer on the RP2350: FatFs for the files, the SPI target 5 for the FPGA |
