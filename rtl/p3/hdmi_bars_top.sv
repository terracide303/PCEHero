// hdmi_bars_top.sv: phase 3 bring-up for the Icepi Zero 45F, video output path only (card #10).
// 50 MHz in -> PLL (135 MHz TMDS bit clock, 27 MHz pixel clock, both exact) -> hdl-util HDMI encoder (DVI mode, 480p60,
// VIC 2) -> ECP5 ODDRX1F serializer on the GPDI pins. Eight colour bars. No PC Engine core in it.
// Same structure as MSXHero's fpga/bringup/hdmi_test_top.sv, but with an exact 27/135 MHz PLL (MSXHero's runs 0.28% low).
module hdmi_bars_top (
    input  wire       clk_50,
    output wire [2:0] data_p,     // GPDI data (B, G, R)
    output wire [2:0] data_n,
    output wire       clk_p,
    output wire       clk_n,
    output wire [4:0] led         // active low on the carrier (per MSXHero's notes; not yet checked against the schematic)
);
    wire clk_135, clk_27, locked;
    pll_hdmi pll (.clkin(clk_50), .clkout0(clk_135), .clkout1(clk_27), .locked(locked));
    wire reset = ~locked;

    wire [9:0] cx, cy, frame_width, frame_height, screen_width, screen_height;
    wire [9:0] tmds_internal [2:0];
    reg  [23:0] pattern;                                  // {red, green, blue}
    always @(*) case (cx[9:7])
        3'd0: pattern = 24'hFFFFFF;  3'd1: pattern = 24'hFFFF00;  3'd2: pattern = 24'h00FFFF;  3'd3: pattern = 24'h00FF00;
        3'd4: pattern = 24'hFF00FF;  3'd5: pattern = 24'hFF0000;  3'd6: pattern = 24'h0000FF;  default: pattern = 24'h000000;
    endcase

    hdmi #(.VIDEO_ID_CODE(2), .DVI_OUTPUT(1'b1), .VIDEO_REFRESH_RATE(6000), .AUDIO_RATE(44100), .AUDIO_BIT_WIDTH(16)) hdmi_inst (
        .clk_pixel_x5(clk_135), .clk_pixel(clk_27), .clk_audio(1'b0), .reset(reset), .rgb(pattern),
        .audio_sample_word('{16'd0, 16'd0}), .aspect_16_9(1'b0), .cx(cx), .cy(cy),
        .frame_width(frame_width), .frame_height(frame_height), .screen_width(screen_width), .screen_height(screen_height),
        .tmds_internal(tmds_internal));

    serializer_ecp5 #(.NUM_CHANNELS(3)) serializer (
        .clk_pixel(clk_27), .clk_pixel_x5(clk_135), .reset(reset), .tmds_internal(tmds_internal),
        .tmds_data_p(data_p), .tmds_data_n(data_n), .tmds_clk_p(clk_p), .tmds_clk_n(clk_n));

    // led[0] on = PLL locked; led[1] blinks with the frame counter so a stuck picture is visible
    reg [5:0] frames = 0;
    always @(posedge clk_27) if (cx == 0 && cy == 0) frames <= frames + 1'b1;
    assign led = ~{3'b000, frames[5], locked};
endmodule
