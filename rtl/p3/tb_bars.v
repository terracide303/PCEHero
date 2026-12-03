// tb_bars.v: checks the serializer. Samples data channel 0 (blue) on both edges of the 135 MHz clock, rebuilds the 10-bit TMDS words
// (LSB first, 5 clocks per pixel), and compares them with the encoder's words (one pixel later). Also checks data_n = ~data_p.
`timescale 1ps/1ps
module tb_bars;
    reg clk_50 = 0; always #10000 clk_50 = ~clk_50;
    wire [2:0] dp, dn; wire cp, cn; wire [4:0] led;
    hdmi_bars_top dut (.clk_50(clk_50), .data_p(dp), .data_n(dn), .clk_p(cp), .clk_n(cn), .led(led));
    wire clk135 = dut.clk_135;
    reg [9:0] hist [0:3]; reg [9:0] w0, w1, w2;
    reg [3:0] hb; reg [9:0] sh = 0; integer nbits = 0, words = 0, nbad = 0, ph; integer m [0:4]; initial for (ph = 0; ph < 5; ph = ph + 1) m[ph] = 0;
    reg [9:0] ref0, ref1, ref2;           // encoder word of the last three pixels
    // capture the encoder word at every pixel clock
    always @(posedge dut.clk_27) begin ref2 <= ref1; ref1 <= ref0; ref0 <= dut.tmds_internal[9:0]; end
    // rising edge = bit 0, falling edge = bit 1 of each pair; shift in LSB first
    reg b0;
    always @(posedge clk135) begin #1800 b0 = dp[0]; end          // sample in the middle of each half cycle
    reg b1;
    always @(negedge clk135) begin
        #1800 b1 = dp[0];
        if (dn[0] !== ~dp[0]) nbad = nbad + 1;
        sh = {b1, b0, sh[9:2]};    // two new bits at the top; a word is complete every 5 pairs
        nbits = nbits + 1;
        if (dut.locked && nbits > 500) begin
            words = words + 1;
            if (sh === ref0 || sh === ref1 || sh === ref2) m[nbits % 5] = m[nbits % 5] + 1;
        end
    end
    initial begin
        #4000000000;           // 4 ms: past PLL lock, a few hundred lines
        $display("pairs checked %0d (per phase %0d)  rebuilt word = an encoder word, by phase: %0d %0d %0d %0d %0d   n != ~p errors %0d", words, words / 5, m[0], m[1], m[2], m[3], m[4], nbad);
        $finish;
    end
endmodule
