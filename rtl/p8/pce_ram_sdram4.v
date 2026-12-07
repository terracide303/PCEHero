// pce_ram_sdram4.v: pce_ram_sdram3.v (CD RAM on the BSRAM port, Arcade Card RAM on the RV port, read cache with prefetch) with the cache in BLOCK RAM and a CPU that does not wait for hits.
// New code for PCEHero. Why: on the board (2026-12-07) Rondo of Blood runs with slowdowns; code that runs from CD RAM made the CPU wait about 5 clk_sys per access, and the 64-word cache of
// pce_ram_sdram3 (128 bytes, distributed RAM) is too small for a game's working set. MiSTer does the same for its slow DDR3: a big look-through write-through cache (16 KB, 2 ways, in block RAM).
//
// What the CPU needs (HUC6280.vhd of the core): after a clock enable the next cycle's address is on the bus, the next clock enable comes 6 clk_sys later and samples WAIT_N and the data in that very
// clock. So the RAM has about 5 clocks to answer before anybody waits. A block RAM read needs 1 clock, so a cache hit costs no wait at all; only misses wait (the SDRAM round trip is about 10 clocks).
//   * cache: IDXB index bits of the word address (4096 words = 8 KB with IDXB=12), direct mapped, 16-bit words kept as two byte lanes (each lane has its own write enable), TAGB tag bits + a valid bit.
//     Block RAM starts zeroed (the memories have an initial value of 0), so every valid bit is 0 at power-up: no sweep is needed.
//   * read: clock 0 the address is presented to the block RAM (ext_a); clock 1 the tag/data are compared and a hit is latched (di_q); ram_rdy is high from then on. The first clock counts as ready.
//   * read miss: one word request to the SDRAM engine (pce_ram_sdram3's), the CPU waits for it; the word fills the cache and the byte goes to the CPU straight from the engine's answer.
//   * prefetch: after a read in sequence (this word or the one after the previous read) the next word is looked up through the same block RAM port and fetched when it is not cached.
//   * write: write-through and POSTED: when the engine is idle the write is handed to it and the CPU goes on at once (ram_rdy high); when the engine is busy (a miss fill or a prefetch) the CPU waits
//     for it first. The cached word is updated byte-wise on a hit (no allocate on a miss). Only one request is in flight, so nothing overtakes anything.
//   * a prefetch look-up never starts in the clock of cpu_ce: it would take the read port in the first clock of the NEXT access and the CPU would get the neighbouring word's data (found by the random bench).
//   * after any write into the cache memories the read port is not trusted for 2 clocks (settle), because a read in the same clock returns the old content.
// Same ports as pce_ram_sdram3 (22-bit byte address: bit 21 = CD RAM / BSRAM window, else card RAM / RV window).
module pce_ram_sdram4 #(parameter RV_WAIT = 4, parameter IDXB = 12, parameter TAGB = 9) (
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
    localparam DEPTH = 1 << IDXB;
    // ---------------------------------------------- sys domain: the access, taken in its first clock and held
    reg         acc_act = 0, acc_rd = 0, acc_wr = 0; reg [21:0] acc_a = 0; reg [7:0] acc_d = 0;
    wire        access = ext_ce & (ext_rd | ext_wr) & enable & ~cpu_ce;
    wire        first  = access & ~acc_act;
    reg         lk = 0;                                                  // the clock after the first one: the block RAM answers for the address of the first clock
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin acc_act <= 1'b0; lk <= 1'b0; end
        else begin
            lk <= first;
            if (cpu_ce) acc_act <= 1'b0;
            else if (first) begin acc_a <= ext_a; acc_d <= ext_do; acc_rd <= ext_rd & ~ext_wr; acc_wr <= ext_wr; acc_act <= 1'b1; end
        end
    end
    // ---------------------------------------------- cache memories (one write port, one read port each)
    (* ram_style = "block" *) reg [7:0]      m_lo [0:DEPTH-1];
    (* ram_style = "block" *) reg [7:0]      m_hi [0:DEPTH-1];
    (* ram_style = "block" *) reg [TAGB:0]   m_t  [0:DEPTH-1];          // {valid, tag}
    integer ii; initial for (ii = 0; ii < DEPTH; ii = ii + 1) begin m_lo[ii] = 8'd0; m_hi[ii] = 8'd0; m_t[ii] = {(TAGB+1){1'b0}}; end
    reg  [7:0]    q_lo = 0, q_hi = 0; reg [TAGB:0] q_t = 0;
    reg  [IDXB-1:0] w_idx = 0; reg w_lo = 0, w_hi = 0, w_tg = 0; reg [7:0] w_dlo = 0, w_dhi = 0; reg [TAGB:0] w_dt = 0;
    reg  [20:0]   r_wa;                                                  // the word address the read port looks at (combinational mux below)
    wire [IDXB-1:0] r_idx = r_wa[IDXB-1:0];
    always @(posedge clk_sys) begin
        if (w_lo) m_lo[w_idx] <= w_dlo;
        if (w_hi) m_hi[w_idx] <= w_dhi;
        if (w_tg) m_t[w_idx]  <= w_dt;
        q_lo <= m_lo[r_idx]; q_hi <= m_hi[r_idx]; q_t <= m_t[r_idx];
    end
    // ---------------------------------------------- the engine and the control
    localparam [1:0] S_IDLE = 2'd0, S_RD = 2'd1, S_WR = 2'd2;
    reg [1:0]   st = S_IDLE;
    reg         req_t = 0, req_we = 0; reg [21:0] req_a = 0; reg [7:0] req_d = 0;
    reg         dn_m = 0, dn_s = 0, dn_seen = 0;
    wire [15:0] hold_w; wire done_t_w;
    reg  [20:0] fill_w = 0; reg dem = 0;                                  // the word of the read in flight, and whether the CPU waits for it
    reg  [20:0] last_w = 0, last_w1 = 1; reg seq = 0;                    // last read word, the word after it (registered), and "reads are in sequence"
    reg         got = 0, miss = 0, issued = 0, wr_ok = 0, pfc = 0, pf_sel = 0, pfv = 0; reg [7:0] di_q = 0; reg [1:0] settle = 0;
    wire [20:0] acc_wa = acc_a[21:1];
    wire [TAGB-1:0] acc_tag = acc_wa[IDXB+TAGB-1:IDXB];
`ifdef PCEHERO_NOCACHE
    wire        hit_d  = 1'b0;                                               // debug build: no hits
`else
    wire        hit_d  = q_t[TAGB] & (q_t[TAGB-1:0] == acc_tag);
`endif          // valid in the clock lk and while the read port still looks at the access's address (and nothing was written)
    wire [20:0] n1     = last_w1;
    wire [TAGB-1:0] n1_tag = n1[IDXB+TAGB-1:IDXB];
    wire        n1_hit = q_t[TAGB] & (q_t[TAGB-1:0] == n1_tag);           // valid in the clock pfv
    wire        n1_ok  = (last_w1[20] == last_w[20]);
    always @* r_wa = pf_sel ? n1 : (acc_act ? acc_wa : ext_a[21:1]);
    // the CPU's wait: reads wait for data, writes wait until the engine has taken them; the first clock of an access counts as ready (the CPU samples WAIT_N 5 clocks later)
    assign ram_rdy = ~access | ~acc_act | (acc_rd ? got : wr_ok);                  // registers only: no path from the block RAM into the CPU's wait line
    assign ext_di  = di_q;
    wire        eng_idle = (st == S_IDLE);
    `ifdef PCEHERO_NOCACHE
    wire        pf_off = 1'b1;
`else
    wire        pf_off = 1'b0;
`endif
    wire        rd_ready_for_pf = ~pf_off & ~cpu_ce & acc_act & acc_rd & got & seq & ~pfc & eng_idle & (settle == 0) & n1_ok & enable & ~pf_sel & ~pfv;
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin st <= S_IDLE; got <= 0; miss <= 0; issued <= 0; wr_ok <= 0; pfc <= 0; pf_sel <= 0; pfv <= 0; settle <= 0; dem <= 0; w_lo <= 0; w_hi <= 0; w_tg <= 0; end
        else begin
            dn_m <= done_t_w; dn_s <= dn_m;
            last_w1 <= last_w + 21'd1;
            w_lo <= 0; w_hi <= 0; w_tg <= 0; pfv <= pf_sel; pf_sel <= 0;
            if (settle != 0) settle <= settle - 1'b1;
            if (first & ext_rd & ~ext_wr) begin last_w <= ext_a[21:1]; seq <= (ext_a[21:1] == last_w) | (ext_a[21:1] == last_w1); end
            if (cpu_ce) begin got <= 0; miss <= 0; issued <= 0; wr_ok <= 0; pfc <= 0; end
            // clock lk: the first look at the cache for this access
            if (lk && !cpu_ce) begin
                if (acc_rd) begin
                    if (hit_d) begin got <= 1; di_q <= acc_a[0] ? q_hi : q_lo; end
                    else miss <= 1;
                end
            end
            // the engine
            case (st)
                S_IDLE: begin
                    if (acc_act && acc_wr && !wr_ok && settle == 0 && enable && !pf_sel && !pfv) begin
                        // a write: hand it to the engine and go on; the read port looks at the access's address (nothing was written for 2 clocks, no prefetch look-up now)
                        req_a <= acc_a; req_d <= acc_d; req_we <= 1; req_t <= ~req_t; st <= S_WR;
`ifndef PCEHERO_NOPOST
                        wr_ok <= 1;
`endif
                        if (!pf_off && q_t[TAGB] && q_t[TAGB-1:0] == acc_tag) begin       // cached: update the byte in the cache too
                            w_idx <= acc_wa[IDXB-1:0]; w_lo <= ~acc_a[0]; w_hi <= acc_a[0]; w_dlo <= acc_d; w_dhi <= acc_d; settle <= 2'd2;
                        end
                    end else if (acc_act && acc_rd && miss && !got && !issued && enable) begin
                        req_a <= {acc_a[21:1], 1'b0}; req_we <= 0; req_t <= ~req_t; fill_w <= acc_wa; dem <= 1; st <= S_RD; issued <= 1;
                    end else if (pfv && !n1_hit && enable && eng_idle && n1_ok) begin
                        req_a <= {n1, 1'b0}; req_we <= 0; req_t <= ~req_t; fill_w <= n1; dem <= 0; st <= S_RD;
                    end else if (rd_ready_for_pf) begin
                        pf_sel <= 1; pfc <= 1;                                   // next clock the read port looks at the next word, the clock after that the tag tells
                    end
                end
                S_RD: if (dn_s != dn_seen) begin
                          dn_seen <= dn_s;
                          w_idx <= fill_w[IDXB-1:0]; w_lo <= 1; w_hi <= 1; w_tg <= 1; w_dlo <= hold_w[7:0]; w_dhi <= hold_w[15:8]; w_dt <= {1'b1, fill_w[IDXB+TAGB-1:IDXB]}; settle <= 2'd2;
                          if (dem) begin di_q <= acc_a[0] ? hold_w[15:8] : hold_w[7:0]; got <= 1; end
                          st <= S_IDLE;
                      end
                S_WR: if (dn_s != dn_seen) begin dn_seen <= dn_s; st <= S_IDLE;
`ifdef PCEHERO_NOPOST
                          wr_ok <= 1;
`endif
                      end
                default: st <= S_IDLE;
            endcase
        end
    end
    // ---------------------------------------------- clk domain (as pce_ram_sdram3)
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
