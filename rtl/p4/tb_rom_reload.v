// tb_rom_reload.v (2026-12-06): TWO images, one after the other through the same stream loader (a second game loaded after the first). After image A the CPU model reads the start and the end of
// the image (fills the adapter's cache), then image B (different bytes) is streamed in; the same addresses must now give B's bytes, not A's stale cached ones (the owner's garbled, hanging game).
// Original header: pce_rom_sdram3 + snescore's controller + the SDRAM model with a BIG image streamed in through the byte stream loader (the path the SD card takes), then read back:
// 20,000 random addresses over the whole image and a sequential run, each byte compared with the pattern. Image size from -DBYTES=n (default 2,621,440 = 2.5 MB, Street Fighter II's size).
// The CPU model holds its read until rom_rdy, like HUC6280's WAIT_N.
`timescale 1ps/1ps
module tb_rom_reload;
`ifndef BYTES
    `define BYTES 65536
`endif
    localparam BYTES = `BYTES;
    reg clk = 0; always #5833 clk = ~clk;
    reg half = 0; always @(posedge clk) half <= ~half;
    wire clk_sys = half;
    reg reset_n = 0; initial #300000 reset_n = 1;
    wire sd_cs, sd_we, sd_ras, sd_cas, sd_cke; wire [12:0] sd_a; wire [1:0] sd_ba, sd_dqm; wire [15:0] sd_dq;
    reg rom_rd = 0; reg [21:0] rom_a = 0; wire [7:0] rom_do; wire rom_rdy;
    wire [22:1] sd_addr; wire sd_req, sd_ack, sd_done, ready, ld_we, ld_done; wire [15:0] sd_dout, sd_din; wire [21:0] ld_src_addr;
    reg st_loading = 0, st_valid = 0; reg [7:0] st_data = 0; wire st_ovf;
    reg [1:0] img = 0;
    function [7:0] pat(input [21:0] a, input [1:0] im); pat = a[7:0] ^ (a[15:8] * 5) ^ (a[21:16] * 29) ^ 8'h3C ^ (im * 8'h6B); endfunction
    // mask: next power of two minus one, as the top computes it
    wire [23:0] sz1 = BYTES - 1; wire [23:0] sz2 = sz1 | (sz1 >> 1); wire [23:0] sz3 = sz2 | (sz2 >> 2); wire [23:0] sz4 = sz3 | (sz3 >> 4);
    wire [23:0] sz5 = sz4 | (sz4 >> 8); wire [23:0] mask24 = sz5 | (sz5 >> 16);
    pce_rom_sdram3 dut (.clk_sys(clk_sys), .rom_rd(rom_rd), .rom_a(rom_a), .mask(mask24[21:0]), .rom_do(rom_do), .rom_rdy(rom_rdy),
                        .clk(clk), .sd_addr(sd_addr), .sd_din(sd_din), .sd_we(ld_we), .sd_req(sd_req), .sd_ack(sd_ack), .sd_dout(sd_dout), .sd_done(sd_done),
                        .sd_ready(ready), .ld_src_addr(ld_src_addr), .ld_src_data(16'h0), .ld_done(ld_done),
                        .stream_mode(1'b1), .st_loading(st_loading), .st_valid(st_valid), .st_data(st_data), .st_overflow(st_ovf));
    sdram_snes #(.FREQ(85_714_000)) ctrl (
        .SDRAM_DQ(sd_dq), .SDRAM_A(sd_a), .SDRAM_DQM(sd_dqm), .SDRAM_BA(sd_ba), .SDRAM_nCS(sd_cs), .SDRAM_nWE(sd_we), .SDRAM_nRAS(sd_ras), .SDRAM_nCAS(sd_cas), .SDRAM_CKE(sd_cke),
        .clk(clk), .mclk(1'b0), .clkref(1'b0), .resetn(reset_n),
        .rom_addr(sd_addr), .rom_din(sd_din), .rom_dout(sd_dout), .rom_done(sd_done), .rom_gsu(1'b0), .rom_req(sd_req), .rom_req_ack(sd_ack), .rom_we(ld_we), .rom_ds(2'b11),
        .wram_addr(17'h0), .wram_din(8'h0), .wram_dout(), .wram_req(1'b0), .wram_req_ack(), .wram_we(1'b0),
        .bsram_addr(20'h0), .bsram_din(16'h0), .bsram_ds(2'b11), .bsram_dout(), .bsram_req(1'b0), .bsram_req_ack(), .bsram_done(), .bsram_we(1'b0), .bsram_gsu(1'b0),
        .aram_addr(16'h0), .aram_din(8'h0), .aram_dout(), .aram_req(1'b0), .aram_req_ack(), .aram_we(1'b0),
        .vram1_addr(15'h0), .vram1_din(8'h0), .vram1_dout(), .vram1_req(1'b0), .vram1_ack(), .vram1_we(1'b0),
        .vram2_addr(15'h0), .vram2_din(8'h0), .vram2_dout(), .vram2_req(1'b0), .vram2_ack(), .vram2_we(1'b0), .vram_pending(1'b0),
        .rv_addr(22'h0), .rv_din(16'h0), .rv_ds(2'b00), .rv_dout(), .rv_req(1'b0), .rv_req_ack(), .rv_we(1'b0),
        .refreshing(), .total_refresh(), .ready(ready));
    sdram_model #(.BANK_BITS(0)) sdram (.clk(~clk), .cke(sd_cke), .cs_n(sd_cs), .ras_n(sd_ras), .cas_n(sd_cas), .we_n(sd_we), .ba(sd_ba), .addr(sd_a), .dqm(sd_dqm), .dq(sd_dq));

    integer n = 0, errs = 0, k, tout; reg [7:0] got;
    task stream(input [1:0] im); integer i; begin
        st_loading <= 1'b1;
        for (i = 0; i < BYTES; i = i + 1) begin repeat (3) @(posedge clk_sys); st_data <= pat(i, im); st_valid <= 1'b1; @(posedge clk_sys); st_valid <= 1'b0; end
        @(posedge clk_sys); st_loading <= 1'b0;
    end endtask
    task rd(input [21:0] addr); begin
        @(posedge clk_sys); rom_a <= addr; rom_rd <= 1; @(posedge clk_sys);
        tout = 0; while (!rom_rdy && tout < 2000) begin @(posedge clk_sys); tout = tout + 1; end
        got = rom_do;
        if (tout >= 2000) begin errs = errs + 1; $display("FAIL: timeout at %h", addr); end
        else if (got !== pat(addr, img)) begin errs = errs + 1; if (errs < 6) $display("FAIL: image %0d, %h = %h want %h", img, addr, got, pat(addr, img)); end
        rom_rd <= 0; n = n + 1;
    end endtask
    task read_ends; begin
        for (k = 0; k < 512; k = k + 1) rd(k);                                       // the start (the reset code of a real game is at the END of the first bank: both ends are read)
        for (k = 0; k < 512; k = k + 1) rd(BYTES - 512 + k);                         // the end
        for (k = 0; k < 256; k = k + 1) rd(8192 - 256 + k);                          // the end of the first 8 KB bank (where a HuCard's reset vector sits)
    end endtask
    initial begin
        wait (reset_n && ready);
        repeat (20) @(posedge clk_sys);
        img = 0; stream(0); repeat (200) @(posedge clk_sys); wait (ld_done && !st_loading); repeat (50) @(posedge clk_sys);
        read_ends;                                                                   // image A: fills the cache
        read_ends;
        img = 1; stream(1); repeat (200) @(posedge clk_sys); wait (ld_done && !st_loading); repeat (50) @(posedge clk_sys);
        read_ends;                                                                   // image B: must read B's bytes
        $display("ROM RELOAD: 2 images of %0d bytes, %0d reads, %0d errors (overflow flag %b) -> %s", BYTES, n, errs, st_ovf, (errs == 0 && !st_ovf) ? "PASS" : "FAIL");
        $finish;
    end
    initial begin #40000000000000; $display("ROM RELOAD: TIMEOUT"); $finish; end
endmodule
