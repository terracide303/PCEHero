// tb_rom_sdram.v: pce_rom_sdram + Harbaum's controller + the SDRAM model, driven by a model of the HuC6280's ROM reads that replays a real
// trace (rom_trace.txt: clock number and byte address of every ROM read the core made while running the test picture). The CPU model
// follows HUC6280.vhd: a clock enable every 6 clk_sys cycles, held back while the ROM says "not ready" (WAIT_N); rom_rd (PRE_RD) is
// raised right after a clock enable for the cycle that needs the byte. Every byte is compared with the ROM image.
`timescale 1ps/1ps
module tb_rom_sdram #(parameter NREAD = 40000);
    reg clk = 0; always #5833 clk = ~clk;                    // 85.714 MHz
    reg half = 0; always @(posedge clk) half <= ~half;
    wire clk_sys = half;                                      // 42.857 MHz, phase-locked
    reg reset_n = 0; initial #300000 reset_n = 1;
    wire sync, cs, we, refresh; wire [21:0] addr; wire [15:0] din, dout; wire [1:0] ds; wire ready;
    wire sd_cs, sd_we, sd_ras, sd_cas; wire [12:0] sd_a; wire [1:0] sd_ba, sd_dqm; wire [15:0] sd_dq;
    reg rom_rd = 0; reg [21:0] rom_a = 0; wire [7:0] rom_do; wire rom_rdy;
    pce_rom_sdram dut (.clk_sys(clk_sys), .rom_rd(rom_rd), .rom_a(rom_a), .mask(22'h1FFF), .rom_do(rom_do), .rom_rdy(rom_rdy),
                       .clk(clk), .sync(sync), .cs(cs), .we(we), .refresh(refresh), .addr(addr), .din(din), .ds(ds), .dout(dout), .ready(ready));
    sdram #(.DATA_WIDTH(16), .RASCAS_DELAY(2), .RAS_WIDTH(13), .CAS_WIDTH(9)) ctrl (
        .sd_data(sd_dq), .sd_addr(sd_a), .sd_dqm(sd_dqm), .sd_ba(sd_ba), .sd_cs(sd_cs), .sd_we(sd_we), .sd_ras(sd_ras), .sd_cas(sd_cas),
        .clk(clk), .reset_n(reset_n), .ready(ready), .sync(sync), .refresh(refresh), .din(din), .dout(dout), .addr(addr), .ds(ds), .cs(cs), .we(we),
        .p2_din(16'h0), .p2_dout(), .p2_addr(22'h0), .p2_ds(2'b00), .p2_cs(1'b0), .p2_we(1'b0), .p2_ack());
    wire sdclk = ~clk;   // the SDRAM clock pin is the controller clock inverted (as MiniMig and snescore do on the Icepi Zero XL)
    sdram_model #(.BANK_BITS(0), .INIT_FILE("testpic_words.hex")) sdram (.clk(sdclk), .cke(1'b1), .cs_n(sd_cs), .ras_n(sd_ras), .cas_n(sd_cas),
        .we_n(sd_we), .ba(sd_ba), .addr(sd_a), .dqm(sd_dqm), .dq(sd_dq));

    reg [7:0] rom [0:8191]; initial $readmemh("testpic_bytes.hex", rom);
    integer fd, rc, n_read = 0, cyc = 0, cnt = 0, stalls = 0, bad = 0, ces = 0, hits_nowait = 0;
    integer t_next, a_next, c_next, t_first, t_prev, g; reg have_next = 0; reg [7:0] exp_b; reg active = 0;
    initial begin
        fd = $fopen("rom_trace.txt", "r");
        rc = $fscanf(fd, "%d %d\n", t_first, a_next); t_prev = t_first; c_next = 2; have_next = (rc == 2);
    end
    wire wait_n = rom_rdy;
    always @(posedge clk_sys) begin
        if (!reset_n || !ready) begin cnt <= 0; end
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
            if (bad == 0 && n_read > 1000) $display("ROM SDRAM: PASS"); else $display("ROM SDRAM: FAIL");
            $finish;
        end
    end
    initial begin #400000000000 $display("TIMEOUT at read %0d", n_read); $finish; end
endmodule
