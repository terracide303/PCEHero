// pce_ram_sdram2.v: the CPU's external RAM of the phase 8 core in SDRAM: CD RAM (256 KB, ext_a[21] = 1, at $200000 in the core's address space) on the controller's BSRAM port, and the
// Arcade Card RAM (2 MiB, ext_a[21] = 0) on its RV port. New code for PCEHero, a two-port version of rtl/p6/pce_ram_sdram.v (same stall method and clock crossing; read that file's header).
// Needs the controller built with PCEHERO_BSRAM_4MB (BSRAM at bank 1 offset 4 MB), because the RV window (bank 1, 2 MB to 4 MB) would overlap the default BSRAM at 3 MB.
// The RV port has no done toggle: a read's data is captured by the controller at cycle 5 of its 8-clock frame, so the client waits RV_WAIT clocks after the acknowledge (cycle 2) before it
// takes rv_dout. RV_WAIT = 3 is the least that works (found in simulation, the SDRAM model); 4 is used.
module pce_ram_sdram2 #(parameter RV_WAIT = 4) (
    input  wire        clk_sys,
    input  wire        rstn,
    input  wire        enable,
    input  wire        cpu_ce,
    input  wire        ext_ce, ext_rd, ext_wr,
    input  wire [21:0] ext_a,            // byte address: bit 21 = 1 CD RAM (bits 17:0), bit 21 = 0 Arcade Card RAM (bits 20:0)
    input  wire [7:0]  ext_do,
    output reg  [7:0]  ext_di,
    output wire        ram_rdy,
    input  wire        clk,              // 85.714 MHz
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
    localparam [1:0] S_IDLE = 2'd0, S_WAIT = 2'd1, S_REL = 2'd2;
    reg [1:0] st = S_IDLE;
    reg       req_t = 0; reg [21:0] req_a = 0; reg [7:0] req_d = 0; reg req_we = 0;
    reg       dn_m = 0, dn_s = 0, dn_seen = 0;
    wire      new_access = ext_ce & (ext_rd | ext_wr) & enable;
    wire [15:0] hold_w;
    wire        done_t_w;
    assign ram_rdy = (st == S_REL) | ((st == S_IDLE) & ~new_access);
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin st <= S_IDLE; ext_di <= 8'hFF; end
        else begin
            dn_m <= done_t_w; dn_s <= dn_m;
            case (st)
                S_IDLE: if (new_access) begin req_a <= ext_a; req_d <= ext_do; req_we <= ext_wr; req_t <= ~req_t; st <= S_WAIT; end
                S_WAIT: if (dn_s != dn_seen) begin
                            dn_seen <= dn_s;
                            if (!req_we) ext_di <= req_a[0] ? hold_w[15:8] : hold_w[7:0];
                            st <= S_REL;
                        end
                S_REL:  if (cpu_ce) st <= S_IDLE;
                default: st <= S_IDLE;
            endcase
        end
    end
    // ---------------------------------------------- clk domain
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
        if (rv_pend && rv_req == rv_ack) begin                       // the controller has taken the request
            if (!rv_rd) begin done_t <= ~done_t; rv_pend <= 0; end    // a write is finished when it is accepted
            else if (rv_cnt == RV_WAIT) begin hold_d <= rv_dout; done_t <= ~done_t; rv_pend <= 0; end
            else rv_cnt <= rv_cnt + 1;
        end
    end
endmodule
