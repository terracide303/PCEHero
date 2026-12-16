// audio_tone_h910_top.v (T5): the unmodified hdl-util transmitter with ONE change, the line length 858 -> 910 clocks (made by sed in build_audio_tone_h910.sh), at 28.571 MHz:
// the raster of phases 3 to 8 (910 x 525) without any PCEHero transmitter code. Decides whether the owner's monitor rejects the 910 raster itself (silent) or our hdmi_audio_tx has a bug that
// shows only at 910 (plays). Same bars + tone as audio_tone_std285_top.v.
// audio_tone_h910_top.v: HDMI sound test with the STANDARD raster (CEA 720x480p60, 858 x 525, unmodified hdl-util hdmi.sv, VIC 2) but at OUR pixel clock 28.571 MHz (x5 = 142.857 MHz),
// the one difference from audio_tone_std_top.v (27 MHz, which the owner's monitor played). Tells whether the pixel clock or our raster shape stops the monitor's sound.
// (original header follows) HDMI sound test at the STANDARD timing: CEA 720x480p60, 27 MHz pixel clock, 858 x 525, the unmodified hdl-util hdmi.sv (true HDMI, VIC 2),
// colour bars + tone (left 1000 Hz, right 750 Hz, square, 8000/32768 of full scale). No PC Engine core. New for PCEHero.
// Counterpart of audio_tone_top.v (our raster, 28.571 MHz, 910 x 525), which the owner's monitor did NOT play on 2026-12-04 although it plays HDMI sound normally.
// In simulation the two transmitters make bit-identical streams at 858 x 525 (see docs/dev/BOARD-DAY.md section 16), so this build tells whether the timing is the difference.
module audio_tone_h910_top (
    input  wire        clk50,
    output wire [4:0]  led,
    output wire [2:0]  gpdi_dp,
    output wire        gpdi_clkp
);
    wire clk_135, clk_27, clk_sys, clk_sd, locked;      // clk_135 = 142.857 MHz and clk_27 = 28.571 MHz here (names kept from the 27 MHz version)
    pll_p4 pll (.clkin(clk50), .clkout0(clk_135), .clkout1(clk_sys), .clkout2(clk_27), .clkout3(clk_sd), .locked(locked));
    wire [9:0] cx, cy, fw, fh, sw, sh; wire [29:0] tmds;     // after sv2v the array ports of hdmi.sv are packed vectors, element 0 in the low bits
    reg [14:0] bl = 0, br = 0; reg bsl = 0, bsr = 0;
    always @(posedge clk_27) begin
        if (bl == 15'd14285) begin bl <= 0; bsl <= ~bsl; end else bl <= bl + 1'b1;        // 28.571 MHz / (2 x 14286) = 1000 Hz
        if (br == 15'd19047) begin br <= 0; bsr <= ~bsr; end else br <= br + 1'b1;        // 28.571 MHz / (2 x 19048) = 750 Hz
    end
    // 48 kHz audio clock from the pixel clock: msb of a phase accumulator (as hdmi_audio_tx does)
    reg [25:0] acc = 0; reg clk_audio = 0;
    always @(posedge clk_27) begin acc <= acc + 26'd112743; clk_audio <= acc[25]; end      // 2^26 x 48000 / 28.571e6
    reg [15:0] wl = 0, wr = 0; reg ca_d = 0;
    always @(posedge clk_27) begin
        ca_d <= clk_audio;
        if (ca_d != clk_audio) begin wl <= bsl ? 16'd8000 : 16'hE0C0; wr <= bsr ? 16'd8000 : 16'hE0C0; end    // -8000 = 0xE0C0
    end
    reg [23:0] pat;
    always @(*) case (cx[9:7])
        3'd0: pat = 24'hFFFFFF;  3'd1: pat = 24'hFFFF00;  3'd2: pat = 24'h00FFFF;  3'd3: pat = 24'h00FF00;
        3'd4: pat = 24'hFF00FF;  3'd5: pat = 24'hFF0000;  3'd6: pat = 24'h0000FF;  default: pat = 24'h000000;
    endcase
    hdmi_910 #(.VIDEO_ID_CODE(2), .DVI_OUTPUT(1'b0), .VIDEO_REFRESH_RATE(5994), .AUDIO_RATE(48000), .AUDIO_BIT_WIDTH(16),
           .VENDOR_NAME({"PCEHero", 8'd0}), .PRODUCT_DESCRIPTION({"PC Engine FPGA", 16'd0})) hdmi_i
        (.clk_pixel_x5(clk_135), .clk_pixel(clk_27), .clk_audio(clk_audio), .reset(~locked), .rgb(pat), .audio_sample_word({wr, wl}), .aspect_16_9(1'b0),
         .cx(cx), .cy(cy), .frame_width(fw), .frame_height(fh), .screen_width(sw), .screen_height(sh), .tmds_internal(tmds));
    serializer_ecp5_snes #(.NUM_CHANNELS(3)) ser (.clk_pixel(clk_27), .clk_pixel_x5(clk_135), .reset(~locked), .tmds_internal(tmds), .tmds(gpdi_dp), .tmds_clock(gpdi_clkp));
    assign led = {bsl, 1'b0, 1'b0, bsr, locked};
endmodule
