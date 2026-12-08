// tb_audio_mix.v: the OSD mixer of pce_audio_mix (GAINS = 1): each level, the main volume, mono ADPCM on both sides, clamping (a loud setting clips, never wraps). The hand-over to the pixel clock
// is part of the test (the checks read audio_l / audio_r on clk_pixel). Prints "AUDIO MIX: PASS" or FAIL.
`timescale 1ns/1ps
module tb_audio_mix;
    reg clk_sys = 0, clk_pix = 0; always #5 clk_sys = ~clk_sys; always #7 clk_pix = ~clk_pix;
    integer cnt = 0; reg tick = 0; always @(posedge clk_pix) begin cnt <= cnt + 1; tick <= (cnt % 20 == 0); end
    reg signed [15:0] psg_l = 0, psg_r = 0, cdda_l = 0, cdda_r = 0, adpcm = 0;
    reg [5:0] g_psg = 16, g_cd = 8, g_ad = 8; reg [6:0] g_main = 16;
    wire [15:0] al, ar;
    pce_audio_mix #(.GAINS(1)) dut (.clk_sys(clk_sys), .psg_l(psg_l), .psg_r(psg_r), .cdda_l(cdda_l), .cdda_r(cdda_r), .adpcm(adpcm), .clk_pixel(clk_pix), .tick(tick),
                                    .g_psg(g_psg), .g_cd(g_cd), .g_adpcm(g_ad), .g_main(g_main), .audio_l(al), .audio_r(ar));
    integer bad = 0;
    task settle; begin repeat (400) @(posedge clk_pix); end endtask
    task chk(input integer wl, input integer wr, input [255:0] what);
        integer gl, gr;
        begin settle; gl = $signed(al); gr = $signed(ar);
            if (gl < wl - 1 || gl > wl + 1 || gr < wr - 1 || gr > wr + 1) begin bad = bad + 1; $display("FAIL: %0s: L %0d want %0d, R %0d want %0d", what, gl, wl, gr, wr); end
        end
    endtask
    initial begin
        psg_l = 1000; psg_r = -800; cdda_l = 2000; cdda_r = 400; adpcm = 500;
        chk(2250, -350, "defaults = PSG 100%, CD 50%, ADPCM 50%, main 100% (the fixed mix of before)");
        g_cd = 0;  chk(1250, -550, "CD audio off");
        g_cd = 8; g_ad = 0; chk(2000, -600, "ADPCM off");
        g_ad = 8; g_psg = 0; chk(1250, 450, "PSG off");
        g_psg = 24; chk(2750, -750, "PSG 150%");
        g_psg = 16; g_cd = 32; g_ad = 32; chk(1000 + 4000 + 1000, -800 + 800 + 1000, "CD 200%, ADPCM 200%");
        g_cd = 8; g_ad = 8; g_main = 32; chk(4500, -700, "main volume 200%");
        g_main = 4; chk(562, -88, "main volume 25%");
        g_main = 16; psg_l = 30000; psg_r = -30000; g_main = 64; chk(32767, -32768, "main 400% clips, does not wrap");
        g_main = 16; psg_l = 32767; psg_r = -32768; cdda_l = 32767; cdda_r = -32768; adpcm = 0; g_cd = 32; chk(32767, -32768, "two loud sources clip");
        if (bad == 0) $display("AUDIO MIX: PASS"); else $display("AUDIO MIX: FAIL");
        $finish;
    end
endmodule
