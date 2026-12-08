// pcecd_link.cpp: the layer below MiSTer's CD drive on the RP2350 (FPGA-Companion firmware, FreeRTOS): files through FatFs, the HPS bus to the FPGA through SPI target 5 (rtl/cd/cd_spi.vhd).
// Built into the FPGA-Companion firmware for the RP2350 (PICO2) with Pico SDK 2.2.0 + TinyUSB 0.20.0, 2026-12-03; never run on a board. Written against the FPGA-Companion sources (src/mcu_hw.h, FatFs `ff.h`, FreeRTOS) and
// for syntax where possible. Before it is trusted it needs the board.
//
// SPI messages of target 5 (see rtl/cd/cd_spi.vhd):
//   GET    : 5, 0, dummy -> counter, then 14 bytes (seven words, low byte first)      SET: 5, 1, status, message, flags, 0
//   DATA   : 5, 2, channel, then the buffer exactly as the drive builds it (header word {dm, length}, then the bytes)      STATUS: 5, 3, dummy -> counter, flags
extern "C" {
#include <ff.h>
#include <FreeRTOS.h>
#include <task.h>
#include <semphr.h>
#include "../mcu_hw.h"          // FPGA-Companion src/mcu_hw.h (this folder is copied to src/pcecd)
}
#include <stdlib.h>
#include <string.h>
#include "file_io.h"
#include "user_io.h"
#include "support/pcecd/pcecd.h"
#include "pcecd_poll.h"
#include "pcecd_link.h"

#define SPI_TARGET_CD 5

// ---------------------------------------------------------------- files
int FileOpen(fileTYPE *file, const char *name, char)
{
	FIL *fp = (FIL*)pvPortMalloc(sizeof(FIL));
	if (!fp) return 0;
	memset(fp, 0, sizeof(FIL));
	if (f_open(fp, name, FA_OPEN_EXISTING | FA_READ) != FR_OK) { vPortFree(fp); return 0; }
	file->h = fp;
	file->size = (int64_t)f_size(fp);
	return 1;
}
int FileClose(fileTYPE *file)
{
	if (file->h) { f_close((FIL*)file->h); vPortFree(file->h); }
	file->h = 0; file->size = 0;
	return 1;
}
int FileSeek(fileTYPE *file, int64_t offset, int origin)
{
	if (!file->h) return 0;
	FIL *fp = (FIL*)file->h;
	int64_t pos = offset;
	if (origin == SEEK_CUR) pos = (int64_t)f_tell(fp) + offset;
	else if (origin == SEEK_END) pos = (int64_t)f_size(fp) + offset;
	if (pos < 0) pos = 0;
	return f_lseek(fp, (FSIZE_t)pos) == FR_OK;
}
int FileReadAdv(fileTYPE *file, void *buf, int length, int)
{
	if (!file->h) return 0;
	UINT got = 0;
	if (f_read((FIL*)file->h, buf, length, &got) != FR_OK) return 0;
	return (int)got;
}
int FileLoad(const char *name, void *buf, int size)
{
	FIL *fp = (FIL*)pvPortMalloc(sizeof(FIL));
	if (!fp) return 0;
	memset(fp, 0, sizeof(FIL));
	UINT got = 0;
	if (f_open(fp, name, FA_OPEN_EXISTING | FA_READ) == FR_OK) { f_read(fp, buf, size, &got); f_close(fp); }
	vPortFree(fp);
	return (int)got;
}
const char *getFullPath(const char *name) { return name; }

// ---------------------------------------------------------------- the HPS bus over SPI target 5
static int cur_cmd = 0, set_bytes = 0;

uint16_t spi_uio_cmd_cont(uint16_t cmd)
{
	cur_cmd = cmd; set_bytes = 0;
	mcu_hw_spi_begin();
	mcu_hw_spi_tx_u08(SPI_TARGET_CD);
	if (cmd == UIO_CD_GET) {
		mcu_hw_spi_tx_u08(0);                       // GET
		mcu_hw_spi_tx_u08(0);                       // dummy byte: the FPGA loads the counter
		return mcu_hw_spi_tx_u08(0);                // the request counter
	}
	mcu_hw_spi_tx_u08(1);                           // SET
	return 0;
}
uint16_t spi_w(uint16_t word)
{
	if (cur_cmd == UIO_CD_GET) {
		uint16_t lo = mcu_hw_spi_tx_u08(0);
		uint16_t hi = mcu_hw_spi_tx_u08(0);
		return lo | (hi << 8);
	}
	mcu_hw_spi_tx_u08(word & 0xFF);
	mcu_hw_spi_tx_u08(word >> 8);
	set_bytes += 2;
	return 0;
}
void DisableIO()
{
	if (cur_cmd == UIO_CD_SET) while (set_bytes < 4) { mcu_hw_spi_tx_u08(0); set_bytes++; }   // cd_spi applies the message after its 4th byte
	mcu_hw_spi_end();
	cur_cmd = 0;
}

