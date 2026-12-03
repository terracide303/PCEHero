#ifndef PCECD_POLL_H
#define PCECD_POLL_H
#include <stdint.h>
#include "cd.h"
void pce_cd_reset();
int  pce_cd_mount(const char *cue_path, SendDataFunc send);   // returns 1 if a disc with at least one track is loaded
void pce_cd_poll(uint32_t now_ms);
#endif
