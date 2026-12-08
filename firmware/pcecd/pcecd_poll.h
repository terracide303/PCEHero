#ifndef PCECD_POLL_H
#define PCECD_POLL_H
#include <stdint.h>
#include "cd.h"
void pce_cd_reset();
int  pce_cd_mount(const char *cue_path, SendDataFunc send);   // returns 1 if a disc with at least one track is loaded
void pce_cd_poll(uint32_t now_ms);

// ---- backup memory of the CD unit (2 KB in the FPGA, rtl/cd/pce_brm.v; cd_spi commands 5, 6 and STATUS bit 1), kept in a `.sav` file next to the .cue
// The logic lives here so that the PC host test can run it against a model of the FPGA; the SPI bytes and the file access are the caller's (pcecd_link.cpp on the RP2350).
#define PCE_BRM_SIZE 2048
struct PceBrmOps {
	void    (*spi_begin)();
	uint8_t (*spi_tx)(uint8_t);                                    // one byte over SPI target 5's link, returns the byte clocked in
	void    (*spi_end)();
	int     (*file_read)(const char *path, uint8_t *buf, int n);    // bytes read, 0 if the file does not exist
	int     (*file_write)(const char *path, const uint8_t *buf, int n);   // 1 = written
};
void pce_brm_init(const PceBrmOps *ops);
void pce_brm_mount(const char *cue_path);      // a disc was mounted (or "" = ejected): saves the memory of the disc before, loads <cue>.sav (zeros if there is none) into the FPGA
void pce_brm_poll(uint32_t now_ms);            // call often: every 100 ms it asks the FPGA if the game changed the memory; saves it 1 s after the first change
void pce_brm_flush();                          // save now
#endif
