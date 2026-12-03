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
