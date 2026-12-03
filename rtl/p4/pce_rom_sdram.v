// pce_rom_sdram.v: serves the PC Engine core's ROM reads (card #13, first version) from the SDRAM through Harbaum's controller.
// New code. Core side (clk_sys, 42.857 MHz): the CPU asks for a byte with rom_rd/rom_a one CPU cycle before it needs it and stops its clock
// enable while rom_rdy is low (HUC6280.vhd: WAIT_N). SDRAM side (clk, 85.714 MHz, phase-locked to clk_sys): a window of 8 clocks per access.
//   * one 16-bit word buffer (the word the CPU is reading) and a prefetch of the next two words: sequential reads hit after the first miss
//   * a miss raises a request (toggle handshake), rom_rdy is low until the word is back; a prefetch for the next word follows every fill
//   * a refresh access every 1024 clocks (11.9 us; 8192 rows in 64 ms)
// Byte at an even address = low byte of the word. The ROM image sits at word 0 of the SDRAM, mirrored by `mask` (size - 1, bytes).
module pce_rom_sdram (
    input  wire        clk_sys,
    input  wire        rom_rd,            // CPU pre-read: rom_a is valid and the byte is needed at the next CPU clock enable
    input  wire [21:0] rom_a,
    input  wire [21:0] mask,              // ROM size in bytes minus one (power of two)
    output wire [7:0]  rom_do,
    output wire        rom_rdy,
    // SDRAM side
    input  wire        clk,
    output reg         sync,
    output reg         cs, we, refresh,
    output reg  [21:0] addr,
    output reg  [15:0] din,
    output reg  [1:0]  ds,
    input  wire [15:0] dout,
    input  wire        ready              // controller initialised
);
    // ------------------------------------------------ sys domain
    wire [20:0] wa = (rom_a & mask) >> 1;                 // wanted word
    reg  [15:0] w_d; reg [20:0] w_t; reg w_v = 0;         // word buffer: the word the CPU is reading
    reg  [15:0] p_d0, p_d1; reg [20:0] p_t; reg [1:0] p_n = 0;   // prefetch: p_n words (0 to 2), the first has tag p_t, the second the next one
    reg  req_t = 0; reg [20:0] req_a;                     // request: toggles, address stable while pending
    reg  req_pf = 0;                                      // the pending request is a prefetch
    wire [15:0] ack_d;                                    // data of the last answer, from the clk domain, stable until the next one
    wire ack_t;                                           // toggles with every answer
    reg  ack_m = 0, ack_s = 0, ack_seen = 0;
    wire busy = (req_t != ack_s);                         // a request is in flight
    wire hit_w = w_v & (w_t == wa);
    wire hit_p = (p_n != 0) & (p_t == wa);
    assign rom_rdy = ~rom_rd | hit_w;
    assign rom_do = rom_a[0] ? w_d[15:8] : w_d[7:0];
    wire ack_edge = (ack_s != ack_seen);
    wire [20:0] last_w = mask >> 1;                       // the ROM is mirrored: after its last word comes its first
    function [20:0] nxt(input [20:0] t); nxt = (t == last_w) ? 21'd0 : t + 21'd1; endfunction
    always @(posedge clk_sys) begin
        ack_m <= ack_t; ack_s <= ack_m;
        if (ack_edge) begin                               // an answer has arrived
            ack_seen <= ack_s;
            if (!req_pf) begin w_d <= ack_d; w_t <= req_a; w_v <= 1'b1; end
            else if (p_n == 0) begin p_d0 <= ack_d; p_t <= req_a; p_n <= 2'd1; end
            else begin p_d1 <= ack_d; p_n <= 2'd2; end
        end else if (rom_rd & ~hit_w) begin               // the CPU wants a word that is not in the buffer
            if (hit_p) begin w_d <= p_d0; w_t <= p_t; w_v <= 1'b1; p_d0 <= p_d1; p_t <= nxt(p_t); p_n <= p_n - 1'b1; end   // swap in the prefetched word
            else if (!busy) begin req_t <= ~req_t; req_a <= wa; req_pf <= 1'b0; w_v <= 1'b0; p_n <= 2'd0; end
        end else if (w_v & (p_n != 2) & ~busy) begin      // idle or hit: prefetch the next word
            req_t <= ~req_t; req_a <= (p_n == 0) ? nxt(w_t) : nxt(p_t); req_pf <= 1'b1;
        end
    end

    // ------------------------------------------------ SDRAM domain
    reg [2:0] wc = 0;                                     // position in the 8-clock window
    reg [9:0] rcnt = 0; reg refresh_due = 0;
    reg req_m = 0, req_s = 0, req_done = 0;               // request toggle, synchronised; done = the one that was started
    reg ack_t_r = 0; reg [15:0] ack_d_r = 0;
    assign ack_t = ack_t_r;
    reg started = 0, got = 0;
    assign ack_d = ack_d_r;
    always @(posedge clk) begin
        req_m <= req_t; req_s <= req_m;
        wc <= wc + 1'b1;
        sync <= (wc < 3'd4);
        rcnt <= rcnt + 1'b1; if (rcnt == 10'd1023) refresh_due <= 1'b1;
        if (wc == 3'd7) begin
            // boundary: collect the answer of the access started two windows ago, then decide what to start
            if (got) begin ack_d_r <= dout; ack_t_r <= ~ack_t_r; got <= 1'b0; end      // the data is on `dout` by now
            if (started) begin got <= 1'b1; started <= 1'b0; end                    // next boundary the data will be there
            cs <= 1'b0; refresh <= 1'b0; we <= 1'b0;
            if (ready) begin
                if (refresh_due && !started && !got) begin cs <= 1'b1; refresh <= 1'b1; refresh_due <= 1'b0; end
                else if (req_s != req_done && !started && !got) begin
                    cs <= 1'b1; we <= 1'b0; addr <= {1'b0, req_a}; ds <= 2'b00; din <= 16'h0; started <= 1'b1; req_done <= req_s;
                end
            end
        end
    end
    // req_a is stable while a request is pending (it only changes when req_t toggles, after the previous answer), so it is read directly
endmodule
