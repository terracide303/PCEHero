// PCEHero shim of the part of MiSTer's file_io.h that the CD drive uses. The implementation is in shim_host.cpp (stdio) or pcecd_link.cpp (FatFs).
#ifndef FILE_IO_H
#define FILE_IO_H
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>

struct fileTYPE
{
	void*    h;          // the file handle of the layer below (FILE* on a PC), null when closed
	int64_t  size;       // size in bytes
	fileTYPE() : h(0), size(0) {}
	int opened() { return h != 0; }
};

int FileOpen(fileTYPE *file, const char *name, char mute = 0);
int FileClose(fileTYPE *file);
int FileSeek(fileTYPE *file, int64_t offset, int origin);
int FileReadAdv(fileTYPE *file, void *pBuffer, int length, int failres = 0);
int FileLoad(const char *name, void *pBuffer, int size);       // returns the number of bytes loaded, 0 on failure
const char *getFullPath(const char *name);
#endif
