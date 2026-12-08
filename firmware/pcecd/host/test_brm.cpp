// test_brm.cpp: the backup memory logic of pcecd_poll.cpp (load <cue>.sav at mount, save after the game changed it) against a byte-level model of the FPGA's cd_spi commands 3, 5, 6
// (rtl/cd/cd_spi.vhd, tested there by tb_cd_spi.vhd) and a model of the SD card's files. PASS / FAIL on the last line.
#include <stdio.h>
#include <string.h>
#include <map>
#include <string>
#include <vector>
#include "pcecd_poll.h"

// ---- model of the FPGA side
static uint8_t mem[PCE_BRM_SIZE]; static unsigned ptr = 0; static bool dirty = false;
static int tx_idx = 0, state = 0, cmd = -1; static uint8_t out_r = 0;
static void m_begin() { tx_idx = 0; cmd = -1; }
static uint8_t m_tx(uint8_t b)
{
	uint8_t ret = out_r;
	if (tx_idx == 0) { /* target byte */ }
	else if (tx_idx == 1) { cmd = b; state = 0; out_r = 0; if (b == 6) dirty = false; }
	else {
		int st = state; state++;
		if (cmd == 5) { if (st == 0) ptr = (ptr & 0x700) | b; else if (st == 1) ptr = (ptr & 0xFF) | ((b & 7) << 8); else { mem[ptr] = b; ptr = (ptr + 1) & 0x7FF; } }
		else if (cmd == 6) { out_r = mem[ptr]; ptr = (ptr + 1) & 0x7FF; }
		else if (cmd == 3) { if (st == 0) out_r = 0; else if (st == 1) out_r = dirty ? 2 : 0; }
	}
	tx_idx++;
	return ret;
}
static void m_end() {}
static void core_write(unsigned a, uint8_t v) { mem[a & 0x7FF] = v; dirty = true; }

// ---- model of the files
static std::map<std::string, std::vector<uint8_t> > files; static int writes = 0; static std::string last_written;
static int f_read(const char *p, uint8_t *buf, int n) { auto it = files.find(p); if (it == files.end()) return 0; int k = (int)it->second.size() < n ? (int)it->second.size() : n; memcpy(buf, it->second.data(), k); return k; }
static int f_write(const char *p, const uint8_t *buf, int n) { files[p] = std::vector<uint8_t>(buf, buf + n); writes++; last_written = p; return 1; }

static int bad = 0;
#define CHECK(c, msg) do { if (!(c)) { printf("FAIL: %s\n", msg); bad++; } } while (0)
static bool mem_is(const std::vector<uint8_t> &v) { return v.size() == PCE_BRM_SIZE && memcmp(v.data(), mem, PCE_BRM_SIZE) == 0; }

int main()
{
	static const PceBrmOps ops = { m_begin, m_tx, m_end, f_read, f_write };
	pce_brm_init(&ops);

	// 1. a disc with a .sav: the FPGA gets its content, nothing is dirty, nothing is written
	std::vector<uint8_t> a(PCE_BRM_SIZE); for (int i = 0; i < PCE_BRM_SIZE; i++) a[i] = (uint8_t)(i * 7 + 1);
	files["/CD/Game A.sav"] = a;
	pce_brm_mount("/CD/Game A.cue");
	CHECK(mem_is(a), "the FPGA memory equals Game A.sav after the mount");
	CHECK(!dirty, "not dirty after the load");
	pce_brm_poll(0); pce_brm_poll(5000);
	CHECK(writes == 0, "no write without a change");

	// 2. the game changes the memory: saved 1 s after the first sighting, not before
	core_write(0x10, 0xEE); core_write(0x7FF, 0x42);
	pce_brm_poll(10000);                              // sees it (every 100 ms)
	CHECK(writes == 0, "not saved at once");
	core_write(0x11, 0x99);                           // more writes while waiting
	pce_brm_poll(10500); CHECK(writes == 0, "not saved after 0.5 s");
	pce_brm_poll(11000); CHECK(writes == 1 && last_written == "/CD/Game A.sav", "saved after 1 s to the .sav next to the .cue");
	CHECK(files["/CD/Game A.sav"].size() == PCE_BRM_SIZE && files["/CD/Game A.sav"][0x10] == 0xEE && files["/CD/Game A.sav"][0x11] == 0x99 && files["/CD/Game A.sav"][0x7FF] == 0x42 && files["/CD/Game A.sav"][5] == a[5], "the file holds the whole memory, changes included");
	CHECK(!dirty, "the read cleared the dirty flag");
	pce_brm_poll(12000); pce_brm_poll(20000); CHECK(writes == 1, "no second write without a change");

	// 3. a change right before another disc is mounted: the old disc is saved first, the new one starts clean (no file = zeros)
	core_write(0x20, 0x77);
	pce_brm_poll(30000);
	pce_brm_mount("/CD/Game B.cue");
	CHECK(writes == 2 && files["/CD/Game A.sav"][0x20] == 0x77, "the old disc's change was saved at the mount");
	bool zeros = true; for (int i = 0; i < PCE_BRM_SIZE; i++) if (mem[i]) zeros = false;
	CHECK(zeros, "a disc without .sav starts with an empty memory");
	CHECK(!dirty, "not dirty after the second load");
	core_write(0x30, 0x55); pce_brm_poll(40000); pce_brm_poll(41000);
	CHECK(writes == 3 && last_written == "/CD/Game B.sav" && files["/CD/Game B.sav"][0x30] == 0x55, "the new disc saves to its own file");

	// 4. eject with a change pending: saved; afterwards nothing is saved any more
	core_write(0x31, 0x56);
	pce_brm_mount("");
	CHECK(writes == 4 && files["/CD/Game B.sav"][0x31] == 0x56, "eject saves a pending change");
	core_write(0x32, 0x57); pce_brm_poll(50000); pce_brm_poll(60000);
	CHECK(writes == 4, "no disc, no save");

	// 5. file names
	pce_brm_mount("/CD/Dir.v2/game"); core_write(1, 1); pce_brm_poll(70000); pce_brm_poll(71000);
	CHECK(last_written == "/CD/Dir.v2/game.sav", "a dot in the folder name is not an extension");
	pce_brm_mount("noext.cue"); core_write(1, 2); pce_brm_poll(80000); pce_brm_poll(81000);
	CHECK(last_written == "noext.sav", "a .cue in the current folder");

	// 6. a short .sav file is padded with zeros
	files["/CD/Short.sav"] = std::vector<uint8_t>(10, 0xAB);
	pce_brm_mount("/CD/Short.cue");
	CHECK(mem[9] == 0xAB && mem[10] == 0 && mem[2047] == 0, "a short .sav is padded with zeros");

	printf(bad ? "BRM HOST TEST: FAIL (%d)\n" : "BRM HOST TEST: PASS\n", bad);
	return bad != 0;
}
