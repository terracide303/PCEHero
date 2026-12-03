// pce_pads.v: the FPGA Companion's joystick bits (hid.v: 12 bits, snescore's button order: 0 B, 1 Y, 2 Select, 3 Start, 4 Up, 5 Down, 6 Left, 7 Right, 8 A, 9 X, 10 L, 11 R)
// into the byte joypad.v wants: {run, select, ii, i, left, down, right, up} (low nibble = {left, down, right, up}), plus turbo III..VI from X, Y, L, R.
// Mapping chosen here (not taken from a reference): I = A (right button), II = B (bottom button), Select = Select, Run = Start.
module pce_pads (
    input  wire [11:0] joy,
    output wire [7:0]  pad,
    output wire [3:0]  turbo
);
    assign pad   = { joy[3], joy[2], joy[0], joy[8], joy[6], joy[5], joy[7], joy[4] };   // {run, select, ii, i, left, down, right, up}
    assign turbo = { joy[11], joy[10], joy[1], joy[9] };                                  // {VI, V, IV, III}
endmodule
