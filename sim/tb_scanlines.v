// tb_scanlines.v: two frames of 8 active lines (white), blanking and a vsync pulse in between; with en low every line must come out white, with en high the lines 1, 3, 5, 7 of each frame must be half
// (7F7F7F) and the lines 0, 2, 4, 6 white; en is switched on after the first frame (the first frame checks the pass-through).
`timescale 1ns/1ps
module tb_scanlines;
    reg clk = 0; always #17.5 clk = ~clk;
    reg en = 0, de = 0, vs = 0; reg [23:0] rgb = 24'hFFFFFF; wire [23:0] o;
    pce_scanlines dut (.clk_pixel(clk), .en(en), .rgb_i(rgb), .de_i(de), .vsync_i(vs), .rgb_o(o));
    integer frame, line, x, errs = 0, seen = 0;
    task one_line(input integer ln, input integer expect_dim);
        begin
            de = 1;
            for (x = 0; x < 16; x = x + 1) begin
                @(negedge clk);
                if (o !== (expect_dim ? 24'h7F7F7F : 24'hFFFFFF)) begin errs = errs + 1; $display("ERROR frame %0d line %0d: got %h", frame, ln, o); end
                seen = seen + 1;
            end
            de = 0; repeat (6) @(negedge clk);
        end
    endtask
    initial begin
        repeat (5) @(negedge clk);
        for (frame = 0; frame < 3; frame = frame + 1) begin
            if (frame == 1) en = 1;
            if (frame == 2) begin end
            vs = 1; repeat (4) @(negedge clk); vs = 0; repeat (8) @(negedge clk);
            for (line = 0; line < 8; line = line + 1) one_line(line, en && (line % 2 == 1));
            repeat (10) @(negedge clk);
        end
        $display("SCANLINES: %0d pixels checked, %0d errors -> %s", seen, errs, errs == 0 ? "PASS" : "FAIL");
        $finish;
    end
endmodule
