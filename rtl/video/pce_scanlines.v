// pce_scanlines.v: CRT scanlines, between the scaler and the menu overlay. The scaler draws every console line on two output lines; with `en` set the second line of each pair is dimmed
// (half brightness), so a flat panel shows the dark gaps between lines of a CRT. Off: the picture passes through unchanged. New code for PCEHero.
// The line number is counted here (the scaler does not hand it out): the parity goes to 0 on the rising edge of vsync (the vertical blanking, so the first active line is line 0), and flips at the
// end of every active line (de falling). Combinational on the colour, so the other signals keep their timing.
module pce_scanlines (
    input  wire        clk_pixel,
    input  wire        en,
    input  wire [23:0] rgb_i,
    input  wire        de_i, vsync_i,
    output wire [23:0] rgb_o
);
    reg de_d = 1'b0, vs_d = 1'b0, odd = 1'b0;
    always @(posedge clk_pixel) begin
        de_d <= de_i; vs_d <= vsync_i;
        if (vsync_i & ~vs_d) odd <= 1'b0;
        else if (de_d & ~de_i) odd <= ~odd;
    end
    wire dim = en & odd;
    assign rgb_o = dim ? {1'b0, rgb_i[23:17], 1'b0, rgb_i[15:9], 1'b0, rgb_i[7:1]} : rgb_i;
endmodule
