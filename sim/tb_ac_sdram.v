// tb_ac_sdram.v (phase 8): the core part with the Arcade Card on (a Verilog netlist written by yosys from the VHDL: pcehero_p8_core.v, ARCADE_CARD from sv2v) with the REAL two-port RAM client (rtl/p8/pce_ram_sdram2.v: CD RAM on BSRAM, card RAM on RV), snescore's SDRAM controller and the SDRAM model.
// The HuC6280 runs sim/testrom/make_cd_rom.py --ram-only: maps CD RAM at $4000, writes 255 bytes, reads them back, counts the matches and reports through the core's UART logger. This tests what the
// unit bench (rtl/p6/tb_ram_sdram.v, a CPU model) cannot: the real CPU's wait line (ROM_RDY and the RAM client's ready), the strobes of the real core and the real ready/CPU-enable timing.
// A model of the MCU on the CD link sends the ENABLE message (CD_EN on) first.
`timescale 1ps/1ps
`ifndef TMO
`define TMO 150000000000   // 150 ms
`endif
`ifndef RVW
`define RVW 4
`endif
module tb_ac_sdram;
    reg clk = 0; always #5833 clk = ~clk;                       // 85.714 MHz
    integer acc_ac = 0, acc_cd = 0, stl_ac = 0, stl_cd = 0; reg rdy_q = 1;       // stall statistics (below)
    reg half = 0; always @(posedge clk) half <= ~half;
    wire clk_sys = half;                                        // 42.857 MHz
    reg clk_pix = 0; always #17500 clk_pix = ~clk_pix;
    reg reset_n = 0; initial #300000 reset_n = 1;
    wire sd_cs, sd_we, sd_ras, sd_cas, sd_cke, ready; wire [12:0] sd_a; wire [1:0] sd_ba, sd_dqm; wire [15:0] sd_dq;
    wire [22:1] rv_addr; wire [15:0] rv_din, rv_dout; wire [1:0] rv_ds; wire rv_we, rv_req, rv_ack;
    wire [19:0] bs_addr; wire [15:0] bs_din, bs_dout; wire [1:0] bs_ds; wire bs_we, bs_req, bs_ack, bs_done;
    // core
    wire [4:0] led; wire uart_tx; wire [23:0] px_rgb; wire px_de, px_hs, px_vs, px_row, px_last; wire [1:0] joy_out;
    wire rom_rd; wire [21:0] rom_a; wire [7:0] rom_do; wire xr_ce, xr_rd, xr_wr, xr_cpu_ce, xr_rdy; wire [21:0] xr_a; wire [7:0] xr_do, xr_di;
    reg cd_strobe = 0, cd_start = 0; reg [7:0] cd_to = 0; wire [7:0] cd_from; wire cd_int, cd_en_mcu;
    wire signed [15:0] cdda_l, cdda_r, adpcm_o, psg_l, psg_r;
    reg [7:0] rom [0:8191]; initial $readmemh("rom.hex", rom);
    assign rom_do = rom[rom_a[12:0]];
    reg rdy_m = 0, rdy_s = 0; always @(posedge clk_sys) begin rdy_m <= ready; rdy_s <= rdy_m; end
    wire hold = ~rdy_s;                                         // the core waits for the SDRAM, as the real top waits for the image
    wire [10:0] brm_a, brm_mwa, brm_mra; wire [7:0] brm_di, brm_do, brm_mwd, brm_mrd; wire brm_we, brm_mwe, brm_dirty, brm_dclr;
    pcehero_p8_core core (.clk(clk_sys), .clk_pix(clk_pix), .locked(1'b1), .hold(hold), .led(led), .uart_tx(uart_tx), .px_rgb(px_rgb), .px_de(px_de), .px_hs(px_hs), .px_vs(px_vs),
        .px_row(px_row), .px_last(px_last), .joy_out(joy_out), .joy_in(4'hF), .rom_rd(rom_rd), .rom_a(rom_a), .rom_do(rom_do), .rom_rdy(1'b1), .rom_sz(8'h04),
        .cd_en(cd_en_mcu), .xr_ce(xr_ce), .xr_rd(xr_rd), .xr_wr(xr_wr), .xr_a(xr_a), .xr_do(xr_do), .xr_di(xr_di), .xr_cpu_ce(xr_cpu_ce), .xr_rdy(xr_rdy),
        .crt_en(1'b0), .pillar(1'b0), .overscan(1'b0), .border_black(1'b0), .sp64(1'b0), .cd_strobe(cd_strobe), .cd_start(cd_start), .cd_to(cd_to), .cd_from(cd_from), .cd_int(cd_int), .cd_en_mcu(cd_en_mcu), .ac_menu(1'b0),
        .cdda_l(cdda_l), .cdda_r(cdda_r), .adpcm_o(adpcm_o), .psg_l(psg_l), .psg_r(psg_r),
        .brm_a_o(brm_a), .brm_di_o(brm_di), .brm_we_o(brm_we), `ifdef BRMOFF .brm_do_i(8'h00) `else .brm_do_i(brm_do) `endif, .brm_mwa_o(brm_mwa), .brm_mwd_o(brm_mwd), .brm_mwe_o(brm_mwe), .brm_mra_o(brm_mra), .brm_mrd_i(brm_mrd), .brm_dirty_i(brm_dirty), .brm_dclr_o(brm_dclr));
    pce_brm brm (.clk(clk_sys), .a(brm_a), .di(brm_di), .we(brm_we), .dout(brm_do), .m_wa(brm_mwa), .m_wd(brm_mwd), .m_we(brm_mwe), .m_ra(brm_mra), .m_rd(brm_mrd), .dirty_clr(brm_dclr), .dirty(brm_dirty));
    `ifdef CACHE4
    pce_ram_sdram4 #(.RV_WAIT(`RVW)) ramc (
`elsif CACHE
    pce_ram_sdram3 #(.RV_WAIT(`RVW)) ramc (
`else
    pce_ram_sdram2 #(.RV_WAIT(`RVW)) ramc (
`endif.clk_sys(clk_sys), .rstn(reset_n), .enable(ready), .cpu_ce(xr_cpu_ce), .ext_ce(xr_ce), .ext_rd(xr_rd), .ext_wr(xr_wr), .ext_a(xr_a), .ext_do(xr_do),
        .ext_di(xr_di), .ram_rdy(xr_rdy), .clk(clk), .bs_addr(bs_addr), .bs_din(bs_din), .bs_ds(bs_ds), .bs_we(bs_we), .bs_req(bs_req), .bs_ack(bs_ack), .bs_dout(bs_dout), .bs_done(bs_done),
        .rv_addr(rv_addr), .rv_din(rv_din), .rv_ds(rv_ds), .rv_we(rv_we), .rv_req(rv_req), .rv_ack(rv_ack), .rv_dout(rv_dout));
    sdram_snes #(.FREQ(85_714_000)) ctrl (
        .SDRAM_DQ(sd_dq), .SDRAM_A(sd_a), .SDRAM_DQM(sd_dqm), .SDRAM_BA(sd_ba), .SDRAM_nCS(sd_cs), .SDRAM_nWE(sd_we), .SDRAM_nRAS(sd_ras), .SDRAM_nCAS(sd_cas), .SDRAM_CKE(sd_cke),
        .clk(clk), .mclk(1'b0), .clkref(1'b0), .resetn(reset_n),
        .rom_addr(22'h0), .rom_din(16'h0), .rom_dout(), .rom_done(), .rom_gsu(1'b0), .rom_req(1'b0), .rom_req_ack(), .rom_we(1'b0), .rom_ds(2'b11),
        .wram_addr(17'h0), .wram_din(8'h0), .wram_dout(), .wram_req(1'b0), .wram_req_ack(), .wram_we(1'b0),
        .bsram_addr(bs_addr), .bsram_din(bs_din), .bsram_ds(bs_ds), .bsram_dout(bs_dout), .bsram_req(bs_req), .bsram_req_ack(bs_ack), .bsram_done(bs_done), .bsram_we(bs_we), .bsram_gsu(1'b0),
        .aram_addr(16'h0), .aram_din(8'h0), .aram_dout(), .aram_req(1'b0), .aram_req_ack(), .aram_we(1'b0),
        .vram1_addr(15'h0), .vram1_din(8'h0), .vram1_dout(), .vram1_req(1'b0), .vram1_ack(), .vram1_we(1'b0),
        .vram2_addr(15'h0), .vram2_din(8'h0), .vram2_dout(), .vram2_req(1'b0), .vram2_ack(), .vram2_we(1'b0), .vram_pending(1'b0),
        .rv_addr(rv_addr), .rv_din(rv_din), .rv_ds(rv_ds), .rv_dout(rv_dout), .rv_req(rv_req), .rv_req_ack(rv_ack), .rv_we(rv_we),
        .refreshing(), .total_refresh(), .ready(ready));
    sdram_model #(.BANK_BITS(1)) sdram (.clk(~clk), .cke(sd_cke), .cs_n(sd_cs), .ras_n(sd_ras), .cas_n(sd_cas), .we_n(sd_we), .ba(sd_ba), .addr(sd_a), .dqm(sd_dqm), .dq(sd_dq));

    // MCU: ENABLE (cd_spi command 4, value 1)
    task mbyte(input [7:0] b, input st); begin
        @(posedge clk_sys); cd_to <= b; cd_start <= st; cd_strobe <= 1; @(posedge clk_sys); cd_strobe <= 0; cd_start <= 0; repeat (6) @(posedge clk_sys);
    end endtask
`ifdef NOAC
    initial begin #1000000; mbyte(8'h04, 1); mbyte(8'h01, 0); end       // ENABLE: CD on, card off
`else
    initial begin #1000000; mbyte(8'h04, 1); mbyte(8'h03, 0); end       // ENABLE: CD on (bit 0) and Arcade Card on (bit 1)
`endif

    // UART receiver: 8N1, 8 clk_sys per bit; the logger sends '#', then 32 lines "AAAA:DDDD"
    reg [8*9-1:0] lines [0:40]; integer nl = 0, pos = 0, i; reg [7:0] b; reg [8*9-1:0] cur; integer errs = 0; reg done = 0;
    localparam [8*9-1:0] BEEF = "0000:BEEF";
    reg [8*9-1:0] exp [0:31];
    function [7:0] hexd(input integer n); hexd = n < 10 ? 48 + n : 55 + n; endfunction
    initial begin
`ifdef BRM
        exp[0] = "0000:00FF"; exp[1] = "0001:00FF"; exp[2] = "0002:00FF";
`elsif EXEC
        exp[0] = "0000:00AA";
`elsif NOAC
        exp[0] = "0000:0000"; exp[1] = "0001:0001"; exp[2] = "0002:0000"; exp[3] = "0003:00FF"; exp[4] = "0004:00FF"; exp[5] = "0005:0078"; exp[6] = "0006:0000"; exp[7] = "0007:FFFF"; exp[8] = "0008:FFFF"; exp[9] = "0009:FFFF"; exp[10] = "000A:FFFF"; exp[11] = "000B:0000"; exp[12] = "000C:0000"; exp[13] = "000D:0000";   // card off (shift unit and ports read the empty bus $FF): id byte FF, no real matches (the one match in word 1 is X = $5A, where X xor $A5 = $FF = the empty bus), the window page $40 is a ROM mirror (first ROM byte $78), CD RAM still fine
`else
        exp[0] = "0000:00FF"; exp[1] = "0001:00FF"; exp[2] = "0002:0010"; exp[3] = "0003:00FF"; exp[4] = "0004:0051"; exp[5] = "0005:0005"; exp[6] = "0006:00FF"; exp[7] = "0007:6780"; exp[8] = "0008:2345"; exp[9] = "0009:7802"; exp[10] = "000A:3456"; exp[11] = "000B:0010"; exp[12] = "000C:0010"; exp[13] = "000D:0010";   // make_ac_rom.py
`endif
`ifdef BRM
        for (i = 3; i < 32; i = i + 1) begin exp[i] = BEEF; exp[i][8*9-1 -: 8] = 48; exp[i][8*9-9 -: 8] = 48; exp[i][8*9-17 -: 8] = hexd(i / 16); exp[i][8*9-25 -: 8] = hexd(i % 16); end
`elsif EXEC
        for (i = 1; i < 32; i = i + 1) begin exp[i] = "0000:0000"; exp[i][8*9-17 -: 8] = hexd(i / 16); exp[i][8*9-25 -: 8] = hexd(i % 16); end
`else
        for (i = 14; i < 32; i = i + 1) begin exp[i] = BEEF; exp[i][8*9-1 -: 8] = 48; exp[i][8*9-9 -: 8] = 48; exp[i][8*9-17 -: 8] = hexd(i / 16); exp[i][8*9-25 -: 8] = hexd(i % 16); end
`endif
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
`ifdef BRM
            // the MCU's copy of the memory must hold what the core wrote (cd_spi reads this copy)
            for (i = 0; i < 255; i = i + 1) begin
                if (brm.mem_mcu[i] !== ((i ^ 8'h5C) & 8'hFF)) begin errs = errs + 1; if (errs < 6) $display("FAIL: MCU copy A[%0d] = %h", i, brm.mem_mcu[i]); end
                if (brm.mem_mcu[16'h700 + i] !== ((i ^ 8'hA3) & 8'hFF)) begin errs = errs + 1; if (errs < 6) $display("FAIL: MCU copy B[%0d] = %h", i, brm.mem_mcu[16'h700 + i]); end
            end
            if (!brm_dirty) begin errs = errs + 1; $display("FAIL: dirty flag not set after the core's writes"); end
            $display("backup memory: MCU copy checked, dirty = %b", brm_dirty);
`endif
            $display("stall: card RAM %0d accesses, %0d clk_sys waiting (%0d per access); CD RAM %0d accesses, %0d waiting (%0d per access)", acc_ac, stl_ac, acc_ac ? stl_ac / acc_ac : 0, acc_cd, stl_cd, acc_cd ? stl_cd / acc_cd : 0);
            $display("finished at %0t ns", $time / 1000);
            $display("CD AC SDRAM CORE SIM: %0s", errs == 0 ? "PASS" : "FAIL");
            $finish;
        end
    end
    integer n_xw = 0, n_xr = 0, n_rom = 0, n_stall = 0; always @(posedge clk_sys) begin if (xr_ce & xr_wr) n_xw = n_xw + 1; if (xr_ce & xr_rd) n_xr = n_xr + 1; if (rom_rd) n_rom = n_rom + 1; if (!xr_rdy) n_stall = n_stall + 1; end
    // stall statistics per region: accesses (falling edges of the RAM client's ready) and clk_sys clocks spent waiting, card RAM (xr_a[21] = 0) and CD RAM (1)
   
    always @(posedge clk_sys) begin
        rdy_q <= xr_rdy;
        if (rdy_q && !xr_rdy) begin if (xr_a[21]) acc_cd = acc_cd + 1; else acc_ac = acc_ac + 1; end
        if (!xr_rdy) begin if (xr_a[21]) stl_cd = stl_cd + 1; else stl_ac = stl_ac + 1; end
    end
    // ring of the last RAM accesses (printed when the first X appears)
    reg [21:0] lg_a [0:7]; reg [7:0] lg_d [0:7]; reg [7:0] lg_w; integer lg_n = 0, lg_i;
    always @(posedge clk_sys) if (xr_cpu_ce && xr_ce) begin lg_a[lg_n & 7] = xr_a; lg_d[lg_n & 7] = xr_wr ? xr_do : xr_di; lg_w[lg_n & 7] = xr_wr; lg_n = lg_n + 1; end
    reg xseen = 0;
    always @(posedge clk_sys) if (!xseen && reset_n && (^core.core.cpu_a === 1'bx || core.core.vdc0_busy_n === 1'bx)) begin xseen = 1; $display("first X at %0t: cpu_a %h busy_n %b  vdc0 busy %b", $time, core.core.cpu_a, core.core.vdc0_busy_n, core.core.vdc0_busy_n); for (lg_i = 0; lg_i < 8; lg_i = lg_i + 1) $display("  access %0d: %s %h data %h", lg_n - 8 + lg_i, lg_w[(lg_n - 8 + lg_i) & 7] ? "WR" : "RD", lg_a[(lg_n - 8 + lg_i) & 7], lg_d[(lg_n - 8 + lg_i) & 7]); end
`ifdef PCTRACE
    always #500000000 $display("%0t cpu_a %h", $time, core.core.cpu_a);        // PCTRACE: where is the CPU every 0.5 ms
`endif
`ifdef TRACE
    always @(posedge clk_sys) if (core.core.cpu_ce && ($time > 300000000)) $display("%0t a=%h wr_n=%b rd_n=%b busy_n=%b xr_rdy=%b", $time, core.core.cpu_a, core.core.cpu_wr_n, core.core.cpu_rd_n, core.core.vdc0_busy_n, xr_rdy);
`endif
    initial begin #`TMO; $display("state: ramc.st %0d xr_ce %b xr_rd %b xr_wr %b xr_rdy %b a=%h cpu_a %h busy_n %b cpu_ce %b reset_s %b", ramc.st, xr_ce, xr_rd, xr_wr, xr_rdy, xr_a, core.core.cpu_a, core.core.vdc0_busy_n, core.core.cpu_ce, core.reset_s); $display("CD AC SDRAM CORE SIM: FAIL (timeout, lines %0d; ready %b hold %b cd_en %b; xr write clocks %0d read clocks %0d rom reads %0d stall clocks %0d; logged VRAM writes %0d seen_wr %b full %b reset_s %b)", nl, ready, hold, cd_en_mcu, n_xw, n_xr, n_rom, n_stall, core.logcnt, core.seen_wr, core.full, core.reset_s); $finish; end
endmodule
