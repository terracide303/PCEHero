// pce_rom_sdram3.v: the PC Engine core's ROM reads through snescore's SDRAM controller (rtl/sdram/sdram_cl2_3ch.v, channel 0, `rom_*` port). New code.
// Same job and core-side interface as pce_rom_sdram.v (first version, Harbaum's controller): rom_rd/rom_a in, rom_do/rom_rdy out, the CPU waits while rom_rdy is low.
// What is different: this controller takes a new request every 8-clock frame and acknowledges it two clocks into the frame, so up to TWO reads are in flight
// (first version: one), and the answers come back in order with a done toggle. The adapter has a 64-word direct-mapped cache and prefetches the next two words (the trace showed that a one-word buffer thrashes on loops).
//   core side, clk_sys (42.857 MHz)            clk domain (85.714 MHz, phase-locked)
//   request: sreq_t toggles, sreq_a held  -->  taken when the controller has acknowledged the previous one  (taken_t toggles back)
//   answer:  hold_t toggles, hold_d held  <--  copy of rom_dout at the controller's done toggle
// An answer is stable for 8 clocks after the toggle; the sys side samples it two sys clocks later.
module pce_rom_sdram3 (
    input  wire        clk_sys,
    input  wire        rom_rd,            // CPU pre-read: rom_a is valid and the byte is needed at the next CPU clock enable
    input  wire [21:0] rom_a,
    input  wire [21:0] mask,              // ROM size in bytes minus one (power of two)
    output wire [7:0]  rom_do,
    output wire        rom_rdy,
    input  wire        clk,
    output reg  [22:1] sd_addr,           // to sdram_snes rom_addr
    output reg  [15:0] sd_din,            // to rom_din (loader writes)
    output reg         sd_we,             // to rom_we: 1 while the loader writes
    output reg         sd_req,
    input  wire        sd_ack,
    input  wire [15:0] sd_dout,
    input  wire        sd_done,
    // loader: after sd_ready it copies LD_WORDS words from a ROM image to word 0 of the SDRAM, then raises ld_done (clk domain)
    input  wire        sd_ready,
    output reg  [21:0] ld_src_addr,       // word address into the image; ld_src_data must follow one clock later
    input  wire [15:0] ld_src_data,
    output reg         ld_done,
    // stream loader (sys clock domain): instead of a ROM image in a block RAM, the bytes of the ROM arrive one by one (from the SD card through the MCU).
    // stream_mode = 1 selects it. st_loading is high from the start of the image to its last byte; ld_done rises when the last word is written.
    input  wire        stream_mode,
    input  wire        st_loading,
    input  wire        st_valid,
    input  wire [7:0]  st_data,
    output wire        st_overflow        // a word completed before the previous one was taken (should never happen: the SD card is slower)
);
    parameter LD_WORDS = 4096;
    // ---------------------------------------------- clk domain
    reg sreq_m = 0, sreq_s = 0, taken_t = 0, done_prev = 0, hold_t = 0; reg [15:0] hold_d = 0;
    wire [20:0] sreq_a_w; wire sreq_t_w;
    initial begin sd_req = 0; sd_addr = 0; sd_we = 0; sd_din = 0; ld_done = 0; ld_src_addr = 0; end
    // stream side (sys domain): two bytes make a word; a word is handed over with a toggle, the data is held until the next one
    reg        stw_t = 0; reg [15:0] stw_d = 0; reg st_half = 0; reg [7:0] st_lo = 0; reg ovf = 0; reg st_active = 0; reg st_end_t = 0;
    reg        stw_m = 0, stw_s = 0, stw_seen = 0, tk_m2 = 0, tk_s2 = 0, ldg_m = 0, ldg_s = 0, ldg_seen = 0;
    reg        stw_taken_t = 0;
    assign st_overflow = ovf;
    always @(posedge clk_sys) begin
        tk_m2 <= stw_taken_t; tk_s2 <= tk_m2;
        if (st_loading) st_active <= 1'b1;
        if (st_valid & st_loading) begin
            if (!st_half) begin st_lo <= st_data; st_half <= 1'b1; end
            else begin
                st_half <= 1'b0;
                if (stw_t != tk_s2) ovf <= 1'b1;                       // the previous word has not been taken yet
                stw_d <= {st_data, st_lo}; stw_t <= ~stw_t;
            end
        end
    end
    reg [2:0] ld_st = 0; reg [21:0] ld_n = 0; reg [4:0] ld_w = 0; reg [3:0] sg_st = 0; reg [21:0] sg_n = 0; reg [5:0] sg_w = 0;
    always @(posedge clk) begin
        sreq_m <= sreq_t_w; sreq_s <= sreq_m;
        stw_m <= stw_t; stw_s <= stw_m; ldg_m <= st_loading; ldg_s <= ldg_m;
        if (ld_done && stream_mode && ldg_s) begin ld_done <= 1'b0; sg_st <= 4'd0; ldg_seen <= 1'b0; sd_we <= 1'b0; end   // a new image starts: load again
        if (!ld_done && stream_mode) begin                      // stream loader: words from the SD card
            case (sg_st)
                4'd0: if (sd_ready) begin sd_we <= 1'b1; sg_n <= 0; sg_st <= 4'd1; end
                4'd1: begin                                      // wait for a word, or for the end of the image
                          if (stw_s != stw_seen && sd_req == sd_ack) begin
                              sd_addr <= sg_n; sd_din <= stw_d; sd_req <= ~sd_req; sg_n <= sg_n + 1'b1; stw_seen <= stw_s; stw_taken_t <= stw_s;
                          end else if (ldg_seen && !ldg_s && stw_s == stw_seen && sd_req == sd_ack) begin sg_w <= 0; sg_st <= 4'd2; end
                          if (ldg_s) ldg_seen <= 1'b1;
                      end
                4'd2: begin sg_w <= sg_w + 1'b1; if (sg_w == 6'd40) begin ld_done <= 1'b1; sd_we <= 1'b0; end end   // let the last write finish
            endcase
        end else if (!ld_done) begin                            // the loader owns the controller
            case (ld_st)
                3'd0: if (sd_ready) begin ld_src_addr <= 0; ld_n <= 0; sd_we <= 1'b1; ld_st <= 3'd1; end
                3'd1: ld_st <= 3'd2;                            // the image data of the first word arrives
                3'd2: if (sd_req == sd_ack) begin               // the previous write was acknowledged: write this word
                          sd_addr <= ld_n; sd_din <= ld_src_data; sd_req <= ~sd_req; ld_n <= ld_n + 1'b1; ld_src_addr <= ld_n + 1'b1; ld_st <= 3'd3;
                      end
                3'd3: ld_st <= (ld_n == LD_WORDS) ? 3'd4 : 3'd2;   // one clock for the next image word
                3'd4: if (sd_req == sd_ack) begin ld_w <= 0; ld_st <= 3'd5; end
                3'd5: begin ld_w <= ld_w + 1'b1; if (ld_w == 5'd20) begin ld_done <= 1'b1; sd_we <= 1'b0; end end   // let the last write finish
            endcase
        end else
        if (sreq_s != taken_t && sd_req == sd_ack) begin       // a new request, and the controller has acknowledged the previous one
            sd_addr <= {1'b0, sreq_a_w}; sd_req <= ~sd_req; taken_t <= sreq_s;
        end
        done_prev <= sd_done;
        if (sd_done != done_prev) begin hold_d <= sd_dout; hold_t <= ~hold_t; end
    end

    // ---------------------------------------------- sys domain
    reg  sreq_t = 0; reg [20:0] sreq_a = 0;
    assign sreq_t_w = sreq_t; assign sreq_a_w = sreq_a;
    reg  tk_m = 0, tk_s = 0, hd_m = 0, hd_s = 0, hd_seen = 0;
    wire [20:0] wa = (rom_a & mask) >> 1;
    wire [20:0] last_w = mask >> 1;
    function [20:0] nxt(input [20:0] t); nxt = (t == last_w) ? 21'd0 : t + 21'd1; endfunction

    // 64-word direct-mapped cache (distributed RAM, asynchronous read): loops hit, sequential code is prefetched into it.
    reg  [15:0] c_d [0:63]; reg [14:0] c_t [0:63]; reg [63:0] c_v = 64'd0;
    reg  [20:0] o_t0, o_t1; reg [1:0] o_n = 0;                            // requests in flight, oldest first: word tags
    wire [5:0]  wi = wa[5:0];
    wire        hit = c_v[wi] & (c_t[wi] == wa[20:6]);
    wire        done_ev = (hd_s != hd_seen);
    wire        can_issue = (sreq_t == tk_s) & (o_n < 2);
    wire        pend  = ((o_n > 0) & (o_t0 == wa)) | ((o_n > 1) & (o_t1 == wa));
    // prefetch candidates: the next two words after the one the CPU is reading
    wire [20:0] n1 = nxt(wa), n2 = nxt(n1);
    wire        h1 = c_v[n1[5:0]] & (c_t[n1[5:0]] == n1[20:6]) | ((o_n > 0) & (o_t0 == n1)) | ((o_n > 1) & (o_t1 == n1));
    wire        h2 = c_v[n2[5:0]] & (c_t[n2[5:0]] == n2[20:6]) | ((o_n > 0) & (o_t0 == n2)) | ((o_n > 1) & (o_t1 == n2));
    assign rom_rdy = ~rom_rd | hit;
    wire [15:0] cur = c_d[wi];
    assign rom_do  = rom_a[0] ? cur[15:8] : cur[7:0];

    reg [1:0] n; reg [20:0] t0, t1;
    always @(posedge clk_sys) begin
        tk_m <= taken_t; tk_s <= tk_m; hd_m <= hold_t; hd_s <= hd_m;
        n = o_n; t0 = o_t0; t1 = o_t1;
        if (done_ev) begin                                                // the oldest request in flight is answered: it goes into the cache
            hd_seen <= hd_s;
            if (n != 0) begin
                c_d[t0[5:0]] <= hold_d; c_t[t0[5:0]] <= t0[20:6]; c_v[t0[5:0]] <= 1'b1;
                t0 = t1; n = n - 1'b1;
            end
        end else if (rom_rd & ~hit) begin                                 // the CPU wants a word that is not in the cache
            if (!pend && can_issue) begin
                if (n == 0) t0 = wa; else t1 = wa;
                n = n + 1'b1; sreq_a <= wa; sreq_t <= ~sreq_t;
            end
        end else if (can_issue & ~h1) begin                               // idle or hit: prefetch the next word, then the one after
            if (n == 0) t0 = n1; else t1 = n1;
            n = n + 1'b1; sreq_a <= n1; sreq_t <= ~sreq_t;
        end else if (can_issue & ~h2) begin
            if (n == 0) t0 = n2; else t1 = n2;
            n = n + 1'b1; sreq_a <= n2; sreq_t <= ~sreq_t;
        end
        o_n <= n; o_t0 <= t0; o_t1 <= t1;
        // 2026-12-06: while an image is streamed in, whatever the cache holds or has in flight belongs to the PREVIOUS game and must not be used (the second game read the first game's
        // cached bytes, e.g. at the reset vector: garble and a hang). Found by sim: rtl/p4/sim_rom_reload.sh.
        if (stream_mode && st_loading) begin c_v <= 64'd0; o_n <= 2'd0; end
    end
endmodule
