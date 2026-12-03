`timescale 1ps/1ps
// simulation stand-in for pll_sdram: 85.714 MHz, locked after 2 us
module pll_sdram (input clkin, output reg clkout0 = 0, output reg locked = 0);
    always #5833 clkout0 = ~clkout0;
    initial #2000000 locked = 1;
endmodule

// simulation model of the ECP5 DDR output flip-flop: D0 while SCLK is high, D1 while it is low (taken at the rising edge)
module ODDRX1F (input SCLK, RST, D0, D1, output Q);
    reg q0 = 0, q1 = 1;
    always @(posedge SCLK) begin q0 <= D0; q1 <= D1; end
    assign Q = SCLK ? q0 : q1;
endmodule
