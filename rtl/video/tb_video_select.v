`timescale 1ns/1ps
// Test of pce_video_select: (1) core silent -> bars with the scaler's raster numbers; (2) a core picture with vsync -> passes through; (3) core stops again -> bars.
module tb_video_select;
    reg clk = 0; always #5 clk = ~clk;
    reg [23:0] c_rgb = 24'h123456; reg c_de = 0, c_hs = 1, c_vs = 1, c_row = 0, c_last = 0;
    wire [23:0] rgb; wire de, hs, vs, row, last, fallback;
    pce_video_select #(.LOSS_BITS(12)) dut (.clk_pixel(clk), .c_rgb(c_rgb), .c_de(c_de), .c_hs(c_hs), .c_vs(c_vs), .c_row(c_row), .c_last(c_last),
                                            .rgb(rgb), .de(de), .hs(hs), .vs(vs), .row(row), .last(last), .fallback(fallback));
    integer errs = 0;
    integer nde = 0, nhs = 0, nvs = 0, lines_de = 0, line_len = 0, first = 1; reg hs_d = 1, vs_d = 1, de_d = 0;
    integer hs_w = 0, hs_wmax = 0, de_w = 0, de_wmax = 0, y = 0, vs_lines = 0; integer cols_ok = 0;
    task measure(input integer clocks);
        integer i;
        begin
            nde = 0; hs_wmax = 0; de_wmax = 0; hs_w = 0; de_w = 0; lines_de = 0;
            for (i = 0; i < clocks; i = i + 1) begin
                @(posedge clk);
                if (de) nde = nde + 1;
                if (!hs) hs_w = hs_w + 1; else begin if (hs_w > hs_wmax) hs_wmax = hs_w; hs_w = 0; end
                if (de) de_w = de_w + 1; else begin if (de_w > de_wmax) de_wmax = de_w; if (de_w > 0) lines_de = lines_de + 1; de_w = 0; end
            end
        end
    endtask
    initial begin
        // 1: silent core. Two full frames (2 x 910 x 525 = 955500 clocks) after the loss timeout
        repeat (6000) @(posedge clk);
        if (!fallback) begin $display("FAIL: no fallback after the core went silent"); errs = errs + 1; end
        measure(2 * 910 * 525);
        if (hs_wmax != 62) begin $display("FAIL: hsync width %0d, want 62", hs_wmax); errs = errs + 1; end
        if (de_wmax != 720) begin $display("FAIL: active width %0d, want 720", de_wmax); errs = errs + 1; end
        if (lines_de != 2 * 480) begin $display("FAIL: %0d active lines in two frames, want 960", lines_de); errs = errs + 1; end
        if (nde != 2 * 480 * 720) begin $display("FAIL: %0d active pixels, want %0d", nde, 2 * 480 * 720); errs = errs + 1; end
        // bars: first active pixel white, the middle of bar 5 red, the last bar black
        begin : bars
            integer k; reg w, r, b;
            w = 0; r = 0; b = 0;
            for (k = 0; k < 910 * 525; k = k + 1) begin
                @(posedge clk);
                if (de && rgb == 24'hFFFFFF) w = 1;
                if (de && rgb == 24'hFF0000) r = 1;
                if (de && rgb == 24'h000000) b = 1;
            end
            if (!(w && r && b)) begin $display("FAIL: bars missing (white %0d red %0d black %0d)", w, r, b); errs = errs + 1; end
        end
        // 2: the core comes back: a vsync pulse every 2000 clocks, its own colour
        c_de = 1; c_hs = 0;
        repeat (3) begin @(posedge clk); c_vs = 0; repeat (100) @(posedge clk); c_vs = 1; repeat (1900) @(posedge clk); end
        if (fallback) begin $display("FAIL: still fallback while the core has vsync"); errs = errs + 1; end
        if (rgb !== 24'h123456 || de !== 1'b1 || hs !== 1'b0) begin $display("FAIL: core picture not passed through"); errs = errs + 1; end
        // 3: the core stops
        c_vs = 1; repeat (6000) @(posedge clk);
        if (!fallback) begin $display("FAIL: no fallback after the core stopped again"); errs = errs + 1; end
        if (errs == 0) $display("VIDEO SELECT: PASS"); else $display("VIDEO SELECT: FAIL (%0d)", errs);
        $finish;
    end
endmodule
