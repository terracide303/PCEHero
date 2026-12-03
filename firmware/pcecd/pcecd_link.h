#ifndef PCECD_LINK_H
#define PCECD_LINK_H
#define PCE_CD_DRIVE 7                   // the drive slot of FPGA-Companion's file selector that means "CD-ROM" (menu: <fileselector index="7" ext="cue">)
#ifdef __cplusplus
extern "C" {
#endif
void pcecd_start(void);                  // call once after the SD card is up (main.c)
void pcecd_handle_event(void);           // call for FPGA interrupt bit 4 (sysctrl.c)
int  pcecd_mount(const char *cue_path);  // call when the CD file selector picked a .cue (sdc.c); returns 1 on success, 0 on failure
#ifdef __cplusplus
}
#endif
#endif
