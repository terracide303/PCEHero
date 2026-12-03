// sdram_memtest3_top.v: stand-alone SDRAM memtest on snescore's controller (rtl/sdram/sdram_cl2_3ch.v, the one the core uses), channel 0 (`rom_*` port),
// for the Icepi Zero 45F (card #12). New code. 85.714 MHz from one PLL; the controller takes a request every 8-clock frame and refreshes by itself.
// Each pass, over the same address sequence (22 walking ones, 22 walking zeros, then 65,536 xorshift addresses over the 8 MB of bank 0):
//   0 write the whole word          1 read and compare
//   2 write the low byte only (ds = 01), 512 addresses     3 read and compare   (low byte new, high byte old)
//   4 write the high byte only (ds = 10), 512 addresses    5 read and compare   (both new)
// Reads are queued: up to three in flight, answers come back in order with a done toggle. Result: LEDs (active high: 0 running, 1 pass seen, 2 fail seen,
// 3 pass counter bit, 4 heartbeat) and a UART line (115200 8N1) after every pass.
module sdram_memtest3_top (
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
    reg [7:0] rc = 0; reg resetn = 0;
    always @(posedge clk) begin
        if (!locked) begin rc <= 0; resetn <= 0; end
        else if (rc != 8'hFF) begin rc <= rc + 1'b1; resetn <= 0; end
        else resetn <= 1;
    end

    reg  [22:1] addr = 0; reg [15:0] din = 0; reg we = 0; reg [1:0] ds = 2'b11; reg req = 0;
    wire ack, done, ready; wire [15:0] dout;
    sdram_snes #(.FREQ(85_714_000)) ctrl (
        .SDRAM_DQ(IO_sdram_dq), .SDRAM_A(O_sdram_addr), .SDRAM_DQM(O_sdram_dqm), .SDRAM_BA(O_sdram_ba), .SDRAM_nCS(O_sdram_cs_n),
        .SDRAM_nWE(O_sdram_wen_n), .SDRAM_nRAS(O_sdram_ras_n), .SDRAM_nCAS(O_sdram_cas_n), .SDRAM_CKE(O_sdram_cke),
        .clk(clk), .mclk(1'b0), .clkref(1'b0), .resetn(resetn),
        .rom_addr(addr), .rom_din(din), .rom_dout(dout), .rom_done(done), .rom_gsu(1'b0), .rom_req(req), .rom_req_ack(ack), .rom_we(we), .rom_ds(ds),
        .wram_addr(17'h0), .wram_din(8'h0), .wram_dout(), .wram_req(1'b0), .wram_req_ack(), .wram_we(1'b0),
        .bsram_addr(20'h0), .bsram_din(16'h0), .bsram_ds(2'b11), .bsram_dout(), .bsram_req(1'b0), .bsram_req_ack(), .bsram_done(), .bsram_we(1'b0), .bsram_gsu(1'b0),
        .aram_addr(16'h0), .aram_din(8'h0), .aram_dout(), .aram_req(1'b0), .aram_req_ack(), .aram_we(1'b0),
        .vram1_addr(15'h0), .vram1_din(8'h0), .vram1_dout(), .vram1_req(1'b0), .vram1_ack(), .vram1_we(1'b0),
        .vram2_addr(15'h0), .vram2_din(8'h0), .vram2_dout(), .vram2_req(1'b0), .vram2_ack(), .vram2_we(1'b0), .vram_pending(1'b0),
        .rv_addr(22'h0), .rv_din(16'h0), .rv_ds(2'b00), .rv_dout(), .rv_req(1'b0), .rv_req_ack(), .rv_we(1'b0),
        .refreshing(), .total_refresh(), .ready(ready));
    ODDRX1F ddr_sdramclk (.D0(1'b0), .D1(1'b1), .Q(O_sdram_clk), .SCLK(clk), .RST(1'b0));    // the controller clock inverted, as MiniMig and snescore

    function [15:0] hash(input [21:0] a);
        hash = {a[7:0] ^ a[21:14], ~a[15:8] ^ {2'b00, a[21:16]}};
    endfunction
    function [21:0] xs(input [21:0] x); xs = {x[20:0], x[21] ^ x[20]}; endfunction

    reg [2:0]  ph = 0;                                 // 0..5, see above; 6 = report
    reg [16:0] i = 0; reg [21:0] lfsr = 22'h1; reg started = 0;
    reg [1:0]  inflight = 0; reg [5:0] settle = 0;
    reg [15:0] q_e [0:3]; reg [21:0] q_a [0:3]; reg [1:0] qw = 0, qr = 0;
    reg done_prev = 0;
    reg [15:0] passes = 0; reg [31:0] errs = 0; reg [21:0] bad_addr = 0; reg [15:0] bad_got = 0, bad_exp = 0;
    reg failed = 0, passed_once = 0, report_go = 0; reg [23:0] hb = 0;
    wire [16:0] nacc = (ph == 0 || ph == 1) ? 17'd65580 : 17'd512;
    wire [21:0] next_addr = (i < 22) ? (22'h1 << i[4:0]) : (i < 44) ? ~(22'h1 << (i[4:0] - 5'd22)) & 22'h3FFFFF : lfsr;
    wire [15:0] h = hash(next_addr);
    wire        is_read = ph[0];
    wire [15:0] exp_val = (ph == 1) ? h : (ph == 3) ? {h[15:8], ~h[7:0]} : {~h[15:8], ~h[7:0]};

    reg [2:0] inf;
    always @(posedge clk) begin
        hb <= hb + 1'b1; report_go <= 1'b0; done_prev <= done;
        if (!resetn || !ready) begin
            ph <= 0; i <= 0; lfsr <= 22'h1; inflight <= 0; qw <= 0; qr <= 0; settle <= 0; errs <= 0; failed <= 0; passed_once <= 0; passes <= 0; we <= 0;
        end else begin
            inf = inflight;
            if (done != done_prev) begin                       // an answer: compare with the oldest expected value
                inf = inf - 1'b1; qr <= qr + 1'b1;
                if (dout !== q_e[qr]) begin
                    if (errs == 0) begin bad_addr <= q_a[qr]; bad_got <= dout; bad_exp <= q_e[qr]; end
                    errs <= errs + 1'b1; failed <= 1'b1;
                end
            end
            if (ph <= 5) begin
                if (i < nacc) begin
                    if (req == ack && (!is_read || inf < 3)) begin   // the previous request was acknowledged: issue the next
                        addr <= next_addr[21:0]; we <= !is_read; req <= ~req;
                        ds <= (ph == 2) ? 2'b01 : (ph == 4) ? 2'b10 : 2'b11;
                        din <= (ph == 0) ? h : {~h[15:8], ~h[7:0]};
                        if (is_read) begin q_e[qw] <= exp_val; q_a[qw] <= next_addr; qw <= qw + 1'b1; inf = inf + 1'b1; end
                        if (i >= 44) lfsr <= xs(lfsr);
                        i <= i + 1'b1;
                    end
                end else if (inf == 0 && req == ack) begin     // all requests of the phase issued and answered: let the last write finish
                    settle <= settle + 1'b1;
                    if (settle == 6'd40) begin settle <= 0; i <= 0; lfsr <= 22'h1; ph <= ph + 1'b1; end
                end
            end else begin passes <= passes + 1'b1; if (!failed) passed_once <= 1'b1; report_go <= 1'b1; ph <= 0; end
            inflight <= inf[1:0];
        end
    end
    assign led = { hb[23], passes[0], failed, passed_once & ~failed, (ph != 0 || i != 0) };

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
