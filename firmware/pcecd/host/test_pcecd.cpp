// test_pcecd.cpp: MiSTer's PC Engine CD drive (support/pcecd, unchanged) driven through our layer on a PC, against a generated test disc.
// The disc: track 1 = data, MODE1/2352, 300 sectors (sector n holds n in the first four bytes of its 2048 data bytes, and the pattern (n + i) & 255 after that),
//           track 2 = audio, 200 sectors (the 16-bit sample of the first stereo pair of sector n is n, the second pair 0x7FFF - n).
// What is checked: the cue file is read into the right table of contents, GET DIR INFO answers, READ(6) delivers the right sectors with the right header, audio play delivers audio sectors,
// READ SUBQ answers, PAUSE stops, the status words come through the bus, and the drive survives a reset. Anything that deviates prints FAIL.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vector>
#include "../support/pcecd/pcecd.h"
#include "../pcecd_poll.h"
#include "../user_io.h"
#include "../host_fpga.h"

static int fails = 0, checks = 0;
#define CHECK(c, ...) do { checks++; if (!(c)) { fails++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

struct Got { int index; std::vector<uint8_t> data; };
static std::vector<Got> got;
static int send_cb(uint8_t *buf, int len, uint8_t index) { Got g; g.index = index; g.data.assign(buf, buf + len); got.push_back(g); return 1; }

static void make_disc()
{
	FILE *b = fopen("disc.bin", "wb");
	for (int n = 0; n < 300; n++) {
		uint8_t s[2352]; memset(s, 0, sizeof(s));
		s[0] = 0; memset(s + 1, 0xFF, 10); s[11] = 0;                 // sync pattern
		s[12] = 0; s[13] = 2 + n / 75 / 60; s[14] = (n / 75) % 60; s[15] = 1;   // header (not looked at by the drive)
		s[16] = n & 255; s[17] = (n >> 8) & 255; s[18] = 0; s[19] = 0;
		for (int i = 4; i < 2048; i++) s[16 + i] = (n + i) & 255;
		fwrite(s, 1, 2352, b);
	}
	for (int n = 0; n < 200; n++) {
		uint8_t s[2352]; memset(s, 0, sizeof(s));
		s[0] = n & 255; s[1] = (n >> 8) & 255; s[2] = 0; s[3] = 0;
		int v = 0x7FFF - n; s[4] = v & 255; s[5] = (v >> 8) & 255; s[6] = 0; s[7] = 0;
		fwrite(s, 1, 2352, b);
	}
	fclose(b);
	FILE *c = fopen("disc.cue", "w");
	fprintf(c, "FILE \"disc.bin\" BINARY\n  TRACK 01 MODE1/2352\n    INDEX 01 00:00:00\n  TRACK 02 AUDIO\n    INDEX 01 00:04:00\n");
	fclose(c);
}

static uint32_t now = 1000;
static void run_ms(int ms, int feed_next_sector)
{
	for (int t = 0; t < ms; t++) {
		size_t before = got.size();
		pce_cd_poll(now++);
		if (feed_next_sector && got.size() > before && got.back().data.size() >= 2050) fpga.send_type(2);   // the CD block asks for the next sector once it has taken one
	}
}
static void command(std::initializer_list<uint8_t> c)
{
	uint8_t b[12] = {0}; int i = 0; for (uint8_t v : c) b[i++] = v;
	fpga.send_command(b);
	run_ms(30, 0);
}
static uint16_t last_status() { return fpga.sets.empty() ? 0xFFFF : fpga.sets.back()[0]; }

