// pcehero_p4_top.v: phase 4 top for the Icepi Zero 45F: PLL, the VHDL core part (pcehero_p4_core: PC Engine core, scaler, HDMI, UART) and the ROM in the SDRAM
// (rom_sdram_wrap). The SDRAM data pins sit here because yosys cannot map them when they pass through a VHDL top ("unsupported tristate IO pattern").
module pcehero_p4_top (
    input  wire        clk50,
    input  wire        s2,                  // reset button, low = pressed
    output wire [4:0]  led,
    output wire        uart_tx,
    output wire [2:0]  gpdi_dp,
    output wire        gpdi_clkp,
    output wire        O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n,
    inout  wire [15:0] IO_sdram_dq,
    output wire [12:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba, O_sdram_dqm
);
    wire clk_x5, clk_sys, clk_pix, clk_sd, locked;
    pll_p4 pll (.clkin(clk50), .clkout0(clk_x5), .clkout1(clk_sys), .clkout2(clk_pix), .clkout3(clk_sd), .locked(locked));

    wire        rom_rd, rom_rdy, ld_done;
    wire [21:0] rom_a, ld_addr;
    wire [7:0]  rom_do;
    wire [15:0] ld_data;

    pcehero_p4_core core (.clk(clk_sys), .clk_pix(clk_pix), .clk_x5(clk_x5), .clk_sd(clk_sd), .locked(locked), .s2(s2), .led(led), .uart_tx(uart_tx),
                          .gpdi_dp(gpdi_dp), .gpdi_clkp(gpdi_clkp), .rom_rd(rom_rd), .rom_a(rom_a), .rom_do(rom_do), .rom_rdy(rom_rdy),
                          .ld_addr(ld_addr), .ld_data(ld_data), .ld_done(ld_done));

    rom_sdram_wrap rom (.clk_sys(clk_sys), .rom_rd(rom_rd), .rom_a(rom_a), .mask(22'h001FFF), .rom_do(rom_do), .rom_rdy(rom_rdy),
                        .clk(clk_sd), .resetn(locked & s2), .ld_src_addr(ld_addr), .ld_src_data(ld_data), .ld_done(ld_done),
                        .O_sdram_clk(O_sdram_clk), .O_sdram_cke(O_sdram_cke), .O_sdram_cs_n(O_sdram_cs_n), .O_sdram_cas_n(O_sdram_cas_n),
                        .O_sdram_ras_n(O_sdram_ras_n), .O_sdram_wen_n(O_sdram_wen_n), .IO_sdram_dq(IO_sdram_dq), .O_sdram_addr(O_sdram_addr),
                        .O_sdram_ba(O_sdram_ba), .O_sdram_dqm(O_sdram_dqm));
endmodule
