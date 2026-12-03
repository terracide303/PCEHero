// pce_ram_sdram.v: the CPU's external RAM (CD RAM of the CD-ROM2 / Super System Card, 256 KB window) in SDRAM, on the BSRAM port of snescore's controller
// (rtl/sdram/sdram_cl2_3ch.v: a 1 MiB byte window at 3 MB in bank 1, 16-bit data with byte strobes). New code, written for PCEHero; the stall method
// (ready low while the access is in flight, released on the CPU clock enable) is the one of PCEHeroTN's wram_sdram.v, the clock crossing the one of pce_rom_sdram3.v.
//   core side, clk_sys (42.857 MHz)                clk domain (85.714 MHz, phase-locked)
//   request: req_t toggles, a/d/we held     -->    taken when the controller has acknowledged the previous request (taken_t toggles back)
//   answer:  done_t toggles, dout held      <--    copy of bsram_dout at the controller's done toggle (reads and writes both toggle it)
// ram_rdy goes LOW in the very clock an access appears (combinational from ext_ce/rd/wr) and stays low until the answer is in, then HIGH until the CPU has finished the
// cycle (cpu_ce). AND it into ROM_RDY. Idle and in reset it is HIGH.
module pce_ram_sdram (
    input  wire        clk_sys,
    input  wire        rstn,
    input  wire        enable,           // 0 while loading / before the SDRAM is ready: no access is started
    input  wire        cpu_ce,           // EXT_RAM_CPU_CE: one pulse per completed CPU memory cycle
    input  wire        ext_ce, ext_rd, ext_wr,
    input  wire [17:0] ext_a,            // byte address in the 256 KB window
    input  wire [7:0]  ext_do,
    output reg  [7:0]  ext_di,
    output wire        ram_rdy,
    input  wire        clk,              // 85.714 MHz
    output reg  [19:0] bs_addr,          // to sdram_snes bsram_*
    output reg  [15:0] bs_din,
    output reg  [1:0]  bs_ds,
    output reg         bs_we,
    output reg         bs_req,
    input  wire        bs_ack,
    input  wire [15:0] bs_dout,
    input  wire        bs_done
);
    // ---------------------------------------------- sys domain
    localparam [1:0] S_IDLE = 2'd0, S_WAIT = 2'd1, S_REL = 2'd2;
    reg [1:0] st = S_IDLE;
    reg       req_t = 0; reg [17:0] req_a = 0; reg [7:0] req_d = 0; reg req_we = 0;
    reg       dn_m = 0, dn_s = 0, dn_seen = 0, tk_m = 0, tk_s = 0;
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
                S_REL:  if (cpu_ce) st <= S_IDLE;                              // release on the CPU's end-of-cycle pulse, not on the strobes dropping (RMW cycles keep them high)
                default: st <= S_IDLE;
            endcase
        end
    end
    // ---------------------------------------------- clk domain
    reg rq_m = 0, rq_s = 0, taken_t = 0, dprev = 0, done_t = 0; reg [15:0] hold_d = 0;
    initial begin bs_req = 0; bs_addr = 0; bs_din = 0; bs_ds = 2'b11; bs_we = 0; end
    assign hold_w = hold_d; assign done_t_w = done_t;
    always @(posedge clk) begin
        rq_m <= req_t; rq_s <= rq_m;
        if (rq_s != taken_t && bs_req == bs_ack) begin
            bs_addr <= {2'b00, req_a}; bs_din <= {req_d, req_d}; bs_we <= req_we;
            bs_ds <= req_we ? {req_a[0], ~req_a[0]} : 2'b11;
            bs_req <= ~bs_req; taken_t <= rq_s;
        end
        dprev <= bs_done;
        if (bs_done != dprev) begin hold_d <= bs_dout; done_t <= ~done_t; end
    end
endmodule
