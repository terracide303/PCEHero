// test_real_disc.cpp: mounts a real .cue given on the command line (make -C firmware/pcecd/host realdisc DISC=/path/game.cue): track table, lead-out, first data track, three sectors, IPL text. No disc data is in the repo.
// test_pcecd.cpp: MiSTer's PC Engine CD drive (support/pcecd, unchanged) driven through our layer on a PC, against a generated test disc.
// The disc: track 1 = data, MODE1/2352, 300 sectors (sector n holds n in the first four bytes of its 2048 data bytes, and the pattern (n + i) & 255 after that),
//           track 2 = audio, 200 sectors (the 16-bit sample of the first stereo pair of sector n is n, the second pair 0x7FFF - n).
// What is checked: the cue file is read into the right table of contents, GET DIR INFO answers, READ(6) delivers the right sectors with the right header, audio play delivers audio sectors,
// READ SUBQ answers, PAUSE stops, the status words come through the bus, and the drive survives a reset. Anything that deviates prints FAIL.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vector>
#include <string>
#include "../support/pcecd/pcecd.h"
#include "../pcecd_poll.h"
#include "../user_io.h"
#include "../host_fpga.h"

static int fails = 0, checks = 0;
#define CHECK(c, ...) do { checks++; if (!(c)) { fails++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

struct Got { int index; std::vector<uint8_t> data; };
static std::vector<Got> got;
static int send_cb(uint8_t *buf, int len, uint8_t index) { Got g; g.index = index; g.data.assign(buf, buf + len); got.push_back(g); return 1; }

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

int main(int argc, char **argv)
{
	CHECK(pce_cd_mount(argv[1], send_cb) == 1, "mount");
	printf("loaded %d, tracks %d\n", pcecdd.loaded, pcecdd.toc.last);
	run_ms(300, 0);
	got.clear(); command({0xDE, 0x00});
	if (got.size() == 1) printf("first track %02x last track (BCD) %02x\n", got[0].data[2], got[0].data[3]);
	got.clear(); command({0xDE, 0x01});
	if (got.size() == 1) printf("lead-out %02x:%02x:%02x\n", got[0].data[2], got[0].data[3], got[0].data[4]);
	int data_lba = -1;
	for (int t = 1; t <= pcecdd.toc.last; t++) {
		got.clear(); command({0xDE, 0x02, (uint8_t)(((t/10)<<4)|(t%10))});
		if (got.size() == 1) { printf("track %d start %02x:%02x:%02x type %02x\n", t, got[0].data[2], got[0].data[3], got[0].data[4], got[0].data[5]);
			if (got[0].data[5] == 0x04 && data_lba < 0) { int m=(got[0].data[2]>>4)*10+(got[0].data[2]&15), s=(got[0].data[3]>>4)*10+(got[0].data[3]&15), f=(got[0].data[4]>>4)*10+(got[0].data[4]&15); data_lba = (m*60+s)*75+f-150; } }
	}
	printf("first data track LBA %d\n", data_lba);
	if (data_lba >= 0) {
		got.clear(); fpga.sets.clear();
		command({0x08, (uint8_t)(data_lba>>16), (uint8_t)(data_lba>>8), (uint8_t)data_lba, 0x03});
		run_ms(900, 1);
		int n = 0, found = 0;
		for (size_t i = 0; i < got.size(); i++) if (got[i].data.size() == 2050 && got[i].index == 2) {
			n++; std::string s((char*)&got[i].data[2], 2048);
			if (s.find("PC Engine CD-ROM SYSTEM") != std::string::npos) found = 1;
			printf("sector %d first bytes %02x %02x %02x %02x\n", n, got[i].data[2], got[i].data[3], got[i].data[4], got[i].data[5]);
		}
		printf("data sectors delivered %d, IPL text 'PC Engine CD-ROM SYSTEM' %s, status %04x\n", n, found ? "FOUND" : "not found", last_status());
	}
	return 0;
}
