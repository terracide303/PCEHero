#ifndef HOST_FPGA_H
#define HOST_FPGA_H
#include <stdint.h>
#include <vector>
struct HostFpga
{
	uint8_t req = 0;                              // the request counter the drive polls
	uint16_t words[7] = {0};                      // the pending request: 96-bit command and the type word
	std::vector<std::vector<uint16_t>> sets;      // every UIO_CD_SET message the drive sent: {status|message<<8, flags}
	void send_command(const uint8_t cmd12[12]) { for (int i = 0; i < 6; i++) words[i] = cmd12[2*i] | (cmd12[2*i+1] << 8); words[6] = 0; req++; }
	void send_type(uint8_t type) { for (int i = 0; i < 6; i++) words[i] = 0; words[6] = type; req++; }
};
extern HostFpga fpga;
#endif
