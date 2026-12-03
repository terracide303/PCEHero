// sdram_memtest_top.v: stand-alone SDRAM memtest for the Icepi Zero 45F (card #12). New code around Till Harbaum's 16-bit controller
// (rtl/sdram/sdram.sv, GPL, tested on this board by NanoMig). 50 MHz in, one PLL, clk = 85.714 MHz = 2 x the PC Engine's system clock.
// One memory access per 16 clocks (the controller's cycle is 7 states, started by the rising edge of `sync`; 8 would do, 16 leaves margin); a refresh access every 128
// accesses (8192 rows in 64 ms need one every 7.8 us; each refresh access does two auto-refreshes, so one per 11.9 us is enough).
//
// Test, over and over:  write pass, read pass, same address sequence both times.
//   addresses: 22 walking ones, 22 walking zeros, then 65,536 steps of a 22-bit xorshift over the whole 8 MB the controller addresses
//   data:      a hash of the address, so a wrong row, column or lane shows as a wrong value
// Result: LEDs (active high): 0 running, 1 pass seen, 2 fail seen, 3 pass counter bit, 4 heartbeat; and a UART line (115200 8N1) after every pass.
module sdram_memtest_top (
    input  wire        clk50,
    output wire        O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n,
    inout  wire [15:0] IO_sdram_dq,
    output wire [12:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba, O_sdram_dqm,
    output wire [4:0]  led,
    output wire        uart_tx
);
    wire clk, locked;
    pll_sdram pll (.clkin(clk50), .clkout0(clk), .locked(locked));

    // ---- reset ----
    reg [7:0] rc = 0; reg reset_n = 0;
    always @(posedge clk) begin
        if (!locked) begin rc <= 0; reset_n <= 0; end
        else if (rc != 8'hFF) begin rc <= rc + 1'b1; reset_n <= 0; end
        else reset_n <= 1;
    end

    // ---- controller ----
    reg         sync = 0, cs = 0, we = 0, refresh = 0;
    reg  [21:0] addr = 0;
    reg  [15:0] din = 0;
    reg  [1:0]  ds = 2'b00;
    wire [15:0] dout; wire ready;
    wire [2:0] unused_ack;
    sdram #(.DATA_WIDTH(16), .RASCAS_DELAY(2), .RAS_WIDTH(13), .CAS_WIDTH(9), .READ_DELAY(1)) ctrl (
        .sd_data(IO_sdram_dq), .sd_addr(O_sdram_addr), .sd_dqm(O_sdram_dqm), .sd_ba(O_sdram_ba), .sd_cs(O_sdram_cs_n),
        .sd_we(O_sdram_wen_n), .sd_ras(O_sdram_ras_n), .sd_cas(O_sdram_cas_n),
        .clk(clk), .reset_n(reset_n), .ready(ready), .sync(sync), .refresh(refresh),
        .din(din), .dout(dout), .addr(addr), .ds(ds), .cs(cs), .we(we),
        .p2_din(16'h0), .p2_dout(), .p2_addr(22'h0), .p2_ds(2'b00), .p2_cs(1'b0), .p2_we(1'b0), .p2_ack());
    // SDRAM clock pin = the controller clock inverted (half a cycle later than the controller launches its commands), through a DDR output flip-flop:
    // exactly what MiSTle-Dev/MiniMig (ddr_sdramclk) and MiSTle-Dev/snescore (ddr_fclk_p) do on the Icepi Zero XL (45F).
    ODDRX1F ddr_sdramclk (.D0(1'b0), .D1(1'b1), .Q(O_sdram_clk), .SCLK(clk), .RST(1'b0));
    assign O_sdram_cke = 1'b1;

    // ---- test sequencer ----
    function [15:0] hash(input [21:0] a);
        hash = {a[7:0] ^ a[21:14], ~a[15:8] ^ {2'b00, a[21:16]}};
    endfunction
    function [21:0] xs(input [21:0] x);                // 22-bit xorshift, taps 22,21 (maximal for this width: x^22 + x^21 + 1)
        xs = {x[20:0], x[21] ^ x[20]};
    endfunction

    reg [3:0]  cnt = 0;                                // position in the 16-clock access window
    reg [1:0]  phase = 0;                              // 0 wait for ready, 1 write pass, 2 read pass, 3 report
    reg [16:0] i = 0;                                  // access number within a pass
    reg [21:0] lfsr = 22'h1;
    reg [6:0]  until_ref = 0;
    reg        exp_valid = 0; reg [15:0] exp = 0; reg [21:0] exp_addr = 0;
    reg [15:0] passes = 0; reg [31:0] errs = 0; reg [21:0] bad_addr = 0; reg [15:0] bad_got = 0, bad_exp = 0;
    reg        failed = 0, passed_once = 0, report_go = 0;
    reg [23:0] hb = 0;
    localparam NACC = 17'd65580;                       // 44 walking + 65,536 xorshift

    wire [21:0] next_addr = (i < 22) ? (22'h1 << i[4:0]) : (i < 44) ? ~(22'h1 << (i[4:0] - 5'd22)) & 22'h3FFFFF : lfsr;

    always @(posedge clk) begin
        hb <= hb + 1'b1; report_go <= 1'b0;
        if (!reset_n) begin
            cnt <= 0; phase <= 0; i <= 0; lfsr <= 22'h1; cs <= 0; we <= 0; refresh <= 0; sync <= 0; exp_valid <= 0;
            until_ref <= 0; passes <= 0; errs <= 0; failed <= 0; passed_once <= 0;
        end else begin
            cnt <= cnt + 1'b1;
            sync <= (cnt < 4'd4);                      // rises one clock after the window starts
            if (cnt == 4'd15) begin                    // the access that was requested has finished (the controller needs about 11 clocks): collect it, request the next
                if (exp_valid) begin
                    if (dout !== exp) begin
                        if (errs == 0) begin bad_addr <= exp_addr; bad_got <= dout; bad_exp <= exp; end
                        errs <= errs + 1'b1; failed <= 1'b1;
                    end
                end
                exp_valid <= 1'b0; cs <= 1'b0; refresh <= 1'b0; we <= 1'b0;
                case (phase)
                    2'd0: if (ready) begin phase <= 2'd1; i <= 0; lfsr <= 22'h1; end
                    2'd1, 2'd2: begin
                        if (until_ref == 7'd127) begin until_ref <= 0; cs <= 1'b1; refresh <= 1'b1; end   // a refresh access instead of data
                        else begin
                            until_ref <= until_ref + 1'b1;
                            cs <= 1'b1; addr <= next_addr; we <= (phase == 2'd1); din <= hash(next_addr); ds <= 2'b00;
                            if (phase == 2'd2) begin exp_valid <= 1'b1; exp <= hash(next_addr); exp_addr <= next_addr; end
                            if (i >= 44) lfsr <= xs(lfsr);
                            if (i == NACC - 1) begin i <= 0; lfsr <= 22'h1; phase <= phase + 1'b1; end else i <= i + 1'b1;
                        end
                    end
                    2'd3: begin passes <= passes + 1'b1; if (!failed) passed_once <= 1'b1; report_go <= 1'b1; phase <= 2'd1; end
                endcase
            end
        end
    end

    assign led = { hb[23], passes[0], failed, passed_once & ~failed, (phase != 2'd0) };

    // ---- UART report: "SDRAM PASS pppp err eeeeeeee a aaaaaa g gggg e eeee\r\n" after every pass ----
    reg [31:0] txcount = 0; reg [7:0] ch; reg [6:0] ci = 7'd127; reg [9:0] sh = 10'h3FF; reg [3:0] bit_n = 0; reg [9:0] bd = 0; reg busy = 0;
    reg [15:0] r_passes; reg [31:0] r_errs; reg [21:0] r_a; reg [15:0] r_g, r_e; reg r_fail;
    function [7:0] hx(input [3:0] n); hx = (n < 10) ? 8'd48 + n : 8'd55 + n; endfunction
    always @* begin
        case (ci)
            0: ch = "S"; 1: ch = "D"; 2: ch = "R"; 3: ch = "A"; 4: ch = "M"; 5: ch = " ";
            6: ch = r_fail ? "F" : "P"; 7: ch = r_fail ? "A" : "A"; 8: ch = r_fail ? "I" : "S"; 9: ch = r_fail ? "L" : "S"; 10: ch = " ";
            11: ch = hx(r_passes[15:12]); 12: ch = hx(r_passes[11:8]); 13: ch = hx(r_passes[7:4]); 14: ch = hx(r_passes[3:0]);
            15: ch = " "; 16: ch = "e"; 17: ch = "r"; 18: ch = "r"; 19: ch = " ";
            20: ch = hx(r_errs[31:28]); 21: ch = hx(r_errs[27:24]); 22: ch = hx(r_errs[23:20]); 23: ch = hx(r_errs[19:16]);
            24: ch = hx(r_errs[15:12]); 25: ch = hx(r_errs[11:8]); 26: ch = hx(r_errs[7:4]); 27: ch = hx(r_errs[3:0]);
            28: ch = " "; 29: ch = "a"; 30: ch = " ";
            31: ch = hx({2'b00, r_a[21:20]}); 32: ch = hx(r_a[19:16]); 33: ch = hx(r_a[15:12]); 34: ch = hx(r_a[11:8]); 35: ch = hx(r_a[7:4]); 36: ch = hx(r_a[3:0]);
            37: ch = " "; 38: ch = "g"; 39: ch = " ";
            40: ch = hx(r_g[15:12]); 41: ch = hx(r_g[11:8]); 42: ch = hx(r_g[7:4]); 43: ch = hx(r_g[3:0]);
            44: ch = " "; 45: ch = "e"; 46: ch = " ";
            47: ch = hx(r_e[15:12]); 48: ch = hx(r_e[11:8]); 49: ch = hx(r_e[7:4]); 50: ch = hx(r_e[3:0]);
            51: ch = 8'h0D; default: ch = 8'h0A;
        endcase
    end
    always @(posedge clk) begin
        if (report_go && ci == 7'd127) begin ci <= 0; r_passes <= passes; r_errs <= errs; r_a <= bad_addr; r_g <= bad_got; r_e <= bad_exp; r_fail <= failed; end
        if (ci != 7'd127 || busy) begin
            if (bd == 10'd743) begin
                bd <= 0;
                if (busy) begin
                    sh <= {1'b1, sh[9:1]};
                    if (bit_n == 4'd9) begin busy <= 1'b0; if (ci == 7'd52) ci <= 7'd127; else ci <= ci + 1'b1; end
                    else bit_n <= bit_n + 1'b1;
                end else begin sh <= {1'b1, ch, 1'b0}; busy <= 1'b1; bit_n <= 0; end
            end else bd <= bd + 1'b1;
        end
    end
    assign uart_tx = busy ? sh[0] : 1'b1;
endmodule