// sector and answer data: the buffer starts with the header word the FPGA expects
static int link_send_data(uint8_t *buf, int len, uint8_t index)
{
	mcu_hw_spi_begin();
	mcu_hw_spi_tx_u08(SPI_TARGET_CD);
	mcu_hw_spi_tx_u08(2);                           // DATA
	mcu_hw_spi_tx_u08(index);
	for (int i = 0; i < len; i++) mcu_hw_spi_tx_u08(buf[i]);
	mcu_hw_spi_end();
	return 1;
}

// ---------------------------------------------------------------- backup memory (logic in pcecd_poll.cpp; the SPI bytes and the files are here)
static void brm_spi_begin() { mcu_hw_spi_begin(); }        // (the logic sends the target byte 5 itself)
static uint8_t brm_spi_tx(uint8_t b) { return (uint8_t)mcu_hw_spi_tx_u08(b); }
static void brm_spi_end() { mcu_hw_spi_end(); }
static int brm_file_read(const char *path, uint8_t *buf, int n)
{
	FIL *fp = (FIL*)pvPortMalloc(sizeof(FIL));
	if (!fp) return 0;
	memset(fp, 0, sizeof(FIL));
	UINT got = 0;
	if (f_open(fp, path, FA_OPEN_EXISTING | FA_READ) == FR_OK) { f_read(fp, buf, n, &got); f_close(fp); }
	vPortFree(fp);
	return (int)got;
}
static int brm_file_write(const char *path, const uint8_t *buf, int n)
{
	FIL *fp = (FIL*)pvPortMalloc(sizeof(FIL));
	if (!fp) return 0;
	memset(fp, 0, sizeof(FIL));
	UINT put = 0; int ok = 0;
	if (f_open(fp, path, FA_CREATE_ALWAYS | FA_WRITE) == FR_OK) { ok = f_write(fp, buf, n, &put) == FR_OK && put == (UINT)n; if (f_close(fp) != FR_OK) ok = 0; }
	vPortFree(fp);
	return ok;
}
static SemaphoreHandle_t brm_lock = 0;           // the mount runs in the menu's task, the poll in the CD task: one backup memory transfer (several SPI transactions) at a time
static const PceBrmOps brm_ops = { brm_spi_begin, brm_spi_tx, brm_spi_end, brm_file_read, brm_file_write };

// ---------------------------------------------------------------- task
static TaskHandle_t cd_task = 0;

static void pce_cd_task(void *)
{
	for (;;) {
		uint32_t now = (uint32_t)(xTaskGetTickCount() * portTICK_PERIOD_MS);
		pce_cd_poll(now);
		if (brm_lock && xSemaphoreTake(brm_lock, 0) == pdTRUE) { pce_brm_poll(now); xSemaphoreGive(brm_lock); }                               // the game changed the backup memory? save it to <cue>.sav
		ulTaskNotifyTake(pdTRUE, pdMS_TO_TICKS(1));      // woken by the FPGA's interrupt (bit 4) or after 1 ms
	}
}

void pcecd_start(void)
{
	brm_lock = xSemaphoreCreateMutex();
	pce_brm_init(&brm_ops);
	if (!cd_task) xTaskCreate(pce_cd_task, "pcecd", 4096, NULL, configMAX_PRIORITIES - 4, &cd_task);
}

void pcecd_handle_event(void)                        // irq bit 4 from sys_handle_interrupts()
{
	if (cd_task) xTaskNotifyGive(cd_task);
}

// ENABLE (cd_spi command 4): CD_EN of the core. On when a disc is mounted, off when it is ejected or the mount failed. (The FPGA also switches it off by itself
// when a HuCard or System Card image starts streaming, so load the System Card first and the .cue after it.)
// Bit 1 of the byte is AC_EN, the Arcade Card (phase 8 FPGA; older bitstreams ignore it). It is off unless pcecd_set_arcade_card(1) was called before the mount,
// because CD-ROM2 and Super CD games do not need the card and MiSTer's own default for it is not checked here.
#ifndef PCECD_ARCADE_DEFAULT
#define PCECD_ARCADE_DEFAULT 0
#endif
static int ac_wanted = PCECD_ARCADE_DEFAULT;
void pcecd_set_arcade_card(int on) { ac_wanted = on ? 1 : 0; }       // for the menu; takes effect at the next mount

static void link_enable(int on)
{
	mcu_hw_spi_begin();
	mcu_hw_spi_tx_u08(SPI_TARGET_CD);
	mcu_hw_spi_tx_u08(4);
	mcu_hw_spi_tx_u08(on ? (1 | (ac_wanted ? 2 : 0)) : 0);
	mcu_hw_spi_end();
}

int pcecd_mount(const char *cue_path)                // from sdc_image_open() for the CD drive slot
{
	int ok = pce_cd_mount(cue_path, link_send_data);
	if (brm_lock && xSemaphoreTake(brm_lock, pdMS_TO_TICKS(2000)) == pdTRUE) { pce_brm_mount(ok ? cue_path : ""); xSemaphoreGive(brm_lock); }                 // saves the old disc's backup memory, loads <cue>.sav into the FPGA
	link_enable(ok && cue_path && cue_path[0]);
	return ok;
}
