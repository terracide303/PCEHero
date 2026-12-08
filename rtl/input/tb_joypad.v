// tb_joypad.v: the pad protocol of joypad.v as the console reads it (SEL = JOY_OUT[0], CLR = JOY_OUT[1]), against MiSTer's TurboGrafx16.sv input_block:
//  * 2 buttons: SEL = 0 reads {Run, Select, II, I}, SEL = 1 reads {Left, Down, Right, Up} (active low), CLR high reads 0000
//  * Turbo Tap off: P2 is never reached; on: every SEL rising edge steps to the next port (P1, P2, then empty)
//  * 6 buttons: CLR rising edge toggles high_buttons; with it set SEL = 0 reads ~{VI, V, IV, III} and SEL = 1 reads 1111; the next scan is a normal one again
//  * 2 turbo: III/IV press I/II every 4 scans, V/VI every 2 scans, I/II still press
// Prints "JOYPAD: PASS" or FAIL.
`timescale 1ns/1ps
module tb_joypad;
    reg clk = 0; always #5 clk = ~clk;
    reg sel = 0, clr = 0;
    reg [7:0] p1 = 8'h00, p2 = 8'h00; reg [3:0] t1 = 0, t2 = 0; reg turbo_en = 0, six = 0, tap_en = 0;
    wire [3:0] joy_in;
    joypad #(.MULTITAP(1)) dut (.clk(clk), .joy_out_sel(sel), .joy_out_clr(clr), .p1(p1), .p2(p2), .p1_turbo(t1), .p2_turbo(t2), .turbo_en(turbo_en), .six(six), .tap_en(tap_en), .joy_in(joy_in));
    integer bad = 0;
    task chk(input [3:0] got, input [3:0] want, input [255:0] what); begin if (got !== want) begin bad = bad + 1; $display("FAIL: %0s: got %b want %b", what, got, want); end end endtask
    task tick; begin repeat (4) @(posedge clk); end endtask
    // one normal scan as a game does it: CLR pulse, then SEL = 0 read (buttons), SEL = 1 read (d-pad)
    reg [3:0] r0, r1;
    task scan; begin clr = 1; sel = 0; tick; clr = 0; tick; r0 = joy_in; sel = 1; tick; r1 = joy_in; sel = 0; tick; end endtask
    reg [3:0] a0, a1, b0, b1, c0, c1;
    integer i;
    initial begin
        #100;
        // ---- 2 buttons
        p1 = 8'b1010_0110;                                 // run, ii, right, down pressed ({run, select, ii, i, left, down, right, up} = 1,0,1,0, 0,1,1,0)
        scan; chk(r0, 4'b0101, "P1 buttons SEL=0 ({run,select,ii,i} low = pressed)"); chk(r1, 4'b1001, "P1 d-pad SEL=1");
        clr = 1; tick; chk(joy_in, 4'b0000, "CLR high reads 0000"); clr = 0;
        // ---- tap off: the real read sequence of a multitap game (CLR + SEL high, then CLR low: port 0 d-pad; SEL low: buttons; SEL high again: would be port 1)
        p2 = 8'hFF;
        clr = 1; sel = 1; tick; clr = 0; tick; a1 = joy_in; sel = 0; tick; a0 = joy_in; sel = 1; tick; b1 = joy_in; sel = 0; tick; b0 = joy_in;
        chk(a1, 4'b1001, "tap off: port 0 d-pad"); chk(a0, 4'b0101, "tap off: port 0 buttons"); chk(b1, 4'b1001, "tap off: the second SEL edge does not reach P2 (d-pad)"); chk(b0, 4'b0101, "tap off: ... (buttons)");
        // ---- tap on: P1 then P2 then empty ports
        tap_en = 1;
        clr = 1; sel = 1; tick; clr = 0; tick; a1 = joy_in; sel = 0; tick; a0 = joy_in; sel = 1; tick; b1 = joy_in; sel = 0; tick; b0 = joy_in; sel = 1; tick; c1 = joy_in; sel = 0; tick; c0 = joy_in;
        chk(a1, 4'b1001, "tap on: port 0 d-pad"); chk(a0, 4'b0101, "tap on: port 0 buttons"); chk(b1, 4'b0000, "tap on: port 1 d-pad (P2 all pressed)"); chk(b0, 4'b0000, "tap on: port 1 buttons");
        chk(c1, 4'b1111, "tap on: port 2 d-pad (empty)"); chk(c0, 4'b1111, "tap on: port 2 buttons (empty)");
        tap_en = 0; p2 = 8'h00; sel = 0;
        // ---- 6 buttons: t = {VI, V, IV, III}; III and VI pressed
        six = 1; t1 = 4'b1001; p1 = 8'b0000_0001;           // up pressed
        scan; a0 = r0; a1 = r1;                              // the first scan after enabling: high_buttons toggles at the CLR edge -> this one reads the extras
        // after the CLR rising edge of the scan above high_buttons is 1: SEL = 0 -> ~t, SEL = 1 -> 1111
        chk(a0, 4'b0110, "6 buttons: extras ~{VI,V,IV,III} with VI and III pressed"); chk(a1, 4'b1111, "6 buttons: SEL=1 reads 1111 in the extra scan");
        scan; chk(r0, 4'b1111, "6 buttons: next scan is a normal one (nothing pressed in buttons)"); chk(r1, 4'b1110, "6 buttons: normal scan d-pad (up pressed)");
        scan; chk(r0, 4'b0110, "6 buttons: and the extras again");
        six = 0; scan; chk(r0, 4'b1111, "6 buttons off: normal scans only"); scan; chk(r0, 4'b1111, "6 buttons off, again"); chk(r1, 4'b1110, "6 buttons off: d-pad");
        // ---- turbo: V (t1[2]) presses I every 2 scans, III (t1[0]) every 4 scans
        turbo_en = 1; t1 = 4'b0100; p1 = 8'h00;
        a0 = 0; for (i = 0; i < 8; i = i + 1) begin scan; if (r0[0] === 1'b0) a0 = a0 + 1; end
        if (a0 < 3 || a0 > 5) begin bad = bad + 1; $display("FAIL: turbo V should press I on about half of the scans: %0d of 8", a0); end
        t1 = 4'b0000; p1 = 8'b0001_0000;                     // plain I still presses
        scan; scan; chk(r0, 4'b1110, "turbo: plain I still presses");
        turbo_en = 0;
        if (bad == 0) $display("JOYPAD: PASS"); else $display("JOYPAD: FAIL");
        $finish;
    end
endmodule
