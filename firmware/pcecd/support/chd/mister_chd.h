// PCEHero shim: CHD images are not supported on the MCU. Loading one fails; reading never happens because toc.chd_f stays null.
#ifndef MISTER_CHD_H
#define MISTER_CHD_H
#include <stdint.h>
#include "../../cd.h"
static inline int mister_load_chd(const char*, toc_t*) { return -1; }
static inline int mister_chd_read_sector(chd_file*, int, int, int, int, uint8_t*, uint8_t*, int*) { return 0; }
static inline void chd_close(chd_file*) {}
#endif
