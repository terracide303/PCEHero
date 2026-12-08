// tb_hdmi_audio.v (with -DREAL: the raster comes from raster.txt, written by tb_scaler_dump.vhd from the real pce_scaler, instead of the built-in stand-in): hdmi_audio_tx on a stand-in for the scaler's raster (910 clocks per line, 525 lines, active 720 x 480, hsync and vsync low during their pulses),
// audio from pce_audio_mix with test tones (left = a ramp, right = another ramp). Dumps the three TMDS words per pixel clock for tools/check_hdmi_audio.py.
`timescale 1ps/1ps
module ODDRX1F (input D0, D1, SCLK, RST, output Q); assign Q = D0; endmodule          // stand-in for the ECP5 primitive (the serializer is not looked at here)
module tb_hdmi_audio;
    parameter FRAMES = 3;
    parameter HS_TO_DE = 0;
    reg clk = 0; always #17500 clk = ~clk;                    // 28.571 MHz pixel clock
    reg clk5 = 0; always #3500 clk5 = ~clk5;
    reg clks = 0; always #11667 clks = ~clks;                  // 42.857 MHz system clock
    reg reset = 1; initial #200000 reset = 0;
    integer f;
    integer x = 0, y = 0;
    reg de = 0, hs = 1, vs = 1, row_act = 0, last_row = 0; reg [23:0] rgb = 0;
`ifdef REAL
    integer rf, rn; reg [4:0] bits5; reg [23:0] rg;
    initial rf = $fopen("raster.txt", "r");
    reg [39:0] word;
    always @(posedge clk) begin
        rn = $fscanf(rf, "%b %h\n", bits5, rg);
        if (rn == 2) begin de <= bits5[4]; hs <= bits5[3]; vs <= bits5[2]; row_act <= bits5[1]; last_row <= bits5[0]; rgb <= rg; end
        else begin $display("raster file ended"); $fclose(f); $finish; end
    end
`else
    always @(posedge clk) begin
        x <= (x == 909) ? 0 : x + 1;
        if (x == 909) y <= (y == 524) ? 0 : y + 1;
        de <= (x >= 100 && x < 820) && (y >= 39 && y < 519);
        rgb <= (x >= 100 && x < 820) ? {x[7:0], y[7:0], 8'h55} : 24'd0;
        hs <= !(x >= 20 && x < 84);
        vs <= !(y >= 0 && y < 6);
        row_act <= (y >= 39 && y < 519);
        last_row <= (y == 518);
    end
`endif
    wire [15:0] al, ar; wire tick, clk_audio;
    reg signed [15:0] psg_l = 0, psg_r = 0; integer n = 0;
    always @(posedge clks) begin n <= n + 1; if (n % 1800 == 0) begin psg_l <= psg_l + 1; psg_r <= psg_r + 3; end end        // a new value every 1800 sys clocks (42 us), slower than the 20.8 us sample period
    pce_audio_mix #(.PSG_SHIFT(0), .CDDA_SHIFT(15), .ADPCM_SHIFT(15)) mix (.clk_sys(clks), .psg_l(psg_l), .psg_r(psg_r), .cdda_l(16'sd0), .cdda_r(16'sd0), .adpcm(16'sd0),
                                                                           .clk_pixel(clk), .tick(tick), .audio_l(al), .audio_r(ar));
    hdmi_audio_tx #(.HS_TO_DE(HS_TO_DE)) dut (.clk_pixel(clk), .clk_x5(clk5), .reset(reset), .rgb(rgb), .de(de), .hsync(hs), .vsync(vs), .row_act(row_act), .last_row(last_row),
                       .audio_l(al), .audio_r(ar), .clk_audio_o(clk_audio), .audio_tick(tick), .data_p(), .clk_p());
    initial f = $fopen("tmds.txt", "w");
    always @(posedge clk) if (!reset) $fwrite(f, "%0d %0d %03x %03x %03x %0d%0d%0d\n", x, y, dut.tmds_internal[9:0], dut.tmds_internal[19:10], dut.tmds_internal[29:20], de, hs, vs);
    initial begin #(64'd16721250000 * FRAMES + 300000); $fclose(f); $finish; end
endmodule
