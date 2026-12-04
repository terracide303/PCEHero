`timescale 1ns/1ps
// Bench 2: the transmitter as it is on the board. PCEHero's hdmi_audio_tx is fed by pce_video_select's actual raster (910 x 525, CEA-like porches); the unmodified hdl-util
// hdmi.sv (frame width patched to 910, reference) runs on its own counters, released from reset so that its (cx, cy) = (0, 0) lands on our active start (x 95, y 39).
// Compares the TMDS words of both on every clock and prints where they differ.
module tb_cmp2;
    reg clk = 0; always #17.5 clk = ~clk;
    reg reset = 1, rrst = 1;
    wire [23:0] px_rgb; wire px_de, px_hs, px_vs, px_row, px_last, bars_on;
    pce_video_select #(.LOSS_BITS(4)) vsel (.clk_pixel(clk), .c_rgb(24'd0), .c_de(1'b0), .c_hs(1'b1), .c_vs(1'b1), .c_row(1'b0), .c_last(1'b0),
                                            .rgb(px_rgb), .de(px_de), .hs(px_hs), .vs(px_vs), .row(px_row), .last(px_last), .fallback(bars_on));
    reg [15:0] al = 16'h1111, ar = 16'h2222;
    wire clk_audio_o, audio_tick;
    wire [15:0] asw [1:0]; assign asw[0] = al; assign asw[1] = ar;
    always @(posedge clk) if (audio_tick) begin al <= al + 16'd37; ar <= ar + 16'd91; end
    wire [9:0] cx, cy, fw, fh, sw, sh; wire [9:0] t_ref [2:0]; wire [9:0] t_dut [2:0];
    `REFMOD #(.VIDEO_ID_CODE(2), .DVI_OUTPUT(1'b0), .VIDEO_REFRESH_RATE(5994), .AUDIO_RATE(48000), .AUDIO_BIT_WIDTH(16),
           .VENDOR_NAME({"PCEHero", 8'd0}), .PRODUCT_DESCRIPTION({"PC Engine FPGA", 16'd0}), .SOURCE_DEVICE_INFORMATION(8'h00)) ref_i
        (.clk_pixel_x5(1'b0), .clk_pixel(clk), .clk_audio(clk_audio_o), .reset(rrst), .rgb(px_rgb), .audio_sample_word(asw), .aspect_16_9(1'b0),
         .cx(cx), .cy(cy), .frame_width(fw), .frame_height(fh), .screen_width(sw), .screen_height(sh), .tmds_internal(t_ref));
    hdmi_audio_tx `DUTP dut
        (.clk_pixel(clk), .clk_x5(1'b0), .reset(rrst), .rgb(px_rgb), .de(px_de), .hsync(px_hs), .vsync(px_vs), .row_act(px_row), .last_row(px_last),
         .audio_l(al), .audio_r(ar), .clk_audio_o(clk_audio_o), .audio_tick(audio_tick), .data_p(), .clk_p());
    assign t_dut[0] = dut.tmds_o[9:0]; assign t_dut[1] = dut.tmds_o[19:10]; assign t_dut[2] = dut.tmds_o[29:20];   // the serializer's input = the TMDS words
    integer bad_other = 0; integer n = 0, bad = 0, aligned = 0, misal = 0; integer shown = 0; integer lcnt [0:524]; integer lfirst [0:524]; integer lastx [0:524]; integer li; initial for (li = 0; li < 525; li = li + 1) begin lcnt[li] = 0; lfirst[li] = -1; lastx[li] = -1; end
    always @(posedge clk) begin
        n <= n + 1;
        if (!rrst && vsel.x == 10'd94 && vsel.y == 10'd39 && !aligned) aligned <= 1;
        if (!rrst && n > 3 * 910 * 525) begin
            if (cx != ((vsel.x + 32'd910 - 32'd95) % 32'd910)) misal = misal + 1;
            if (t_ref[0] !== t_dut[0] || t_ref[1] !== t_dut[1] || t_ref[2] !== t_dut[2]) begin
                bad = bad + 1; if (!(((vsel.y == 3 || vsel.y == 9) && vsel.x >= 831 && vsel.x <= 836) || (vsel.y == 519 && vsel.x >= 85 && vsel.x <= 97))) bad_other = bad_other + 1; lcnt[vsel.y] = lcnt[vsel.y] + 1; if (lfirst[vsel.y] < 0) lfirst[vsel.y] = vsel.x; lastx[vsel.y] = vsel.x;
                if (0) begin shown = shown + 1; $display("DIFF x %0d y %0d (ref cx %0d cy %0d) ref %h %h %h dut %h %h %h", vsel.x, vsel.y, cx, cy, t_ref[0], t_ref[1], t_ref[2], t_dut[0], t_dut[1], t_dut[2]); end
            end
        end
    end
    initial begin
        repeat (6) @(posedge clk); reset = 0;
        // release the reference when our raster is one clock before x 95 of line 39 (its first clock after release is cx 0)
        wait (vsel.x == 10'd`RELX && vsel.y == 10'd39 && n > 2000);
        @(posedge clk); rrst = 0;
        repeat (5 * 910 * 525) @(posedge clk);
        for (li = 0; li < 525; li = li + 1) if (lcnt[li] > 0) $display("line %0d: %0d differing clocks, x from %0d to %0d", li, lcnt[li], lfirst[li], lastx[li]);
        $display("clocks %0d, misaligned clocks %0d, differing TMDS clocks %0d, of them outside the two known spots: %0d", n, misal, bad, bad_other);
        // known spots: the vsync edge (ours changes with the hsync leading edge, hdl-util at the line start), and hdl-util's preamble/guard before a line that does not exist
        if (bad_other == 0 && misal == 0) $display("HDMI TX COMPARE 2: PASS"); else $display("HDMI TX COMPARE 2: FAIL");
        $finish;
    end
endmodule
