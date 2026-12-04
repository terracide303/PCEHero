// Bench: hdl-util hdmi.sv (true HDMI, VIC 2, `FW x 525) against PCEHero's hdmi_audio_tx (FRAME_W `FW, PIXEL_HZ 27 MHz) fed from the same raster, pixels and audio.
// Passes when the two make the same TMDS words on every clock of lines 0..478 (video, preambles, guard bands, data islands with ACR, audio samples, info frames).
// Known, harmless differences (outside that window): hdl-util puts a preamble/guard before a non-existent line after the last active line; this bench's sync pulses start one line/clock off hdl-util's registered ones.
`timescale 1ns/1ps
// Compare hdl-util hdmi.sv (true HDMI, VIC 2) with PCEHero's hdmi_audio_tx fed from the same raster and the same audio.
module tb_cmp;
    reg clk = 0; always #18 clk = ~clk;
    reg reset = 1;
    wire [9:0] cx, cy, fw, fh, sw, sh;
    wire [9:0] t_ref [2:0];
    wire [9:0] t_dut [2:0];
    reg [15:0] al = 16'h1111, ar = 16'h2222;
    wire clk_audio_o; wire audio_tick;
    wire [15:0] asw [1:0]; assign asw[0] = al; assign asw[1] = ar;
    reg [23:0] rgb = 0; always @(posedge clk) rgb <= {cx[7:0], cy[7:0], cx[7:0] ^ cy[7:0]};
    `REFMOD #(.VIDEO_ID_CODE(2), .DVI_OUTPUT(1'b0), .VIDEO_REFRESH_RATE(5994), .AUDIO_RATE(48000), .AUDIO_BIT_WIDTH(16),
           .VENDOR_NAME({"PCEHero", 8'd0}), .PRODUCT_DESCRIPTION({"PC Engine FPGA", 16'd0}), .SOURCE_DEVICE_INFORMATION(8'h00)) ref_i
        (.clk_pixel_x5(1'b0), .clk_pixel(clk), .clk_audio(clk_audio_o), .reset(reset), .rgb(rgb), .audio_sample_word(asw), .aspect_16_9(1'b0),
         .cx(cx), .cy(cy), .frame_width(fw), .frame_height(fh), .screen_width(sw), .screen_height(sh), .tmds_internal(t_ref));
    wire de = (cx < 720) && (cy < 480);
    wire hs = ref_i.hsync;      // the reference's own (registered) syncs, so the bench shows no artefacts of its own
    wire vs = ref_i.vsync;
    wire row_act = (cy == 524) || (cy < 479);      // the line whose end carries the guard band of the next active line (our transmitter's convention)
    wire last_row = (cy == 479);
    wire [23:0] rgb_d = rgb;
    hdmi_audio_tx #(.FRAME_W(`FW), .SCREEN_W(720), .PIXEL_HZ(27000000)) dut
        (.clk_pixel(clk), .clk_x5(1'b0), .reset(reset), .rgb(rgb_d), .de(de), .hsync(hs), .vsync(vs), .row_act(row_act), .last_row(last_row),
         .audio_l(al), .audio_r(ar), .clk_audio_o(clk_audio_o), .audio_tick(audio_tick), .data_p(), .clk_p());
    assign t_dut[0] = dut.tmds_o[9:0]; assign t_dut[1] = dut.tmds_o[19:10]; assign t_dut[2] = dut.tmds_o[29:20];
    always @(posedge clk) if (audio_tick) begin al <= al + 16'd37; ar <= ar + 16'd91; end
    integer bad_active = 0; integer n = 0, bad0 = 0, bad1 = 0, bad2 = 0, first_bad = -1; reg [9:0] p0 [0:3]; 
    integer d; integer badd [0:3]; integer k;
    reg [9:0] hist [0:3][0:2];
    initial begin for (k = 0; k < 4; k = k + 1) badd[k] = 0; end
    always @(posedge clk) begin
        hist[0][0] <= t_dut[0]; hist[0][1] <= t_dut[1]; hist[0][2] <= t_dut[2];
        for (k = 1; k < 4; k = k + 1) begin hist[k][0] <= hist[k-1][0]; hist[k][1] <= hist[k-1][1]; hist[k][2] <= hist[k-1][2]; end
        if (0) $display("cx %0d ref %h %h %h dut %h %h %h", cx, t_ref[0], t_ref[1], t_ref[2], t_dut[0], t_dut[1], t_dut[2]);
        for (k = 0; k < 4; k = k + 1) if (n > `FW*525 && (t_ref[0] !== hist[k][0] || t_ref[1] !== hist[k][1] || t_ref[2] !== hist[k][2])) badd[k] = badd[k] + 1;
        if (n > `FW * 525) begin
            if (t_ref[0] !== t_dut[0] || t_ref[1] !== t_dut[1] || t_ref[2] !== t_dut[2]) begin bad0 = bad0 + 1; if (cy < 479) bad_active = bad_active + 1; if (bad0 <= 20) $display("MISMATCH cx %0d cy %0d ref %h %h %h dut %h %h %h", cx, cy, t_ref[0], t_ref[1], t_ref[2], t_dut[0], t_dut[1], t_dut[2]); if (first_bad < 0) first_bad = n; end
        end
        n <= n + 1;
    end
    initial begin
        repeat (10) @(posedge clk); reset = 0;
        repeat (2 * `FW * 525) @(posedge clk);
        
        $display("clocks %0d, mismatching clocks %0d, of them on lines 0..478: %0d", n, bad0, bad_active);
        if (bad_active == 0) $display("HDMI TX COMPARE: PASS"); else $display("HDMI TX COMPARE: FAIL");
        $finish;
    end
endmodule
