`timescale 1ps/1ps
// simulation stand-in for pll_sdram: 85.714 MHz, locked after 2 us
module pll_sdram (input clkin, output reg clkout0 = 0, output reg locked = 0);
    always #5833 clkout0 = ~clkout0;
    initial #2000000 locked = 1;
endmodule
