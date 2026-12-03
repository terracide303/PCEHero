// tb_rom_sdram3.v: pce_rom_sdram3 + snescore's controller (sdram_cl2_3ch.v) + the SDRAM model, driven by a model of the HuC6280's ROM reads that replays a real
// trace (rom_trace.txt: clock number and byte address of every ROM read the core made while running the test picture). The CPU model
// follows HUC6280.vhd: a clock enable every 6 clk_sys cycles, held back while the ROM says "not ready" (WAIT_N); rom_rd (PRE_RD) is
// raised right after a clock enable for the cycle that needs the byte. Every byte is compared with the ROM image.
`timescale 1ps/1ps
module tb_rom_sdram3 #(parameter NREAD = 40000);
    reg clk = 0; always #5833 clk = ~clk;                    // 85.714 MHz
    reg half = 0; always @(posedge clk) half <= ~half;
    wire clk_sys = half;                                      // 42.857 MHz, phase-locked
    reg reset_n = 0; initial #300000 reset_n = 1;
`ifdef STREAM
    localparam STREAM_MODE = 1'b1;
`else
    localparam STREAM_MODE = 1'b0;
`endif
    // stream loader test: the image comes byte by byte, one byte every STREAM_GAP system clocks (the SD card in 4-bit mode at half the system clock gives one every 4)
    reg st_loading = 0, st_valid = 0; reg [7:0] st_data = 0; wire st_ovf; integer sb = 0, gapc = 0; localparam STREAM_GAP = 4;
    wire sd_cs, sd_we, sd_ras, sd_cas, sd_cke; wire [12:0] sd_a; wire [1:0] sd_ba, sd_dqm; wire [15:0] sd_dq;
    reg rom_rd = 0; reg [21:0] rom_a = 0; wire [7:0] rom_do; wire rom_rdy;
    wire [22:1] sd_addr; wire sd_req, sd_ack, sd_done, ready, ld_we, ld_done; wire [15:0] sd_dout, sd_din; wire [21:0] ld_src_addr;
    reg [15:0] img [0:4095]; initial $readmemh("testpic_words.hex", img);
    reg [15:0] ld_src_data; always @(posedge clk) ld_src_data <= img[ld_src_addr[11:0]];
    pce_rom_sdram3 dut (.clk_sys(clk_sys), .rom_rd(rom_rd), .rom_a(rom_a), .mask(22'h1FFF), .rom_do(rom_do), .rom_rdy(rom_rdy),
                        .clk(clk), .sd_addr(sd_addr), .sd_din(sd_din), .sd_we(ld_we), .sd_req(sd_req), .sd_ack(sd_ack), .sd_dout(sd_dout), .sd_done(sd_done),
                        .sd_ready(ready), .ld_src_addr(ld_src_addr), .ld_src_data(ld_src_data), .ld_done(ld_done),
                        .stream_mode(STREAM_MODE), .st_loading(st_loading), .st_valid(st_valid), .st_data(st_data), .st_overflow(st_ovf));
    wire unused_o;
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
    wire sdclk = ~clk;   // the SDRAM clock pin is the controller clock inverted (as MiniMig and snescore do on the Icepi Zero XL)
    sdram_model #(.BANK_BITS(0)) sdram (.clk(sdclk), .cke(sd_cke), .cs_n(sd_cs), .ras_n(sd_ras), .cas_n(sd_cas),
        .we_n(sd_we), .ba(sd_ba), .addr(sd_a), .dqm(sd_dqm), .dq(sd_dq));

    reg [7:0] rom [0:8191]; initial $readmemh("testpic_bytes.hex", rom);
    always @(posedge clk_sys) begin                                      // the stream driver (only used with -DSTREAM)
        st_valid <= 1'b0;
        if (reset_n && ready && STREAM_MODE && sb < 8192) begin
            st_loading <= 1'b1;
            if (gapc == STREAM_GAP - 1) begin gapc <= 0; st_valid <= 1'b1; st_data <= rom[sb]; sb <= sb + 1; end else gapc <= gapc + 1;
        end else if (sb >= 8192 && st_loading && !st_valid) st_loading <= 1'b0;
    end
    integer fd, rc, n_read = 0, cyc = 0, cnt = 0, stalls = 0, bad = 0, ces = 0, hits_nowait = 0;
    integer t_next, a_next, c_next, t_first, t_prev, g; reg have_next = 0; reg [7:0] exp_b; reg active = 0;
    initial begin
        fd = $fopen("rom_trace.txt", "r");
        rc = $fscanf(fd, "%d %d\n", t_first, a_next); t_prev = t_first; c_next = 2; have_next = (rc == 2);
    end
    wire wait_n = rom_rdy;
    reg ld_done_m = 0, ld_done_s = 0; always @(posedge clk_sys) begin ld_done_m <= ld_done; ld_done_s <= ld_done_m; end
    always @(posedge clk_sys) begin
        if (!reset_n || !ready || !ld_done_s) begin cnt <= 0; end
        else if (cnt == 5) begin
            if (wait_n) begin                                   // clock enable
                cnt <= 0; ces = ces + 1; cyc = cyc + 1;
                if (active) begin                               // the read of this cycle completes now
                    if (rom_do !== exp_b) begin bad = bad + 1; if (bad < 10) $display("MISMATCH read %0d addr %h got %h exp %h", n_read, rom_a, rom_do, exp_b); end
                    n_read = n_read + 1; active <= 0; rom_rd <= 0;
                end
                if (have_next && c_next == cyc + 1) begin       // the next cycle is a ROM read: raise rom_rd right after this enable
                    rom_rd <= 1; rom_a <= a_next[21:0]; exp_b <= rom[a_next[12:0]]; active <= 1;
                    rc = $fscanf(fd, "%d %d\n", t_next, a_next);
                    if (rc != 2 || n_read + 1 >= NREAD) have_next = 0;
                    else begin g = (t_next - t_prev + 3) / 6; if (g < 1) g = 1; t_prev = t_next; c_next = cyc + 1 + g; end
                end
            end else stalls = stalls + 1;                        // WAIT_N low at the enable point
        end else cnt <= cnt + 1;
        if (!have_next && !active && ces > 10) begin
            $display("reads %0d  mismatches %0d  clock enables %0d  stall clocks %0d  (ideal enables %0d, effective CPU speed %0d%%)", n_read, bad, ces, stalls, ces, (ces * 100) / (ces + stalls / 6));
            if (bad == 0 && n_read > 1000) $display("ROM SDRAM3: PASS"); else $display("ROM SDRAM3: FAIL"); $display("model timing violations: %0d  stream overflows: %b", sdram.violations, st_ovf);
            $finish;
        end
    end
    initial begin #400000000000 $display("TIMEOUT at read %0d", n_read); $finish; end
endmodule
