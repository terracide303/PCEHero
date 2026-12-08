// pcecd_poll.cpp: the poll loop of MiSTer's support/pcecd/pcecd.cpp (pcecd_poll, pcecd_reset), with the timer made a parameter and the MiSTer-only parts (BIOS upload, menu, mounting
// through user_io) left out. The logic of pcecd_poll() is MiSTer's (GPL-3, commit f47acd3d71d302893d8ad49dde4268223cd4c9f8); the rest is new for PCEHero.
#include <stdio.h>
#include <string.h>
#include "support/pcecd/pcecd.h"
#include "user_io.h"
#include "pcecd_poll.h"

static int need_reset = 0;
static uint8_t has_command = 0;
static uint32_t poll_timer = 0;           // the time (ms) of the next 13.33 ms step
static uint8_t last_req = 0, adj = 0;
static int timer_valid = 0;
static int reading_step = 0;

void pce_cd_reset() { need_reset = 1; }

int pce_cd_mount(const char *cue_path, SendDataFunc send)
{
	pcecdd.Unload();
	pcecdd.state = PCECD_STATE_NODISC;
	if (cue_path && strlen(cue_path) && pcecdd.Load(cue_path) > 0)
	{
		pcecdd.state = pcecdd.loaded ? PCECD_STATE_IDLE : PCECD_STATE_NODISC;
		pcecdd.latency = 10;
		pcecdd.SendData = send;
		return 1;
	}
	return 0;
}

// one pass of MiSTer's pcecd_poll(); now_ms is a free-running millisecond counter
void pce_cd_poll(uint32_t now_ms)
{
	if (!timer_valid) { poll_timer = now_ms + 13; timer_valid = 1; }

	if ((int32_t)(now_ms - poll_timer) >= 0)
	{
		if ((!pcecdd.latency) && (pcecdd.state == PCECD_STATE_READ)) {
			poll_timer += 16;			// 16.0 ms between frames if reading data
		} else {
			poll_timer += 13 + ((adj == 3) ? 1 : 0);	// 13.33 ms otherwise (including latency counts)
			if (adj > 3) adj = 3;
			if (--adj <= 0) adj = 3;
		}

		if (pcecdd.has_status && !pcecdd.latency) {
			pcecdd.SendStatus(pcecdd.GetStatus());
			pcecdd.has_status = 0;
		}
		else if (pcecdd.data_req && !pcecdd.latency) {
			pcecdd.SendDataRequest();
			pcecdd.data_req = false;
		}

		pcecdd.Update();
	}

	uint8_t req = spi_uio_cmd_cont(UIO_CD_GET);
	if (req != last_req)
	{
		last_req = req;

		uint16_t data_in[7];
		for (int i = 0; i < 7; i++) data_in[i] = spi_w(0);
		DisableIO();

		switch (data_in[6] & 0xFF)
		{
		case 0:
			pcecdd.SetCommand((uint8_t*)data_in);
			pcecdd.CommandExec();
			has_command = 1;
			break;
		case 1:
			pcecdd.SendStatus(0);               // MODE SELECT(6) data: ignored, as in MiSTer
			break;
		case 2:
			pcecdd.can_read_next = true;
			break;
		default:
			need_reset = 1;
			break;
		}
	}
	else
		DisableIO();

	if (need_reset) {
		need_reset = 0;
		pcecdd.Reset();
		timer_valid = 0;
	}
	(void)has_command; (void)reading_step;
}

// ---------------------------------------------------------------- backup memory
static const PceBrmOps *brm_ops = 0;
static char brm_path[256] = "";
static uint8_t brm_buf[PCE_BRM_SIZE];
static int brm_pending = 0;
static uint32_t brm_since = 0, brm_next = 0;

void pce_brm_init(const PceBrmOps *ops) { brm_ops = ops; brm_path[0] = 0; brm_pending = 0; }

static void brm_set_pointer(uint16_t addr)
{
	brm_ops->spi_begin(); brm_ops->spi_tx(5); brm_ops->spi_tx(5); brm_ops->spi_tx(addr & 0xFF); brm_ops->spi_tx((addr >> 8) & 7); brm_ops->spi_end();
}
static void brm_write(uint16_t addr, const uint8_t *buf, int n)
{
	brm_ops->spi_begin(); brm_ops->spi_tx(5); brm_ops->spi_tx(5); brm_ops->spi_tx(addr & 0xFF); brm_ops->spi_tx((addr >> 8) & 7);
	for (int i = 0; i < n; i++) brm_ops->spi_tx(buf[i]);
	brm_ops->spi_end();
}
static void brm_read(uint16_t addr, uint8_t *buf, int n)        // starting this command also clears the FPGA's dirty flag
{
	brm_set_pointer(addr);
	brm_ops->spi_begin(); brm_ops->spi_tx(5); brm_ops->spi_tx(6); brm_ops->spi_tx(0);                // dummy byte: the FPGA loads byte 0
	for (int i = 0; i < n; i++) buf[i] = brm_ops->spi_tx(0);
	brm_ops->spi_end();
}
static int brm_dirty()
{
	brm_ops->spi_begin(); brm_ops->spi_tx(5); brm_ops->spi_tx(3); brm_ops->spi_tx(0);                // STATUS: dummy, request counter, flags
	brm_ops->spi_tx(0); uint8_t flags = brm_ops->spi_tx(0);
	brm_ops->spi_end();
	return (flags >> 1) & 1;
}
static void brm_make_path(const char *cue, char *out, int n)
{
	strncpy(out, cue, n - 1); out[n - 1] = 0;
	char *dot = strrchr(out, '.'), *slash = strrchr(out, '/');
	if (dot && (!slash || dot > slash)) *dot = 0;
	strncat(out, ".sav", n - strlen(out) - 1);
}

void pce_brm_flush()
{
	if (!brm_ops || !brm_path[0]) return;
	brm_read(0, brm_buf, PCE_BRM_SIZE);
	brm_ops->file_write(brm_path, brm_buf, PCE_BRM_SIZE);
	brm_pending = 0;
}

void pce_brm_mount(const char *cue_path)
{
	if (!brm_ops) return;
	if (brm_path[0] && brm_dirty()) pce_brm_flush();               // the old disc's saves first
	brm_path[0] = 0; brm_pending = 0;
	if (!cue_path || !cue_path[0]) return;
	brm_make_path(cue_path, brm_path, sizeof(brm_path));
	memset(brm_buf, 0, PCE_BRM_SIZE);
	brm_ops->file_read(brm_path, brm_buf, PCE_BRM_SIZE);
	brm_write(0, brm_buf, PCE_BRM_SIZE);
	brm_read(0, brm_buf, 1);                                        // clears the dirty flag: what was just loaded is not a change
}

void pce_brm_poll(uint32_t now_ms)
{
	if (!brm_ops || !brm_path[0]) return;
	if ((int32_t)(now_ms - brm_next) < 0) return;
	brm_next = now_ms + 100;
	if (brm_dirty()) {
		if (!brm_pending) { brm_pending = 1; brm_since = now_ms; }
		else if ((int32_t)(now_ms - brm_since) >= 1000) pce_brm_flush();
	} else brm_pending = 0;
}
