// PCEHero shim of what the CD drive uses from MiSTer's user_io.h and spi.h: the HPS bus to the FPGA's CD interface. A "message" is a command word followed by 16-bit words:
//   UIO_CD_SET  drive -> FPGA:  word 0 = status (low byte) and message (high byte), word 1 = flags (bit 0: the drive asks the FPGA for data, bit 1: region)
//   UIO_CD_GET  FPGA -> drive:  the first call returns a request counter (changes when the FPGA has something new); then seven words: the 96-bit SCSI command
//               and a word whose low byte is the type (0 = command, 1 = MODE SELECT data, 2 = ready for the next sector, 0xFF = reset)
// The functions are provided by the layer below (shim_host.cpp, pcecd_link.cpp).
#ifndef USER_IO_H
#define USER_IO_H
#include <stdint.h>
#define UIO_CD_GET 0x34
#define UIO_CD_SET 0x35
#ifndef DISKLED_ON
#define DISKLED_ON do { } while (0)    // MiSTer lights the disk LED while the drive reads; nothing here
#endif
uint16_t spi_uio_cmd_cont(uint16_t cmd);
uint16_t spi_w(uint16_t word);
void DisableIO();
#endif
