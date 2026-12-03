// sim_models.v: behavioural stand-ins for the ECP5 primitives this testbench needs (iverilog; not for synthesis).
module ODDRX1F (input SCLK, RST, D0, D1, output Q);   // D0 goes out while SCLK is high, D1 while it is low, both taken at the rising edge
    reg q0 = 0, q1 = 0;
    always @(posedge SCLK) begin q0 <= D0; q1 <= D1; end
    assign Q = SCLK ? q0 : q1;
endmodule
module pll_hdmi (input clkin, output reg clkout0 = 0, output clkout1, output reg locked = 0);   // replaces pll_hdmi.v: 135 MHz and 27 MHz
    always #3703.7 clkout0 = ~clkout0;
    integer n = 0; reg c27 = 0;
    always @(posedge clkout0) begin n <= (n == 4) ? 0 : n + 1; if (n == 0) c27 <= 1; else if (n == 2) c27 <= 0; end
    assign clkout1 = c27;
    initial #2000000 locked = 1;
endmodule
