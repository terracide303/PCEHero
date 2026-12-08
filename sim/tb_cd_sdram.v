// tb_cd_sdram.v: the phase 6 core part (as a Verilog netlist written by yosys from the VHDL: pcehero_p6_core.v) with the REAL CD RAM client (rtl/p6/pce_ram_sdram.v), snescore's SDRAM controller and the SDRAM model.
// The HuC6280 runs sim/testrom/make_cd_rom.py --ram-only: maps CD RAM at $4000, writes 255 bytes, reads them back, counts the matches and reports through the core's UART logger. This tests what the
// unit bench (rtl/p6/tb_ram_sdram.v, a CPU model) cannot: the real CPU's wait line (ROM_RDY and the RAM client's ready), the strobes of the real core and the real ready/CPU-enable timing.
// A model of the MCU on the CD link sends the ENABLE message (CD_EN on) first.
`timescale 1ps/1ps
`ifdef ADMA
`define TMO 40000000000   // 40 ms: the sector DMA and the playing
`elsif ADPCM
`define TMO 30000000000   // 30 ms: loading and playing the ADPCM data takes about 10 ms
`else
`define TMO 3000000000
`endif
module tb_cd_sdram;
    reg clk = 0; always #5833 clk = ~clk;                       // 85.714 MHz
    reg half = 0; always @(posedge clk) half <= ~half;
    wire clk_sys = half;                                        // 42.857 MHz
    reg clk_pix = 0; always #17500 clk_pix = ~clk_pix;
    reg reset_n = 0; initial #300000 reset_n = 1;
    wire sd_cs, sd_we, sd_ras, sd_cas, sd_cke, ready; wire [12:0] sd_a; wire [1:0] sd_ba, sd_dqm; wire [15:0] sd_dq;
    wire [19:0] bs_addr; wire [15:0] bs_din, bs_dout; wire [1:0] bs_ds; wire bs_we, bs_req, bs_ack, bs_done;
    // core
    wire [4:0] led; wire uart_tx; wire [23:0] px_rgb; wire px_de, px_hs, px_vs, px_row, px_last; wire [1:0] joy_out;
    wire rom_rd; wire [21:0] rom_a; wire [7:0] rom_do; wire xr_ce, xr_rd, xr_wr, xr_cpu_ce, xr_rdy; wire [17:0] xr_a; wire [7:0] xr_do, xr_di;
    reg cd_strobe = 0, cd_start = 0; reg [7:0] cd_to = 0; wire [7:0] cd_from; wire cd_int, cd_en_mcu;
    wire signed [15:0] cdda_l, cdda_r, adpcm_o, psg_l, psg_r;
    reg [7:0] rom [0:8191]; initial $readmemh("rom.hex", rom);
    assign rom_do = rom[rom_a[12:0]];
    reg rdy_m = 0, rdy_s = 0; always @(posedge clk_sys) begin rdy_m <= ready; rdy_s <= rdy_m; end
    wire hold = ~rdy_s;                                         // the core waits for the SDRAM, as the real top waits for the image
    pcehero_p6_core core (.clk(clk_sys), .clk_pix(clk_pix), .locked(1'b1), .hold(hold), .led(led), .uart_tx(uart_tx), .px_rgb(px_rgb), .px_de(px_de), .px_hs(px_hs), .px_vs(px_vs),
        .px_row(px_row), .px_last(px_last), .joy_out(joy_out), .joy_in(4'hF), .rom_rd(rom_rd), .rom_a(rom_a), .rom_do(rom_do), .rom_rdy(1'b1), .rom_sz(8'h04),
        .cd_en(cd_en_mcu), .xr_ce(xr_ce), .xr_rd(xr_rd), .xr_wr(xr_wr), .xr_a(xr_a), .xr_do(xr_do), .xr_di(xr_di), .xr_cpu_ce(xr_cpu_ce), .xr_rdy(xr_rdy),
        .crt_en(1'b0), .pillar(1'b0), .overscan(1'b0), .border_black(1'b0), .sp64(1'b0), .brm_do_i(8'h00), .brm_mrd_i(8'h00), .brm_dirty_i(1'b0), .cd_strobe(cd_strobe), .cd_start(cd_start), .cd_to(cd_to), .cd_from(cd_from), .cd_int(cd_int), .cd_en_mcu(cd_en_mcu),
        .cdda_l(cdda_l), .cdda_r(cdda_r), .adpcm_o(adpcm_o), .psg_l(psg_l), .psg_r(psg_r));
    wire [22:1] rv_addr_u; wire [15:0] rv_din_u; wire [1:0] rv_ds_u; wire rv_we_u, rv_req_u;
    pce_ram_sdram4 #(.TAGB(5)) ramc (.clk_sys(clk_sys), .rstn(reset_n), .enable(ready), .cpu_ce(xr_cpu_ce), .ext_ce(xr_ce), .ext_rd(xr_rd), .ext_wr(xr_wr), .ext_a({4'b1000, xr_a}), .ext_do(xr_do),
        .ext_di(xr_di), .ram_rdy(xr_rdy), .clk(clk), .bs_addr(bs_addr), .bs_din(bs_din), .bs_ds(bs_ds), .bs_we(bs_we), .bs_req(bs_req), .bs_ack(bs_ack), .bs_dout(bs_dout), .bs_done(bs_done),
        .rv_addr(rv_addr_u), .rv_din(rv_din_u), .rv_ds(rv_ds_u), .rv_we(rv_we_u), .rv_req(rv_req_u), .rv_ack(1'b0), .rv_dout(16'h0));
    sdram_snes #(.FREQ(85_714_000)) ctrl (
        .SDRAM_DQ(sd_dq), .SDRAM_A(sd_a), .SDRAM_DQM(sd_dqm), .SDRAM_BA(sd_ba), .SDRAM_nCS(sd_cs), .SDRAM_nWE(sd_we), .SDRAM_nRAS(sd_ras), .SDRAM_nCAS(sd_cas), .SDRAM_CKE(sd_cke),
        .clk(clk), .mclk(1'b0), .clkref(1'b0), .resetn(reset_n),
        .rom_addr(22'h0), .rom_din(16'h0), .rom_dout(), .rom_done(), .rom_gsu(1'b0), .rom_req(1'b0), .rom_req_ack(), .rom_we(1'b0), .rom_ds(2'b11),
        .wram_addr(17'h0), .wram_din(8'h0), .wram_dout(), .wram_req(1'b0), .wram_req_ack(), .wram_we(1'b0),
        .bsram_addr(bs_addr), .bsram_din(bs_din), .bsram_ds(bs_ds), .bsram_dout(bs_dout), .bsram_req(bs_req), .bsram_req_ack(bs_ack), .bsram_done(bs_done), .bsram_we(bs_we), .bsram_gsu(1'b0),
        .aram_addr(16'h0), .aram_din(8'h0), .aram_dout(), .aram_req(1'b0), .aram_req_ack(), .aram_we(1'b0),
        .vram1_addr(15'h0), .vram1_din(8'h0), .vram1_dout(), .vram1_req(1'b0), .vram1_ack(), .vram1_we(1'b0),
        .vram2_addr(15'h0), .vram2_din(8'h0), .vram2_dout(), .vram2_req(1'b0), .vram2_ack(), .vram2_we(1'b0), .vram_pending(1'b0),
        .rv_addr(22'h0), .rv_din(16'h0), .rv_ds(2'b00), .rv_dout(), .rv_req(1'b0), .rv_req_ack(), .rv_we(1'b0),
        .refreshing(), .total_refresh(), .ready(ready));
    sdram_model #(.BANK_BITS(1)) sdram (.clk(~clk), .cke(sd_cke), .cs_n(sd_cs), .ras_n(sd_ras), .cas_n(sd_cas), .we_n(sd_we), .ba(sd_ba), .addr(sd_a), .dqm(sd_dqm), .dq(sd_dq));

    // MCU: ENABLE (cd_spi command 4, value 1)
    task mbyte(input [7:0] b, input st); begin
        @(posedge clk_sys); cd_to <= b; cd_start <= st; cd_strobe <= 1; @(posedge clk_sys); cd_strobe <= 0; cd_start <= 0; repeat (6) @(posedge clk_sys);
    end endtask
`ifndef ADMA
    initial begin #1000000; mbyte(8'h04, 1); mbyte(8'h01, 0); end
`else
    // MCU for the DMA run (-DADMA): ENABLE, then answer like the drive code: command 08 (READ(6)) = one data sector of $77 bytes, then status good at the end of the data phase
    reg [111:0] w; integer k, m;
    initial begin
        #1000000; mbyte(8'h04, 1); mbyte(8'h01, 0);
        forever begin
            @(posedge cd_int);
            mbyte(8'h00, 1); mbyte(8'h00, 0); mbyte(8'h00, 0);
            for (k = 0; k < 14; k = k + 1) begin w[k*8 +: 8] = cd_from; mbyte(8'h00, 0); end
            if (w[103:96] == 8'h00) begin
                if (w[7:0] == 8'h08) begin
                    mbyte(8'h02, 1); mbyte(8'h02, 0); mbyte(8'h00, 0); mbyte(8'h88, 0);          // DATA, channel 2, header 0x8800, 2048 bytes
                    for (m = 0; m < 2048; m = m + 1) mbyte(`ifdef ADMA0 8'h00 `else 8'h77 `endif, 0);      // -DADMA0: empty sector, the negative control
                end else begin
                    mbyte(8'h01, 1); mbyte(8'h00, 0); mbyte(8'h00, 0); mbyte(8'h00, 0); mbyte(8'h00, 0);   // SET: status good, message good
                end
            end else if (w[103:96] == 8'h02) begin
                mbyte(8'h01, 1); mbyte(8'h00, 0); mbyte(8'h00, 0); mbyte(8'h00, 0); mbyte(8'h00, 0);       // the next sector is wanted, there is none: status good
            end
            #100000;
        end
    end
`endif

    // UART receiver: 8N1, 8 clk_sys per bit; the logger sends '#', then 32 lines "AAAA:DDDD"
    reg [8*9-1:0] lines [0:40]; integer nl = 0, pos = 0, i; reg [7:0] b; reg [8*9-1:0] cur; integer errs = 0; reg done = 0;
    localparam [8*9-1:0] BEEF = "0000:BEEF";
    reg [8*9-1:0] exp [0:31];
    function [7:0] hexd(input integer n); hexd = n < 10 ? 48 + n : 55 + n; endfunction
    initial begin
        exp[0] = "0000:0000"; exp[1] = "0001:0000"; exp[2] = "0002:0000"; exp[3] = "0003:0000"; exp[4] = "0004:0000"; exp[5] = "0005:00FF";
`ifdef ADMA
        exp[0] = "0000:0000"; exp[1] = "0001:0000"; exp[2] = "0002:0008"; exp[3] = "0003:00F8"; exp[5] = "0005:0000";     // ADPCM DMA program (make_cd_rom.py --adpcm-dma): status, message, play bit set, $1800 in the message phase ($F8), ...
`elsif ADPCM
        exp[0] = "0000:0008"; exp[1] = "0001:0001"; exp[5] = "0005:0000";     // ADPCM program (make_cd_rom.py --adpcm): play bit after the start, end flag after the end
`endif
        for (i = 6; i < 32; i = i + 1) begin exp[i] = BEEF; exp[i][8*9-1 -: 8] = 48; exp[i][8*9-9 -: 8] = 48; exp[i][8*9-17 -: 8] = hexd(i / 16); exp[i][8*9-25 -: 8] = hexd(i % 16); end
    end
    // ADPCM observer (used with -DADPCM): changes of the ADPCM output and its largest absolute value
    integer adp_moves = 0, adp_max = 0; reg signed [15:0] adp_last = 0;
    always @(posedge clk_sys) begin
        if (adpcm_o !== adp_last) adp_moves = adp_moves + 1;
        if ((adpcm_o < 0 ? -adpcm_o : adpcm_o) > adp_max) adp_max = (adpcm_o < 0 ? -adpcm_o : adpcm_o);
        adp_last = adpcm_o;
    end
    always begin
        @(negedge uart_tx);
        #(8 * 23334 / 2);
        for (i = 0; i < 8; i = i + 1) begin #(8 * 23334); b[i] = uart_tx; end
        #(8 * 23334);
        if (b == 8'h0A) begin if (pos == 9 && nl <= 40) begin lines[nl] = cur; nl = nl + 1; end pos = 0; end
        else if (b == 8'h23) begin nl = 0; pos = 0; end
        else if (pos < 9) begin cur[8*9-1 - 8*pos -: 8] = b; pos = pos + 1; end
        if (nl == 32 && !done) begin
            done = 1;
            for (i = 0; i < 32; i = i + 1) if (lines[i] !== exp[i]) begin errs = errs + 1; if (errs < 6) $display("FAIL: line %0d = %0s want %0s", i, lines[i], exp[i]); end
            $display("lines: %0s %0s %0s %0s %0s %0s %0s", lines[0], lines[1], lines[2], lines[3], lines[4], lines[5], lines[6]);
`ifdef ADMA
            $display("ADPCM output: %0d changes, largest value %0d", adp_moves, adp_max);
            if (adp_moves < 20 || adp_max < 20000) begin errs = errs + 1; $display("FAIL: ADPCM output too small (a DMA sector of $77 must climb to about 32000; empty RAM gives about 4000)"); end
            $display("CD ADPCM DMA SIM: %0s", errs == 0 ? "PASS" : "FAIL");
`elsif ADPCM
            $display("ADPCM output: %0d changes, largest value %0d", adp_moves, adp_max);
            if (adp_moves < 50 || adp_max < 20000) begin errs = errs + 1; $display("FAIL: ADPCM output too small (data $77 must climb to about 32000; $00 data gives about 4000)"); end
            $display("CD ADPCM NETLIST SIM: %0s", errs == 0 ? "PASS" : "FAIL");
`else
            $display("CD SDRAM CORE SIM: %0s", errs == 0 ? "PASS" : "FAIL");
`endif
            $finish;
        end
    end
    integer n_xw = 0, n_xr = 0, n_rom = 0, n_stall = 0; always @(posedge clk_sys) begin if (xr_ce & xr_wr) n_xw = n_xw + 1; if (xr_ce & xr_rd) n_xr = n_xr + 1; if (rom_rd) n_rom = n_rom + 1; if (!xr_rdy) n_stall = n_stall + 1; end
    reg xseen = 0;
    always @(posedge clk_sys) if (!xseen && reset_n && (^core.core.cpu_a === 1'bx || core.core.vdc0_busy_n === 1'bx)) begin xseen = 1; $display("first X at %0t: cpu_a %h busy_n %b  vdc0 busy %b", $time, core.core.cpu_a, core.core.vdc0_busy_n, core.core.vdc0_busy_n); end
`ifdef TRACE
    always @(posedge clk_sys) if (core.core.cpu_ce && ($time > 300000000)) $display("%0t a=%h wr_n=%b rd_n=%b busy_n=%b xr_rdy=%b", $time, core.core.cpu_a, core.core.cpu_wr_n, core.core.cpu_rd_n, core.core.vdc0_busy_n, xr_rdy);
`endif
    initial begin #`TMO; $display("state: ramc.st %0d xr_ce %b xr_rd %b xr_wr %b xr_rdy %b a=%h cpu_a %h busy_n %b cpu_ce %b reset_s %b", ramc.st, xr_ce, xr_rd, xr_wr, xr_rdy, xr_a, core.core.cpu_a, core.core.vdc0_busy_n, core.core.cpu_ce, core.reset_s); $display("CD SDRAM CORE SIM: FAIL (timeout, lines %0d; ready %b hold %b cd_en %b; xr write clocks %0d read clocks %0d rom reads %0d stall clocks %0d; logged VRAM writes %0d seen_wr %b full %b reset_s %b)", nl, ready, hold, cd_en_mcu, n_xw, n_xr, n_rom, n_stall, core.logcnt, core.seen_wr, core.full, core.reset_s); $finish; end
endmodule
