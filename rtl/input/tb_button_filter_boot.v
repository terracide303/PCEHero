`timescale 1ns/1ps
// pce_button_filter: a button already held at power-on is ignored until released once.
module tb_button_filter_boot;
    reg clk = 0; always #5 clk = ~clk;
    reg pin = 0; wire out;
    pce_button_filter #(.DEB(4), .STUCK(8)) dut (.clk(clk), .in_n(pin), .out(out));
    integer errs = 0;
    task chk(input exp, input [255:0] what); begin if (out !== exp) begin $display("FAIL: %0s (out %b want %b)", what, out, exp); errs = errs + 1; end end endtask
    initial begin
        repeat (100) @(posedge clk); chk(0, "held at boot is ignored");
        pin = 1; repeat (60) @(posedge clk); chk(0, "released");
        pin = 0; repeat (60) @(posedge clk); chk(1, "press after the first release works");
        if (errs == 0) $display("BUTTON FILTER 2: PASS"); else $display("BUTTON FILTER 2: FAIL (%0d)", errs);
        $finish;
    end
endmodule
