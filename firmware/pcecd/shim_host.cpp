// shim_host.cpp: the layer below the CD drive on a PC: files through stdio, and the FPGA as a recorder that can queue requests (what the CD block would send).
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vector>
#include "file_io.h"
#include "user_io.h"
#include "host_fpga.h"

int FileOpen(fileTYPE *file, const char *name, char)
{
	FILE *f = fopen(name, "rb");
	if (!f) return 0;
	file->h = f;
	fseeko(f, 0, SEEK_END); file->size = ftello(f); fseeko(f, 0, SEEK_SET);
	return 1;
}
int FileClose(fileTYPE *file) { if (file->h) fclose((FILE*)file->h); file->h = 0; file->size = 0; return 1; }
int FileSeek(fileTYPE *file, int64_t offset, int origin) { return file->h ? (fseeko((FILE*)file->h, offset, origin) == 0) : 0; }
int FileReadAdv(fileTYPE *file, void *buf, int length, int) { return file->h ? (int)fread(buf, 1, length, (FILE*)file->h) : 0; }
int FileLoad(const char *name, void *buf, int size)
{
	FILE *f = fopen(name, "rb");
	if (!f) return 0;
	int n = (int)fread(buf, 1, size, f);
	fclose(f);
	return n;
}
const char *getFullPath(const char *name) { return name; }

// ---- the FPGA's side of the CD bus ----
HostFpga fpga;

static int cur_cmd = 0; static std::vector<uint16_t> cur_msg; static int get_pos = 0;

uint16_t spi_uio_cmd_cont(uint16_t cmd)
{
	cur_cmd = cmd; cur_msg.clear(); get_pos = 0;
	if (cmd == UIO_CD_GET) return fpga.req;
	return 0;
}
uint16_t spi_w(uint16_t word)
{
	if (cur_cmd == UIO_CD_SET) { cur_msg.push_back(word); return 0; }
	if (cur_cmd == UIO_CD_GET) { return get_pos < 7 ? fpga.words[get_pos++] : 0; }
	return 0;
}
void DisableIO()
{
	if (cur_cmd == UIO_CD_SET && !cur_msg.empty()) fpga.sets.push_back(cur_msg);
	cur_cmd = 0;
}
