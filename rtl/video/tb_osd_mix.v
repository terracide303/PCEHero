// tb_osd_mix.v: pce_osd_mix + the real osd_u8g2 on a synthetic 720 x 480 raster (910 clocks per line, active window from clock 95, lines 29..508 of 524).
// The OSD buffer is filled through the module's own byte interface (commands 1 and 2). Checks where the overlay lands.
`timescale 1ns/1ps
module tb_osd_mix;
    reg clk = 0; always #17.5 clk = ~clk;                 // 28.57 MHz
    integer ox = 0, oy = 0;
    always @(posedge clk) begin if (ox == 909) begin ox <= 0; oy <= (oy == 523) ? 0 : oy + 1; end else ox <= ox + 1; end
    wire de_h = ox >= 95 && ox < 815, de_v = oy >= 29 && oy < 509;
    reg de = 0, hs = 1, vs = 1; reg [23:0] rgb = 0;
    always @(posedge clk) begin de <= de_h && de_v; hs <= !(ox >= 16 && ox < 80); vs <= !(oy >= 0 && oy < 6); rgb <= 24'h102030; end
    wire [23:0] rgb_o; wire de_o, hs_o, vs_o; wire [7:0] osd_x, osd_y; wire osd_enable; wire [14:0] osd_color;
    reg strobe = 0, start = 0; reg [7:0] din = 0;
    osd_u8g2 osd (.clk(clk), .reset(1'b0), .data_in_strobe(strobe), .data_in_start(start), .data_in(din), .osd_clk(clk), .osd_enable(osd_enable), .osd_x(osd_x), .osd_y(osd_y), .osd_color(osd_color));
    pce_osd_mix mix (.clk_pixel(clk), .rgb_i(rgb), .de_i(de), .hsync_i(hs), .vsync_i(vs), .rgb_o(rgb_o), .de_o(de_o), .hsync_o(hs_o), .vsync_o(vs_o),
                     .osd_x(osd_x), .osd_y(osd_y), .osd_enable(osd_enable), .osd_color(osd_color));
    task send(input [7:0] b, input is_start); begin @(posedge clk); strobe <= 1; start <= is_start; din <= b; @(posedge clk); strobe <= 0; start <= 0; end endtask
    integer t, c;
    initial begin
        repeat (10) @(posedge clk);
        send(8'd1, 1); send(8'd1, 0);                          // command 1: enable
        for (t = 0; t < 16 * 8; t = t + 1) begin               // command 2 per tile: tile index (0..127: row page * 16 + tile column), then 8 column bytes
            send(8'd2, 1); send(t[7:0], 0);
            for (c = 0; c < 8; c = c + 1) send( ((t * 8 + c) % 2) ? 8'h01 : 8'h00, 0 );   // odd columns: only the top pixel of each 8-pixel page; even columns: nothing
        end
    end
    // measure frame 4: per output line, the number of white (foreground) overlay pixels, and their first and last x; the other overlay pixels are the dark red background of the OSD box
    integer line = 0, x = 0, cnt, first, last, frame = 0, lit_lines = 0, bad = 0, first_line = -1, last_line = -1, minw = 9999, maxw = 0, min_first = 9999, max_last = 0;
    reg vs_o_d = 1, de_o_d = 0;
    always @(posedge clk) begin
        vs_o_d <= vs_o; de_o_d <= de_o;
        if (vs_o_d && !vs_o) begin frame = frame + 1; line = 0; end
        if (de_o) begin
            if (!de_o_d) begin x = 0; cnt = 0; first = -1; last = -1; end
            if (rgb_o == 24'hFFFFFF) begin cnt = cnt + 1; if (first < 0) first = x; last = x; end
            x = x + 1;
        end
        if (de_o_d && !de_o) begin
            if (frame == 4 && cnt > 0) begin
                lit_lines = lit_lines + 1; if (first_line < 0) first_line = line; last_line = line;
                if (cnt < minw) minw = cnt; if (cnt > maxw) maxw = cnt;
                if (!(line >= 128 && line <= 241 && ((line - 128) / 2) % 8 == 0)) bad = bad + 1;
                if (first < min_first) min_first = first; if (last > max_last) max_last = last;
            end
            line = line + 1;
        end
        if (frame == 5) begin
            $display("frame 4: %0d lines with white pixels, first line %0d last line %0d; first white x %0d, last %0d; white pixels per line min %0d max %0d, lines outside the 16 expected: %0d", lit_lines, first_line, last_line, min_first, max_last, minw, maxw, bad);
            // expected: 8 pages, each with its top row lit on both of its 2 output lines = 16 lines; first at output line 2*64 = 128, last at 2*(64+56)+1 = 241
            // expected x range: logical columns 64..191 -> output pixels 180 .. 539 (odd OSD columns only are lit, so first x is in column 65)
            if (lit_lines == 16 && first_line == 128 && last_line == 241 && bad == 0 && minw >= 170 && maxw <= 190) $display("OSD MIX: PASS"); else $display("OSD MIX: FAIL");
            $finish;
        end
    end
    initial begin #400000000 $display("TIMEOUT"); $finish; end
endmodule
