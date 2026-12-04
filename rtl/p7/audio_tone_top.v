// (2026-12-04, T7) Default transmitter settings (VIC 2, no packet cap), CEA-like porches from the scaler/select raster; the sound alternates every 3.1 s between pce_audio_mix and a direct tone path.
// audio_tone_top.v: HDMI sound test for the Icepi Zero 45F, no PC Engine core. Colour bars (pce_video_select with an idle core) and a steady tone through the same
// audio path as phase 5 (pce_audio_mix -> hdmi_audio_tx): left 1000 Hz, right 750 Hz, square wave, about 1/4 of full scale.
// Question it answers: does this monitor play the sound of our HDMI stream at all? Tone = path fine and the game/mix is the problem; silence = HDMI audio signalling
// (or a monitor without speakers). New for PCEHero.
module audio_tone_top (
    input  wire        clk50,
    output wire [4:0]  led,
    output wire [2:0]  gpdi_dp,
    output wire        gpdi_clkp
);
    wire clk_x5, clk_sys, clk_pix, clk_sd, locked;
    pll_p4 pll (.clkin(clk50), .clkout0(clk_x5), .clkout1(clk_sys), .clkout2(clk_pix), .clkout3(clk_sd), .locked(locked));

    reg [15:0] cl = 0, cr = 0; reg sl = 0, sr = 0;
    always @(posedge clk_sys) begin
        if (cl == 16'd21427) begin cl <= 0; sl <= ~sl; end else cl <= cl + 1'b1;      // 42.857143 MHz / (2 x 21428) = 1000 Hz
        if (cr == 16'd28570) begin cr <= 0; sr <= ~sr; end else cr <= cr + 1'b1;      // 42.857143 MHz / (2 x 28571) = 750 Hz
    end
    wire signed [15:0] tone_l = sl ? 16'sd8000 : -16'sd8000;
    wire signed [15:0] tone_r = sr ? 16'sd8000 : -16'sd8000;

    wire [23:0] px_rgb; wire px_de, px_hs, px_vs, px_row, px_last, bars_on;
    pce_video_select vsel (.clk_pixel(clk_pix), .c_rgb(24'd0), .c_de(1'b0), .c_hs(1'b1), .c_vs(1'b1), .c_row(1'b0), .c_last(1'b0),
                           .rgb(px_rgb), .de(px_de), .hs(px_hs), .vs(px_vs), .row(px_row), .last(px_last), .fallback(bars_on));

    wire [15:0] au_l, au_r; wire au_tick, au_clk;
    // Second path for comparison: the tone straight into the transmitter (no pce_audio_mix). The two paths alternate every 3.1 s (led[3] on = direct path).
    reg [27:0] sc = 0; always @(posedge clk_sys) sc <= sc + 1'b1;
    reg sel_m = 0, sel_p = 0; always @(posedge clk_pix) begin sel_m <= sc[27]; sel_p <= sel_m; end
    reg [15:0] dl = 0, dr = 0; always @(posedge clk_pix) if (au_tick) begin dl <= tone_l; dr <= tone_r; end
    wire [15:0] tx_l = sel_p ? dl : au_l, tx_r = sel_p ? dr : au_r;
    pce_audio_mix mix (.clk_sys(clk_sys), .psg_l(tone_l), .psg_r(tone_r), .cdda_l(16'sd0), .cdda_r(16'sd0), .adpcm(16'sd0),
                       .clk_pixel(clk_pix), .tick(au_tick), .audio_l(au_l), .audio_r(au_r));
    hdmi_audio_tx tx (.clk_pixel(clk_pix), .clk_x5(clk_x5), .reset(~locked), .rgb(px_rgb), .de(px_de), .hsync(px_hs), .vsync(px_vs), .row_act(px_row), .last_row(px_last),
                      .audio_l(tx_l), .audio_r(tx_r), .clk_audio_o(au_clk), .audio_tick(au_tick), .data_p(gpdi_dp), .clk_p(gpdi_clkp));
    assign led = {sl, sel_p, bars_on, sr, locked};
endmodule
