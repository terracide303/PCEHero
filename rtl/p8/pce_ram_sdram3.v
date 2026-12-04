// pce_ram_sdram3.v: pce_ram_sdram2.v (CD RAM on the BSRAM port, Arcade Card RAM on the RV port) with a read cache in front, so that code and data that are read again,
// or read in order, do not make the CPU wait for the SDRAM. New code for PCEHero; the idea and the shape are those of rtl/p4/pce_rom_sdram3.v (which reaches 99% CPU speed on a trace),
// here with writes. Same ports as pce_ram_sdram2.
//   * 64-word direct-mapped cache (distributed RAM, asynchronous read, 16-bit words), tagged by the word address ext_a[21:1] (bit 21 = CD RAM region, so the two RAMs cannot alias).
//   * read hit: ram_rdy stays high and ext_di is the cached byte (combinational, as the ROM adapter does); no state change.
//   * read miss: one word request to the SDRAM (engine below), the CPU waits until the word is in the cache.
//   * prefetch: when the engine is idle the word after the last one read is fetched if it is not cached (sequential code and block copies).
//   * write: write-through, one byte; the engine does it (the CPU waits for it, as in pce_ram_sdram2), and when the word is in the cache its byte lane is updated when the write has completed.
//     Only one request is in flight at a time, so a write never overtakes a read of the same word (a stale fill cannot happen).
// The engine is pce_ram_sdram2's: request toggle req_t with a/d/we/rd held, answer toggle done_t; a read answer is the 16-bit word (hold_d).
module pce_ram_sdram3 #(parameter RV_WAIT = 4) (
    input  wire        clk_sys,
    input  wire        rstn,
    input  wire        enable,
    input  wire        cpu_ce,
    input  wire        ext_ce, ext_rd, ext_wr,
    input  wire [21:0] ext_a,
    input  wire [7:0]  ext_do,
    output wire [7:0]  ext_di,
    output wire        ram_rdy,
    input  wire        clk,
    output reg  [19:0] bs_addr,
    output reg  [15:0] bs_din,
    output reg  [1:0]  bs_ds,
    output reg         bs_we,
    output reg         bs_req,
    input  wire        bs_ack,
    input  wire [15:0] bs_dout,
    input  wire        bs_done,
    output reg  [22:1] rv_addr,
    output reg  [15:0] rv_din,
    output reg  [1:0]  rv_ds,
    output reg         rv_we,
    output reg         rv_req,
    input  wire        rv_ack,
    input  wire [15:0] rv_dout
);
    // ---------------------------------------------- sys domain
    // The address (and data) of an access are taken in its FIRST clock and held: the Arcade Card advances its address register while a cycle is running (its data port auto-increments
    // when the cycle starts), so reading ext_a later in the cycle would give the next address. pce_ram_sdram2 took them in the first clock as well.
    reg         acc_act = 0; reg [21:0] acc_a = 0; reg [7:0] acc_d = 0;
    wire        access   = ext_ce & (ext_rd | ext_wr) & enable & ~cpu_ce;       // the clock of cpu_ce ends a cycle: strobes seen then belong to nothing (as in pce_ram_sdram2)
    wire        first    = access & ~acc_act;
    wire [21:0] a_now    = acc_act ? acc_a : ext_a;
    wire [7:0]  d_now    = acc_act ? acc_d : ext_do;
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) acc_act <= 1'b0;
        else if (cpu_ce) acc_act <= 1'b0;
        else if (access) begin if (!acc_act) begin acc_a <= ext_a; acc_d <= ext_do; end acc_act <= 1'b1; end
    end
    // cache
    reg  [15:0] c_d [0:63]; reg [14:0] c_t [0:63]; reg [63:0] c_v = 64'd0;
    wire [20:0] wa  = a_now[21:1];
    wire [5:0]  wi  = wa[5:0];
    wire        hit = c_v[wi] & (c_t[wi] == wa[20:6]);
    wire [15:0] cur = c_d[wi];
    assign ext_di = a_now[0] ? cur[15:8] : cur[7:0];
    wire        rd_acc   = access & ext_rd & ~ext_wr;
    wire        wr_acc   = access & ext_wr;
    // engine state
    localparam [2:0] S_IDLE = 0, S_RD = 1, S_WR = 2, S_REL = 3;
    reg [2:0]  st = S_IDLE;
    reg        req_t = 0, req_we = 0; reg [21:0] req_a = 0; reg [7:0] req_d = 0;
    reg        dn_m = 0, dn_s = 0, dn_seen = 0;
    reg [20:0] last_w = 0, last_w1 = 1;                                  // the word of the last read the CPU started, and the word after it (registered one clock later: keeps adders out of the path from the CPU's address)
    reg        seq = 0;                                                  // the last two reads were in the same or in consecutive words: only then is prefetching worth a request (a random access would just wait for it)
    wire [15:0] hold_w; wire done_t_w;
    wire [20:0] n1      = last_w1;
    wire        n1_hit  = c_v[n1[5:0]] & (c_t[n1[5:0]] == n1[20:6]);
    wire        n1_ok   = (last_w1[20] == last_w[20]);                   // stay inside the region (bit 20 of the word address = bit 21 of the byte address)
    wire        want_pf = n1_ok & ~n1_hit & seq & ~first;                // decided from registers only, the clock after the CPU's read started
    reg  [20:0] fill_w = 0;                                              // the word the read in flight is for
    // the CPU's wait: a read waits for a hit; a write waits until the engine has taken it and finished
    assign ram_rdy = ~access | (rd_acc & hit) | (st == S_REL);
    integer i; initial for (i = 0; i < 64; i = i + 1) begin c_d[i] = 0; c_t[i] = 0; end
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin st <= S_IDLE; c_v <= 64'd0; end
        else begin
            dn_m <= done_t_w; dn_s <= dn_m;
            last_w1 <= last_w + 21'd1;
            if (rd_acc && first) begin last_w <= wa; seq <= (wa == last_w) | (wa == last_w1); end
            case (st)
                S_IDLE: begin
                    if (wr_acc) begin                                    // write-through: needs the engine, which is idle here
                        req_a <= a_now; req_d <= d_now; req_we <= 1; req_t <= ~req_t; st <= S_WR;
                    end else if (rd_acc & ~hit) begin
                        req_a <= {a_now[21:1], 1'b0}; req_we <= 0; req_t <= ~req_t; fill_w <= wa; st <= S_RD;
                    end else if (want_pf & enable) begin                 // a hit, or idle: prefetch the next word
                        req_a <= {n1, 1'b0}; req_we <= 0; req_t <= ~req_t; fill_w <= n1; st <= S_RD;
                    end
                end
                S_RD: if (dn_s != dn_seen) begin
                          dn_seen <= dn_s;
                          c_d[fill_w[5:0]] <= hold_w; c_t[fill_w[5:0]] <= fill_w[20:6]; c_v[fill_w[5:0]] <= 1'b1;
                          st <= S_IDLE;
                      end
                S_WR: if (dn_s != dn_seen) begin
                          dn_seen <= dn_s;
                          if (c_v[req_a[6:1]] && c_t[req_a[6:1]] == req_a[21:7])      // the word is cached: write it back whole, with the new byte in its lane (a whole-word write lets the tools use LUT RAM)
                              c_d[req_a[6:1]] <= req_a[0] ? {req_d, c_d[req_a[6:1]][7:0]} : {c_d[req_a[6:1]][15:8], req_d};
                          st <= S_REL;
                      end
                S_REL: if (cpu_ce) st <= S_IDLE;
                default: st <= S_IDLE;
            endcase
        end
    end
    // ---------------------------------------------- clk domain (as pce_ram_sdram2, plus word reads)
    reg rq_m = 0, rq_s = 0, taken_t = 0, dprev = 0, done_t = 0; reg [15:0] hold_d = 0;
    reg rv_pend = 0, rv_rd = 0; reg [3:0] rv_cnt = 0;
    initial begin bs_req = 0; bs_addr = 0; bs_din = 0; bs_ds = 2'b11; bs_we = 0; rv_req = 0; rv_addr = 0; rv_din = 0; rv_ds = 2'b11; rv_we = 0; end
    assign hold_w = hold_d; assign done_t_w = done_t;
    always @(posedge clk) begin
        rq_m <= req_t; rq_s <= rq_m;
        if (rq_s != taken_t && !rv_pend && bs_req == bs_ack && rv_req == rv_ack) begin
            taken_t <= rq_s;
            if (req_a[21]) begin
                bs_addr <= {2'b00, req_a[17:0]}; bs_din <= {req_d, req_d}; bs_we <= req_we;
                bs_ds <= req_we ? {req_a[0], ~req_a[0]} : 2'b11;
                bs_req <= ~bs_req;
            end else begin
                rv_addr <= {2'b00, req_a[20:1]}; rv_din <= {req_d, req_d}; rv_we <= req_we;
                rv_ds <= req_we ? {req_a[0], ~req_a[0]} : 2'b11;
                rv_req <= ~rv_req; rv_pend <= 1; rv_rd <= ~req_we; rv_cnt <= 0;
            end
        end
        dprev <= bs_done;
        if (bs_done != dprev) begin hold_d <= bs_dout; done_t <= ~done_t; end
        if (rv_pend && rv_req == rv_ack) begin
            if (!rv_rd) begin done_t <= ~done_t; rv_pend <= 0; end
            else if (rv_cnt == RV_WAIT) begin hold_d <= rv_dout; done_t <= ~done_t; rv_pend <= 0; end
            else rv_cnt <= rv_cnt + 1;
        end
    end
endmodule
