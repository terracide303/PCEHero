// audio_tone_ours_top.v (T6b): the T6 design (audio_tone_mux_top.v) with sel fixed to 1: ONLY PCEHero's hdmi_audio_tx is sent, on the raster of the unmodified hdl-util hdmi.sv (910 x 525).
// Why: in T6 the monitor also saw hdl-util's stream every other window and may have kept its sound settings (info frames, clock regeneration) from it, so T6 does not prove that our
// transmitter alone is accepted. Plays = our transmitter is fine and the raster generator (pce_video_select / scaler) is what spoils the sound; silent = our transmitter needs something that hdl-util's stream gives.
// audio_tone_ours_top.v (T6): which part is silent, our transmitter or our raster generator? Bars + tone at 910 x 525, 28.571 MHz. New for PCEHero.
// Two transmitters run side by side on the SAME raster (the one made by the unmodified hdl-util hdmi.sv with frame width 910, which played in T5):
//   sel = 0 (first 4.7 s): the TMDS words of hdl-util itself
//   sel = 1 (next 4.7 s):  the TMDS words of PCEHero's hdmi_audio_tx (default parameters, VIC 2, no packet cap), fed with the sync signals made from hdl-util's counters
// and so on, through ONE serializer (the words are switched before it). led[3] on = ours.
// Reading: tone in both windows = our transmitter is fine and the raster generator (pce_video_select / the scaler) is what the monitor refuses;
//          tone only in the hdl-util windows = our transmitter, as the tools build it, makes a stream the monitor does not accept for sound (in simulation it is bit-identical to hdl-util);
//          silence in both = something else (the windows' switching itself).
module audio_tone_ours_top (
    input  wire        clk50,
    output wire [4:0]  led,
    output wire [2:0]  gpdi_dp,
    output wire        gpdi_clkp
);
    wire clk_x5, clk_sys, clk_pix, clk_sd, locked;
    pll_p4 pll (.clkin(clk50), .clkout0(clk_x5), .clkout1(clk_sys), .clkout2(clk_pix), .clkout3(clk_sd), .locked(locked));
    wire [9:0] cx, cy, fw, fh, sw, sh; wire [29:0] tmds_h;
    reg [14:0] bl = 0, br = 0; reg bsl = 0, bsr = 0;
    always @(posedge clk_pix) begin
        if (bl == 15'd14285) begin bl <= 0; bsl <= ~bsl; end else bl <= bl + 1'b1;        // 28.571 MHz / (2 x 14286) = 1000 Hz
        if (br == 15'd19047) begin br <= 0; bsr <= ~bsr; end else br <= br + 1'b1;        // 28.571 MHz / (2 x 19048) = 750 Hz
    end
    reg [25:0] acc = 0; reg clk_audio = 0;
    always @(posedge clk_pix) begin acc <= acc + 26'd112743; clk_audio <= acc[25]; end      // 2^26 x 48000 / 28.571e6
    reg [15:0] wl = 0, wr = 0; reg ca_d = 0;
    always @(posedge clk_pix) begin
        ca_d <= clk_audio;
        if (ca_d != clk_audio) begin wl <= bsl ? 16'd8000 : 16'hE0C0; wr <= bsr ? 16'd8000 : 16'hE0C0; end
    end
    reg [23:0] pat;
    always @(*) case (cx[9:7])
        3'd0: pat = 24'hFFFFFF;  3'd1: pat = 24'hFFFF00;  3'd2: pat = 24'h00FFFF;  3'd3: pat = 24'h00FF00;
        3'd4: pat = 24'hFF00FF;  3'd5: pat = 24'hFF0000;  3'd6: pat = 24'h0000FF;  default: pat = 24'h000000;
    endcase
    hdmi_910 #(.VIDEO_ID_CODE(2), .DVI_OUTPUT(1'b0), .VIDEO_REFRESH_RATE(5994), .AUDIO_RATE(48000), .AUDIO_BIT_WIDTH(16),
               .VENDOR_NAME({"PCEHero", 8'd0}), .PRODUCT_DESCRIPTION({"PC Engine FPGA", 16'd0})) hdmi_i
        (.clk_pixel_x5(clk_x5), .clk_pixel(clk_pix), .clk_audio(clk_audio), .reset(~locked), .rgb(pat), .audio_sample_word({wr, wl}), .aspect_16_9(1'b0),
         .cx(cx), .cy(cy), .frame_width(fw), .frame_height(fh), .screen_width(sw), .screen_height(sh), .tmds_internal(tmds_h));

    // our transmitter on the same raster
    wire de = (cx < 10'd720) && (cy < 10'd480);
    wire hs = ~((cx >= 10'd736) && (cx < 10'd798));
    wire vs = ~((cy >= 10'd489) && (cy < 10'd495));
    wire row_act = (cy == 10'd524) || (cy < 10'd479);
    wire last_row = (cy == 10'd479);
    wire [29:0] tmds_o; wire au_tick, au_clk;
    reg [15:0] dl = 0, dr = 0; always @(posedge clk_pix) if (au_tick) begin dl <= bsl ? 16'd8000 : 16'hE0C0; dr <= bsr ? 16'd8000 : 16'hE0C0; end
    hdmi_audio_tx #(.WITH_SER(1'b0)) tx (.clk_pixel(clk_pix), .clk_x5(clk_x5), .reset(~locked), .rgb(pat), .de(de), .hsync(hs), .vsync(vs), .row_act(row_act), .last_row(last_row),
                                         .audio_l(dl), .audio_r(dr), .clk_audio_o(au_clk), .audio_tick(au_tick), .data_p(), .clk_p(), .tmds_o(tmds_o));

    reg [27:0] sc = 0; always @(posedge clk_pix) sc <= sc + 1'b1;       // 2^27 / 28.571 MHz = 4.7 s per window
    wire sel = 1'b1;      // T6b: ours only, no switching
    reg [29:0] tmds_m = 0; always @(posedge clk_pix) tmds_m <= sel ? tmds_o : tmds_h;
    serializer_ecp5_snes #(.NUM_CHANNELS(3)) ser (.clk_pixel(clk_pix), .clk_pixel_x5(clk_x5), .reset(~locked), .tmds_internal(tmds_m), .tmds(gpdi_dp), .tmds_clock(gpdi_clkp));
    assign led = {bsl, sel, 1'b0, bsr, locked};
endmodule
