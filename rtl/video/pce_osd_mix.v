// pce_osd_mix.v: lays the FPGA Companion's on-screen display (mistle/osd_u8g2.v: 128 x 64 pixels, one bit each, shown at columns 64..191 and rows 64..127 of a
// 256 x 240 picture) over the 720 x 480 raster of pce_scaler. New code. It counts the pixels of the active window itself (from de and vsync), so it does not
// depend on the scaler's internals. One OSD column covers 720/256 = 2.8 output pixels (x * 91 >> 8), one OSD row two output lines (y >> 1).
// The OSD module reads its pixel bit from the column of the PREVIOUS clock (a registered byte), so the overlay is one output pixel late; the enable is delayed
// the same way. Colour from the OSD is bgr555; output is rgb888. Two clocks of latency in total for rgb, de, hsync and vsync.
module pce_osd_mix (
    input  wire        clk_pixel,
    input  wire [23:0] rgb_i,
    input  wire        de_i, hsync_i, vsync_i,
    output reg  [23:0] rgb_o,
    output reg         de_o, hsync_o, vsync_o,
    // to osd_u8g2
    output wire [7:0]  osd_x,
    output wire [7:0]  osd_y,
    input  wire        osd_enable,
    input  wire [14:0] osd_color
);
    reg [9:0] n = 0, m = 0; reg de_d = 0, vs_d = 1;
    reg [23:0] rgb_1; reg de_1, hs_1, vs_1;
    always @(posedge clk_pixel) begin
        de_d <= de_i; vs_d <= vsync_i;
        if (de_i) n <= (de_d) ? n + 1'b1 : 10'd0;                  // pixel number in the line: 0 on the first pixel of the active window
        if (de_d && !de_i) m <= m + 1'b1;                           // a line is done
        if (vs_d && !vsync_i) m <= 10'd0;                           // vsync starts: new frame
        rgb_1 <= rgb_i; de_1 <= de_i; hs_1 <= hsync_i; vs_1 <= vsync_i;
    end
    // At stage 1 (the clock in which rgb_1 holds pixel k) n equals k: n was loaded at the same clock edge as rgb_1 (0 on the first pixel of a line).
    wire [18:0] xm = n * 10'd91;           // (n * 91) >> 8
    assign osd_x = xm[15:8];
    assign osd_y = m[8:1];                  // two output lines per OSD row
    reg en_r1 = 0, en_3 = 0; reg [14:0] col_3; reg [23:0] rgb_2; reg de_2, hs_2, vs_2;
    always @(posedge clk_pixel) begin
        // stage 2: osd_color/osd_enable belong to the pixel now in rgb_1
        en_r1 <= osd_enable; col_3 <= osd_color;
        rgb_2 <= rgb_1; de_2 <= de_1; hs_2 <= hs_1; vs_2 <= vs_1;
        // stage 3: the overlay replaces the picture where the (delayed) enable is on
        en_3 <= en_r1;
        de_o <= de_2; hsync_o <= hs_2; vsync_o <= vs_2;
        rgb_o <= (en_3 && de_2) ? { col_3[4:0], col_3[4:2], col_3[9:5], col_3[9:7], col_3[14:10], col_3[14:12] } : rgb_2;
    end
endmodule
