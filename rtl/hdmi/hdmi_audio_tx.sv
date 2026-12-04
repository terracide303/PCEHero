// hdmi_audio_tx.sv: HDMI transmitter with audio for the PCEHero raster (the scaler's own 910-clock line), new for PCEHero. dvi_tx.sv plus data islands.
// The packet logic (video and data-island guard bands and preambles, island placement, packet picker and assembler) is hdl-util's hdmi.sv `true_hdmi_output` branch
// (rtl/hdmi/hdmi.sv, MIT / Apache-2.0, Sameer Puri), reduced to what is needed and fed from the scaler's raster instead of its own counters:
//   - cx, the position counter, is derived from DE: cx = 0 on the first active pixel of a line, free-running with the line length FRAME_W (the scaler's line length is constant)
//   - row_act = the line the scaler is on will carry active pixels (the preamble and guard before them depend on it); last_row = it is the last of them (picture end = start of the info frames)
//   - hsync and vsync come from the scaler (carried in the control periods and in the islands)
// Audio: 48 kHz stereo, 16 bit. clk_audio is made here from clk_pixel with a phase accumulator (the audio clock regeneration packet measures the real ratio, so
// the exact pixel clock does not matter). audio_l / audio_r are in the clk_pixel domain and must be stable around the clk_audio edge: use pce_audio_mix.v (it hands them over).
module hdmi_audio_tx #(
    parameter int FRAME_W      = 910,        // clocks per line
    parameter int SCREEN_W     = 720,
    parameter longint PIXEL_HZ = 28571428,
    parameter int AUDIO_RATE   = 48000,
    parameter int VIDEO_ID_CODE = 2,         // only for the AVI info frame (720x480p)
    parameter int PKT_CAP      = 18,         // most packets per line (the spec formula allows 4 at FRAME_W 910; the standard 858 line carries 3)
    parameter bit WITH_SER     = 1'b1        // 0 = no serializer inside, data_p/clk_p stay low; the TMDS words are on tmds_o (to share one serializer with another source)
) (
    input  wire        clk_pixel,
    input  wire        clk_x5,
    input  wire        reset,
    input  wire [23:0] rgb,
    input  wire        de, hsync, vsync,
    input  wire        row_act, last_row,
    input  wire [15:0] audio_l, audio_r,
    output wire        clk_audio_o,
    output reg         audio_tick,       // high for one clk_pixel, the clock after each edge of clk_audio: change audio_l / audio_r only then (pce_audio_mix.v does)
    output wire [2:0]  data_p,
    output wire        clk_p,
    output wire [29:0] tmds_o                // the three 10-bit TMDS words, channel 0 in the low bits (what the serializer takes)
);
    // ---- 48 kHz audio clock from the pixel clock (as snescore's snes2hdmi: msb of a phase accumulator)
    localparam int ACC_W = $clog2(PIXEL_HZ + AUDIO_RATE);
    localparam [ACC_W-1:0] ACC_INC = ((ACC_W*2)'(AUDIO_RATE) <<< ACC_W) / PIXEL_HZ;
    reg [ACC_W-1:0] aclk_acc = 0; reg clk_audio = 0;
    initial audio_tick = 0;
    always @(posedge clk_pixel) begin aclk_acc <= aclk_acc + ACC_INC; clk_audio <= aclk_acc[ACC_W-1]; audio_tick <= (clk_audio != aclk_acc[ACC_W-1]); end
    assign clk_audio_o = clk_audio;
    wire [15:0] audio_sample_word [1:0];
    assign audio_sample_word[0] = audio_l; assign audio_sample_word[1] = audio_r;

    // ---- position
    reg de_d = 0; reg [9:0] cx_r = 0;
    wire [9:0] cx = (de & ~de_d) ? 10'd0 : cx_r;
    always @(posedge clk_pixel) begin
        de_d <= de;
        cx_r <= (cx == FRAME_W - 1) ? 10'd0 : cx + 1'b1;
    end
    wire video_field_end = (cx == SCREEN_W - 1) && last_row;

    // ---- guard bands, preambles, data islands (hdl-util hdmi.sv)
    localparam int MAX_PACKETS = ((FRAME_W - SCREEN_W) - 2 - 8 - 12 - 2 - 2 - 8) / 32;
    localparam int NUM_PACKETS = MAX_PACKETS > PKT_CAP ? PKT_CAP : MAX_PACKETS;
    reg video_data_period = 0, video_guard = 1, video_preamble = 0;
    wire di_inst = NUM_PACKETS > 0 && cx >= SCREEN_W + 10 && cx < SCREEN_W + 10 + NUM_PACKETS * 32;
    wire packet_enable = di_inst && ((cx + SCREEN_W + 22) & 31) == 0;
    reg di_guard = 0, di_preamble = 0, di_period = 0;
    reg [2:0] mode = 3'd2; reg [23:0] video_data = 24'd0; reg [5:0] control_data = 6'd0; reg [11:0] data_island_data = 12'd0;
    wire [23:0] header; wire [55:0] sub [3:0]; wire [4:0] packet_pixel_counter; wire [8:0] packet_data;
    packet_picker #(.VIDEO_ID_CODE(VIDEO_ID_CODE), .VIDEO_RATE(PIXEL_HZ), .IT_CONTENT(1'b1), .AUDIO_RATE(AUDIO_RATE), .AUDIO_BIT_WIDTH(16),
                    .VENDOR_NAME({"PCEHero", 8'd0}), .PRODUCT_DESCRIPTION({"PC Engine FPGA", 16'd0}), .SOURCE_DEVICE_INFORMATION(8'h00))
        picker (.clk_pixel(clk_pixel), .clk_audio(clk_audio), .reset(reset), .video_field_end(video_field_end), .packet_enable(packet_enable),
                .packet_pixel_counter(packet_pixel_counter), .audio_sample_word(audio_sample_word), .aspect_16_9(1'b0), .header(header), .sub(sub));
    packet_assembler assembler (.clk_pixel(clk_pixel), .reset(reset), .data_island_period(di_period), .header(header), .sub(sub), .packet_data(packet_data), .counter(packet_pixel_counter));
    always @(posedge clk_pixel) begin
        if (reset) begin
            video_data_period <= 0; video_guard <= 1; video_preamble <= 0; di_guard <= 0; di_preamble <= 0; di_period <= 0;
            mode <= 3'd2; video_data <= 24'd0; control_data <= 6'd0; data_island_data <= 12'd0;
        end else begin
            video_data_period <= de;
            video_guard    <= cx >= FRAME_W - 2 && row_act;
            video_preamble <= cx >= FRAME_W - 10 && cx < FRAME_W - 2 && row_act;
            di_guard    <= NUM_PACKETS > 0 && ((cx >= SCREEN_W + 8 && cx < SCREEN_W + 10) || (cx >= SCREEN_W + 10 + NUM_PACKETS * 32 && cx < SCREEN_W + 10 + NUM_PACKETS * 32 + 2));
            di_preamble <= NUM_PACKETS > 0 && cx >= SCREEN_W && cx < SCREEN_W + 8;
            di_period   <= di_inst;
            mode <= di_guard ? 3'd4 : di_period ? 3'd3 : video_guard ? 3'd2 : video_data_period ? 3'd1 : 3'd0;
            video_data <= rgb;
            control_data <= {{1'b0, di_preamble}, {1'b0, video_preamble || di_preamble}, {vsync, hsync}};
            data_island_data[11:4] <= packet_data[8:1];
            data_island_data[3] <= 1'b1;                 // hdl-util: cx != 0 (always true inside an island)
            data_island_data[2] <= packet_data[0];
            data_island_data[1:0] <= {vsync, hsync};
        end
    end
    wire [9:0] tmds_internal [2:0];
    genvar i;
    generate for (i = 0; i < 3; i = i + 1) begin: ch
        tmds_channel #(.CN(i)) tc (.clk_pixel(clk_pixel), .video_data(video_data[i*8+7:i*8]), .data_island_data(data_island_data[i*4+3:i*4]), .control_data(control_data[i*2+1:i*2]),
                                   .mode(mode), .tmds(tmds_internal[i]));
    end endgenerate
    assign tmds_o = {tmds_internal[2], tmds_internal[1], tmds_internal[0]};
    generate if (WITH_SER) begin: g_ser
        serializer_ecp5_snes #(.NUM_CHANNELS(3)) ser (.clk_pixel(clk_pixel), .clk_pixel_x5(clk_x5), .reset(reset), .tmds_internal(tmds_internal), .tmds(data_p), .tmds_clock(clk_p));
    end else begin: g_noser
        assign data_p = 3'b000; assign clk_p = 1'b0;
    end endgenerate
endmodule
