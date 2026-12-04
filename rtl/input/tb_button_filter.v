`timescale 1ns/1ps
// pce_button_filter test with small numbers: DEB 4 (16 clk), STUCK 8 (256 clk).
module tb_button_filter;
    reg clk = 0; always #5 clk = ~clk;
    reg pin = 1; wire out;
    pce_button_filter #(.DEB(4), .STUCK(8)) dut (.clk(clk), .in_n(pin), .out(out));
    integer errs = 0;
    task chk(input exp, input [255:0] what); begin if (out !== exp) begin $display("FAIL: %0s (out %b want %b)", what, out, exp); errs = errs + 1; end end endtask
    initial begin
        repeat (60) @(posedge clk);
        chk(0, "idle");
        // a 5-clock glitch is ignored
        pin = 0; repeat (5) @(posedge clk); pin = 1; repeat (40) @(posedge clk); chk(0, "glitch ignored");
        // a real press counts after the debounce time, and ends when released
        pin = 0; repeat (6) @(posedge clk); chk(0, "not yet debounced"); repeat (40) @(posedge clk); chk(1, "press counted");
        pin = 1; repeat (40) @(posedge clk); chk(0, "release");
        // stuck: pressed for good -> dropped after 2^8 clocks, stays dropped, a new press after a release works
        pin = 0; repeat (100) @(posedge clk); chk(1, "pressed (stuck test, early)");
        repeat (500) @(posedge clk); chk(0, "stuck press dropped");
        repeat (500) @(posedge clk); chk(0, "stuck press still dropped");
        pin = 1; repeat (40) @(posedge clk); chk(0, "release after stuck");
        pin = 0; repeat (40) @(posedge clk); chk(1, "new press after stuck works");
        pin = 1; repeat (40) @(posedge clk);
        if (errs == 0) $display("BUTTON FILTER 1: PASS"); else $display("BUTTON FILTER 1: FAIL (%0d)", errs);
        $finish;
    end
endmodule