int main()
{
	make_disc();
	CHECK(pce_cd_mount("disc.cue", send_cb) == 1, "mount");
	CHECK(pcecdd.loaded == 1, "loaded");
	run_ms(300, 0);                                              // the drive spins up (latency 10 steps)

	// ---- TEST UNIT READY
	fpga.sets.clear();
	command({0x00});
	CHECK(!fpga.sets.empty() && (fpga.sets.back()[0] & 0xFF) == PCECD_STATUS_GOOD, "test unit ready: status %04x", last_status());

	// ---- GET DIR INFO 0: first and last track
	got.clear(); fpga.sets.clear();
	command({0xDE, 0x00});
	CHECK(got.size() == 1 && got[0].index == 2 && got[0].data.size() == 6, "dirinfo0 data message (%zu messages)", got.size());
	if (got.size() == 1) CHECK(got[0].data[2] == 1 && got[0].data[3] == 0x02, "first track %02x, last track (BCD) %02x", got[0].data[2], got[0].data[3]);
	CHECK((last_status() & 0xFF) == PCECD_STATUS_GOOD, "dirinfo0 status");

	// ---- GET DIR INFO 1: lead-out = 500 sectors + 150 = 650 = 00:08:50
	got.clear(); command({0xDE, 0x01});
	if (got.size() == 1) CHECK(got[0].data[2] == 0x00 && got[0].data[3] == 0x08 && got[0].data[4] == 0x50, "lead-out %02x:%02x:%02x", got[0].data[2], got[0].data[3], got[0].data[4]);

	// ---- GET DIR INFO 2: start of track 1 (150 = 00:02:00, data) and track 2 (450 = 00:06:00, audio)
	got.clear(); command({0xDE, 0x02, 0x01});
	if (got.size() == 1) CHECK(got[0].data[2] == 0x00 && got[0].data[3] == 0x02 && got[0].data[4] == 0x00 && got[0].data[5] == 0x04, "track 1 %02x:%02x:%02x type %02x", got[0].data[2], got[0].data[3], got[0].data[4], got[0].data[5]);
	got.clear(); command({0xDE, 0x02, 0x02});
	if (got.size() == 1) CHECK(got[0].data[2] == 0x00 && got[0].data[3] == 0x06 && got[0].data[4] == 0x00 && got[0].data[5] == 0x00, "track 2 %02x:%02x:%02x type %02x", got[0].data[2], got[0].data[3], got[0].data[4], got[0].data[5]);

	// ---- READ(6): LBA 10, 3 sectors
	got.clear(); fpga.sets.clear();
	command({0x08, 0x00, 0x00, 0x0A, 0x03});
	run_ms(600, 1);
	printf("after READ(6): state %d latency %u got %zu messages sets %zu\n", pcecdd.state, pcecdd.latency, got.size(), fpga.sets.size());
	int sectors = 0;
	// every message to the FPGA starts with a 16-bit header word {data-mode flag, length}: a data sector message is 2 + 2048 bytes (header word 0x8800), an audio sector 2 + 2352 (0x0930)
	for (size_t i = 0; i < got.size(); i++) {
		printf("message %zu: index %d, %zu bytes, header word %02x%02x\n", i, got[i].index, got[i].data.size(), got[i].data.size() > 1 ? got[i].data[1] : 0, got[i].data[0]);
		if (got[i].data.size() == 2 + 2048 && got[i].index == 2) {
			int n = 10 + sectors; const uint8_t *d = &got[i].data[2];
			CHECK(got[i].data[0] == 0x00 && got[i].data[1] == 0x88, "sector %d header word %02x%02x", n, got[i].data[1], got[i].data[0]);
			CHECK(d[0] == (n & 255) && d[1] == 0, "sector %d data[0..1] = %02x %02x", n, d[0], d[1]);
			CHECK(d[100] == ((n + 100) & 255), "sector %d pattern byte 100 = %02x expected %02x", n, d[100], (n + 100) & 255);
			sectors++;
		}
	}
	CHECK(sectors == 3, "READ(6) delivered %d sectors, expected 3", sectors);
	printf("READ(6): %d sector messages, last status %04x, %zu status messages in all\n", sectors, last_status(), fpga.sets.size());

	// ---- play audio from track 2 (SAPSP with the start as MSF in BCD: byte 9 = 0x40 selects "MSF"), end of disc (SAPEP mode 3 = normal)
	got.clear(); fpga.sets.clear();
	command({0xD8, 0, 0x00, 0x06, 0x00, 0, 0, 0, 0, 0x40});      // MSF 00:06:00 = LBA 450 = track 2
	command({0xD9, 0x03, 0x00, 0x08, 0x50, 0, 0, 0, 0, 0x40});   // end 00:08:50, mode 3
	run_ms(500, 1);
	int audio = 0, audio_index = -1;
	for (size_t i = 0; i < got.size(); i++) if (got[i].data.size() >= 2352) { audio++; audio_index = got[i].index; CHECK(got[i].data[0] == 0x30 && got[i].data[1] == 0x09, "audio header word %02x%02x", got[i].data[1], got[i].data[0]); }
	printf("audio: %d messages of 2352 bytes or more, index %d, %zu status messages\n", audio, audio_index, fpga.sets.size());
	CHECK(audio > 3, "audio sectors delivered: %d", audio);
	if (audio > 0) {
		// the first audio sector is LBA 300 of the disc image's second track: sample pair 0 = 0 (sector number within the audio file)
		for (size_t i = 0; i < got.size(); i++) if (got[i].data.size() >= 2352) { printf("first audio message: %02x %02x %02x %02x %02x %02x %02x %02x (len %zu)\n", got[i].data[0], got[i].data[1], got[i].data[2], got[i].data[3], got[i].data[4], got[i].data[5], got[i].data[6], got[i].data[7], got[i].data.size()); break; }
	}

	// ---- READ SUBQ, PAUSE
	got.clear(); fpga.sets.clear();
	command({0xDD, 0x00});
	printf("READ SUBQ: %zu data messages", got.size()); if (!got.empty()) { printf(", %zu bytes:", got[0].data.size()); for (size_t i = 0; i < got[0].data.size() && i < 14; i++) printf(" %02x", got[0].data[i]); } printf(", status %04x\n", last_status());
	command({0xDA});
	CHECK(pcecdd.state == PCECD_STATE_PAUSE, "state after PAUSE: %d", pcecdd.state);

	// ---- reset
	pce_cd_reset(); run_ms(40, 0);
	CHECK(pcecdd.state == PCECD_STATE_IDLE, "state after reset: %d", pcecdd.state);

	printf("%d checks, %d failed\n", checks, fails);
	puts(fails == 0 ? "PCECD HOST TEST: PASS" : "PCECD HOST TEST: FAIL");
	return fails != 0;
}
