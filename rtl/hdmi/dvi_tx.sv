// dvi_tx.sv: DVI/HDMI video-only transmitter, new for PCEHero. Three hdl-util TMDS encoders (blue carries hsync and vsync in the
// control periods) and the ECP5 serializer from MiSTle-Dev/snescore (rtl/hdmi/serializer_ecp5_snes.sv). No data islands, no audio (audio is phase 5). clk_x5 = 5 x clk_pixel, phase-locked.
module dvi_tx (
    input  wire        clk_pixel,
    input  wire        clk_x5,
    input  wire        reset,
    input  wire [23:0] rgb,        // {red, green, blue}
    input  wire        de,
    input  wire        hsync,      // as on the cable (480p: low during the pulse)
    input  wire        vsync,
    output wire [2:0]  data_p,     // single-ended: the pads are LVCMOS33D in the pin file, the N pin of each pair follows
    output wire        clk_p
);
    wire [9:0] tmds_internal [2:0];
    wire [2:0] mode = de ? 3'd1 : 3'd0;                // 1 = video data, 0 = control
    tmds_channel #(.CN(0)) ch_b (.clk_pixel(clk_pixel), .video_data(rgb[7:0]),   .data_island_data(4'd0), .control_data({vsync, hsync}), .mode(mode), .tmds(tmds_internal[0]));
    tmds_channel #(.CN(1)) ch_g (.clk_pixel(clk_pixel), .video_data(rgb[15:8]),  .data_island_data(4'd0), .control_data(2'b00),          .mode(mode), .tmds(tmds_internal[1]));
    tmds_channel #(.CN(2)) ch_r (.clk_pixel(clk_pixel), .video_data(rgb[23:16]), .data_island_data(4'd0), .control_data(2'b00),          .mode(mode), .tmds(tmds_internal[2]));
    serializer_ecp5_snes #(.NUM_CHANNELS(3)) ser (.clk_pixel(clk_pixel), .clk_pixel_x5(clk_x5), .reset(reset), .tmds_internal(tmds_internal),
                                                  .tmds(data_p), .tmds_clock(clk_p));
endmodule
