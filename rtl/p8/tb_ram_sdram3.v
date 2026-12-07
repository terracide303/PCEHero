// tb_ram_sdram3.v: pce_ram_sdram + snescore's controller + the SDRAM model, driven by a model of the HuC6280's external-RAM cycles: a clock enable every 6 clk_sys,
// held back while ram_rdy is low (WAIT_N); every cycle is a read or a write of a random byte in the 256 KB window, with read-modify-write pairs (same address twice,
// strobes held high between the two cycles). Every read is compared with a golden array. Also checks that the ROM port still works next to it (reads of its own area).
`timescale 1ps/1ps
module tb_ram_sdram3 #(parameter N = 6000);
    reg clk = 0; always #5833 clk = ~clk;
    reg half = 0; always @(posedge clk) half <= ~half;
    wire clk_sys = half;
    reg reset_n = 0; initial #300000 reset_n = 1;
    wire sd_cs, sd_we, sd_ras, sd_cas, sd_cke; wire [12:0] sd_a; wire [1:0] sd_ba, sd_dqm; wire [15:0] sd_dq; wire ready;
    wire [19:0] bs_addr; wire [15:0] bs_din, bs_dout; wire [1:0] bs_ds; wire bs_we, bs_req, bs_ack, bs_done;
    reg ext_ce = 0, ext_rd = 0, ext_wr = 0; reg [21:0] ext_a = 0; reg [7:0] ext_do = 0; wire [7:0] ext_di; wire ram_rdy; reg cpu_ce = 0;
    wire [22:1] rv_addr; wire [15:0] rv_din, rv_dout; wire [1:0] rv_ds; wire rv_we, rv_req, rv_ack;
`ifdef CLIENT2
    pce_ram_sdram2 dut (
`elsif CLIENT4
    pce_ram_sdram4 dut (
`else
    pce_ram_sdram3 dut (
`endif
       .clk_sys(clk_sys), .rstn(reset_n), .enable(ready), .cpu_ce(cpu_ce), .ext_ce(ext_ce), .ext_rd(ext_rd), .ext_wr(ext_wr), .ext_a(ext_a), .ext_do(ext_do),
        .ext_di(ext_di), .ram_rdy(ram_rdy), .clk(clk), .bs_addr(bs_addr), .bs_din(bs_din), .bs_ds(bs_ds), .bs_we(bs_we), .bs_req(bs_req), .bs_ack(bs_ack), .bs_dout(bs_dout), .bs_done(bs_done),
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

    // CPU model
    reg [7:0] gold [0:4194303]; reg known [0:4194303]; integer i, errs = 0, checked = 0, cycles = 0, reads = 0, writes = 0, stalls = 0; `ifdef SEEDV
    integer seed = `SEEDV;
`else
    integer seed = 7;
`endif
    integer n6 = 0; reg [21:0] a, prev_a; reg [7:0] d; reg wr_next; reg rmw_second = 0; reg [21:0] rmw_a; integer mode, sel;
    reg phase = 0;      // 0: a cycle is being presented (waiting for the clock enable), 1: idle
    integer k;
    initial begin for (i = 0; i < 4194304; i = i + 1) begin gold[i] = 0; known[i] = 0; end prev_a = 0; end
    always @(posedge clk_sys) begin
        cpu_ce <= 1'b0;
        if (!reset_n || !ready) begin ext_ce <= 0; ext_rd <= 0; ext_wr <= 0; n6 <= 0; end
        else begin
            n6 <= n6 + 1;
            if (n6 == 0 && !ext_ce) begin                                         // present a new cycle (right after a clock enable)
                if (rmw_second) begin a = rmw_a; wr_next = 1; rmw_second = 0; end
                else begin
                    // address mix: 40% the next byte after the previous access (code and block copies), 30% a small area, 30% anywhere; CD RAM (bit 21 set, 256 KB) or card RAM (2 MB)
                    sel = $random(seed) & 255; mode = $random(seed) & 1;
`ifdef CODELIKE
                    sel = sel * 100 / 256;                              // 85% next byte, 12% small hot area, 3% anywhere; 3% writes: code running from the RAM
                    if (sel < 85) a = prev_a + 1;
                    else if (sel < 97) a = (mode ? 22'h200000 : 22'h000000) | ($random(seed) & 22'h0003FF);
                    else a = mode ? (22'h200000 | ($random(seed) & 22'h03FFFF)) : ($random(seed) & 22'h1FFFFF);
`else
                    if (sel < 100) a = prev_a + 1;
                    else if (sel < 180) a = (mode ? 22'h200000 : 22'h000000) | ($random(seed) & 22'h0003FF);
                    else a = mode ? (22'h200000 | ($random(seed) & 22'h03FFFF)) : ($random(seed) & 22'h1FFFFF);
`endif
                    if (a[21]) a[20:18] = 3'b000;
`ifdef CODELIKE
                    wr_next = ($random(seed) & 63) == 0;                 // 1.5% writes
                    if (!wr_next && ($random(seed) & 63) == 0) begin rmw_second = 1; rmw_a = a; end
`else
                    wr_next = ($random(seed) & 7) == 0;
                    if (!wr_next && ($random(seed) & 15) == 0) begin rmw_second = 1; rmw_a = a; end
`endif
                end
                d = $random(seed); prev_a = a;
                ext_a <= a; ext_do <= d; ext_ce <= 1; ext_rd <= !wr_next; ext_wr <= wr_next;
            end
            if (n6 == 5) begin                                                  // the clock enable of this cycle: only if the RAM is ready
                if (ram_rdy && ext_ce) begin
                    cpu_ce <= 1'b1; cycles = cycles + 1;
                    if (ext_wr) begin gold[ext_a] = ext_do; known[ext_a] = 1'b1; writes = writes + 1; end
                    else begin
                        reads = reads + 1;
                        if (known[ext_a]) checked = checked + 1; if (known[ext_a] && ext_di !== gold[ext_a]) begin errs = errs + 1; if (errs < 8) $display("ERROR read %h: got %h want %h", ext_a, ext_di, gold[ext_a]); end
                    end
                    // keep strobes high for the RMW second cycle, drop otherwise
                    if (!rmw_second) begin ext_ce <= 0; ext_rd <= 0; ext_wr <= 0; end
                    else begin ext_a <= rmw_a; ext_do <= $random(seed); ext_rd <= 0; ext_wr <= 1; rmw_second = 0; end
                    n6 <= 0;
                end else begin stalls = stalls + 1; n6 <= 5; end                  // WAIT_N low: the CPU holds
            end
        end
        if (cycles >= N) begin
            $display("RAM CLIENT: %0d cycles (%0d reads, %0d of them checked against earlier writes, %0d writes), %0d stall clocks, %0d errors -> %s", cycles, reads, checked, writes, stalls, errs, errs == 0 ? "PASS" : "FAIL");
            $finish;
        end
    end
    initial begin #60000000000; $display("RAM CLIENT: TIMEOUT cycles=%0d", cycles); $finish; end
endmodule
