// pce_crtlite_out.v: the CRT-Lite beam kernel behind the scaler (pce_scaler_crt.vhd), as PCEHeroTN's pce_scandoubler.v wires it. The kernel (crt_lite_px.v, 5 clocks) turns the three vertical taps of a
// picture pixel into the output colour; the plain path (the scaler's own rgb) is delayed by the same 5 clocks, and so are de / hsync / vsync, so nothing moves when the option is switched. The kernel replaces
// the plain colour on picture pixels (k_use) only. New code for PCEHero; the kernel is vendored (see its header).
module pce_crtlite_out (
    input  wire        clk_pixel,
    input  wire [23:0] rgb_i,
    input  wire        de_i, hs_i, vs_i,
    input  wire [8:0]  k_prev, k_own, k_next,
    input  wire        k_phase, k_use,
    output reg  [23:0] rgb_o,
    output reg         de_o, hs_o, vs_o
);
    localparam integer KLAT = 5;
    wire [23:0] k_rgb;
    crt_lite_px kernel (.clk(clk_pixel), .ce(1'b1), .phase(k_phase), .prev(k_prev), .own(k_own), .next(k_next), .rgb(k_rgb));
    reg [23:0] rgb_q [0:KLAT-1];
    reg [KLAT-1:0] de_q = 0, hs_q = {KLAT{1'b1}}, vs_q = {KLAT{1'b1}}, use_q = 0;
    integer i;
    always @(posedge clk_pixel) begin
        rgb_q[0] <= rgb_i;
        for (i = 1; i < KLAT; i = i + 1) rgb_q[i] <= rgb_q[i-1];
        de_q  <= {de_q[KLAT-2:0],  de_i};
        hs_q  <= {hs_q[KLAT-2:0],  hs_i};
        vs_q  <= {vs_q[KLAT-2:0],  vs_i};
        use_q <= {use_q[KLAT-2:0], k_use};
        rgb_o <= use_q[KLAT-1] ? k_rgb : rgb_q[KLAT-1];
        de_o  <= de_q[KLAT-1];
        hs_o  <= hs_q[KLAT-1];
        vs_o  <= vs_q[KLAT-1];
    end
endmodule
