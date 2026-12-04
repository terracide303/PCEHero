// pce_button_filter.v: debounce and "stuck button" guard for a board push button (active low pin), new for PCEHero.
// Owner (2026-12-04): on the Tang Nano the button could stay stuck pressed. The MCU toggles the menu on every press of the menu button and resets itself
// when the reset button is held for 2 s, so a button that reads "pressed" for good would be a permanent fault.
//   - debounce: the pin must hold a new value for 2^DEB clk cycles before it counts (24 ms at 42.857 MHz with DEB = 20)
//   - held at power-on: if the pin is already low when the first sample is taken, it is ignored until it has been seen released once
//   - stuck: a press that lasts more than 2^STUCK cycles (12.5 s with STUCK = 29) is dropped (reported released) until the pin goes high and the button is armed again
// out = 1 while the button counts as pressed.
module pce_button_filter #(parameter DEB = 20, parameter STUCK = 29) (
    input  wire clk,
    input  wire in_n,                          // the pin, low = pressed
    output wire out
);
    reg [1:0] s = 2'b11;
    always @(posedge clk) s <= {s[0], in_n};
    wire p = ~s[1];
    reg [DEB:0] cnt = 0;
    reg init = 1'b1;                           // first DEB cycles: just take the pin as it is
    reg stable = 1'b0, armed = 1'b0;
    reg [STUCK:0] held = 0;
    always @(posedge clk) begin
        if (init) begin
            cnt <= cnt + 1'b1; stable <= p; armed <= ~p;
            if (cnt[DEB]) begin init <= 1'b0; cnt <= 0; end
        end else begin
            if (p == stable) cnt <= 0;
            else begin cnt <= cnt + 1'b1; if (cnt[DEB]) begin stable <= p; cnt <= 0; end end
            if (!stable) armed <= 1'b1;
            if (stable && armed) begin held <= held + 1'b1; if (held[STUCK]) begin armed <= 1'b0; held <= 0; end end
            else held <= 0;
        end
    end
    assign out = stable & armed & ~init;
endmodule
