// 2026-12-07: the RAM client is pce_ram_sdram4 (8 KB block-RAM cache, see rtl/p8/pce_ram_sdram4.v); the text below describes the older pce_ram_sdram3.
// rom_ram_sdram_wrap8.v (phase 8): rom_ram_sdram_wrap.v with the cached two-port RAM client (rtl/p8/pce_ram_sdram3.v: CD RAM on BSRAM, Arcade Card RAM on RV, read cache with prefetch; pce_ram_sdram2.v is the same without the cache); the controller is built with PCEHERO_BSRAM_4MB.
// rom_ram_sdram_wrap.v: rom_sdram_wrap (rtl/p4) plus the CD RAM client (pce_ram_sdram.v) on the BSRAM port of the same controller. The ROM adapter keeps the `rom_*` port.
// SDRAM pins are named as in the working 45F ports (MiniMig/snescore snestang.lpf: O_sdram_*, IO_sdram_dq).
module rom_ram_sdram_wrap8 (
    input  wire        clk_sys,
    input  wire        rom_rd,
    input  wire [21:0] rom_a,
    input  wire [21:0] mask,
    output wire [7:0]  rom_do,
    output wire        rom_rdy,
    // CD RAM (external RAM of the core), sys clock domain
    input  wire        xr_cpu_ce, xr_ce, xr_rd, xr_wr,
    input  wire [21:0] xr_a,
    input  wire [7:0]  xr_do,
    output wire [7:0]  xr_di,
    output wire        xr_rdy,
    input  wire        clk,                 // SDRAM clock domain (85.714 MHz)
    input  wire        resetn,
    output wire [21:0] ld_src_addr,
    input  wire [15:0] ld_src_data,
    output wire        ld_done,
    input  wire        stream_mode, st_loading, st_valid,
    input  wire [7:0]  st_data,
    output wire        st_overflow,
    output wire        O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n,
    inout  wire [15:0] IO_sdram_dq,
    output wire [12:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba, O_sdram_dqm
);
    wire [22:1] sd_addr; wire [15:0] sd_din, sd_dout; wire sd_we, sd_req, sd_ack, sd_done, ready;
    pce_rom_sdram3 #(.LD_WORDS(4096)) adapter (.clk_sys(clk_sys), .rom_rd(rom_rd), .rom_a(rom_a), .mask(mask), .rom_do(rom_do), .rom_rdy(rom_rdy),
        .clk(clk), .sd_addr(sd_addr), .sd_din(sd_din), .sd_we(sd_we), .sd_req(sd_req), .sd_ack(sd_ack), .sd_dout(sd_dout), .sd_done(sd_done),
        .sd_ready(ready), .ld_src_addr(ld_src_addr), .ld_src_data(ld_src_data), .ld_done(ld_done),
        .stream_mode(stream_mode), .st_loading(st_loading), .st_valid(st_valid), .st_data(st_data), .st_overflow(st_overflow));
    // no CD RAM access while an image streams in, or before the SDRAM is up (the CPU is held in reset then anyway)
    reg rdy_m = 0, rdy_s = 0, ld_m = 0, ld_s = 0; always @(posedge clk_sys) begin rdy_m <= ready; rdy_s <= rdy_m; ld_m <= ld_done; ld_s <= ld_m; end
    wire [22:1] rv_addr; wire [15:0] rv_din, rv_dout; wire [1:0] rv_ds; wire rv_we, rv_req, rv_ack;
    wire [19:0] bs_addr; wire [15:0] bs_din, bs_dout; wire [1:0] bs_ds; wire bs_we, bs_req, bs_ack, bs_done;
    pce_ram_sdram4 ramc (.clk_sys(clk_sys), .rstn(resetn), .enable(rdy_s & ld_s), .cpu_ce(xr_cpu_ce), .ext_ce(xr_ce), .ext_rd(xr_rd), .ext_wr(xr_wr), .ext_a(xr_a), .ext_do(xr_do),
        .ext_di(xr_di), .ram_rdy(xr_rdy), .clk(clk), .bs_addr(bs_addr), .bs_din(bs_din), .bs_ds(bs_ds), .bs_we(bs_we), .bs_req(bs_req), .bs_ack(bs_ack), .bs_dout(bs_dout), .bs_done(bs_done),
        .rv_addr(rv_addr), .rv_din(rv_din), .rv_ds(rv_ds), .rv_we(rv_we), .rv_req(rv_req), .rv_ack(rv_ack), .rv_dout(rv_dout));
    sdram_snes #(.FREQ(85_714_000)) ctrl (
        .SDRAM_DQ(IO_sdram_dq), .SDRAM_A(O_sdram_addr), .SDRAM_DQM(O_sdram_dqm), .SDRAM_BA(O_sdram_ba), .SDRAM_nCS(O_sdram_cs_n),
        .SDRAM_nWE(O_sdram_wen_n), .SDRAM_nRAS(O_sdram_ras_n), .SDRAM_nCAS(O_sdram_cas_n), .SDRAM_CKE(O_sdram_cke),
        .clk(clk), .mclk(1'b0), .clkref(1'b0), .resetn(resetn),
        .rom_addr(sd_addr), .rom_din(sd_din), .rom_dout(sd_dout), .rom_done(sd_done), .rom_gsu(1'b0), .rom_req(sd_req), .rom_req_ack(sd_ack), .rom_we(sd_we), .rom_ds(2'b11),
        .wram_addr(17'h0), .wram_din(8'h0), .wram_dout(), .wram_req(1'b0), .wram_req_ack(), .wram_we(1'b0),
        .bsram_addr(bs_addr), .bsram_din(bs_din), .bsram_ds(bs_ds), .bsram_dout(bs_dout), .bsram_req(bs_req), .bsram_req_ack(bs_ack), .bsram_done(bs_done), .bsram_we(bs_we), .bsram_gsu(1'b0),
        .aram_addr(16'h0), .aram_din(8'h0), .aram_dout(), .aram_req(1'b0), .aram_req_ack(), .aram_we(1'b0),
        .vram1_addr(15'h0), .vram1_din(8'h0), .vram1_dout(), .vram1_req(1'b0), .vram1_ack(), .vram1_we(1'b0),
        .vram2_addr(15'h0), .vram2_din(8'h0), .vram2_dout(), .vram2_req(1'b0), .vram2_ack(), .vram2_we(1'b0), .vram_pending(1'b0),
        .rv_addr(rv_addr), .rv_din(rv_din), .rv_ds(rv_ds), .rv_dout(rv_dout), .rv_req(rv_req), .rv_req_ack(rv_ack), .rv_we(rv_we),
        .refreshing(), .total_refresh(), .ready(ready));
    ODDRX1F ddr_sdramclk (.D0(1'b0), .D1(1'b1), .Q(O_sdram_clk), .SCLK(clk), .RST(1'b0));
endmodule
