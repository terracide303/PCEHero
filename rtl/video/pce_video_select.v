// pce_video_select.v: shows eight colour bars on the scaler's own raster (910 x 525 clocks, 720 x 480 active) whenever the core gives no picture,
// and switches to the core's picture as soon as the scaler's vertical sync is back. New for PCEHero (owner idea 2026-12-04: "always have the
// colour bars so I know if there is no image or the OSD is not working").
// Why: the scaler's raster is timed by the console. While the core is held in reset (no game loaded) there are no syncs at all, the monitor shows
// nothing, and the menu overlay (which is mixed in after this) has no raster to sit on.
// The raster here is the scaler's (OLINE 910, H_ACT_START 95, H_ACT_W 720, V_ACT_START 39, V_ACT_H 480, HS 831..892 (62 wide, CEA-like), VS 6 lines starting at the line whose hsync starts in line 3, edge together with the hsync leading edge; syncs active low), so
// hdmi_audio_tx and the OSD mixer need no change. The core's picture is taken while its vsync has been seen in the last 2^LOSS_BITS pixel clocks.
module pce_video_select #(
    parameter LOSS_BITS = 20                    // 2^20 clk_pixel = 36.7 ms at 28.571 MHz = about two frames without a vsync -> bars
) (
    input  wire        clk_pixel,
    input  wire [23:0] c_rgb, input wire c_de, c_hs, c_vs, c_row, c_last,   // the core's picture (scaler output)
    output wire [23:0] rgb, output wire de, hs, vs, row, last,
    output wire        fallback                 // 1 = bars are shown
);
    // loss watchdog on the core's vsync (active low): restart on its falling edge
    reg vs_d = 1'b1; reg [LOSS_BITS:0] since = {1'b1, {LOSS_BITS{1'b0}}};   // starts as 'no picture': the bars run from the first clock (2026-12-04: the monitor must not see 36 ms of a sync-less stream first)
    always @(posedge clk_pixel) begin
        vs_d <= c_vs;
        if (vs_d & ~c_vs) since <= 0; else if (!since[LOSS_BITS]) since <= since + 1'b1;
    end
    assign fallback = since[LOSS_BITS];

    // own raster
    reg [9:0] x = 0, y = 0;
    always @(posedge clk_pixel) begin
        if (x == 10'd909) begin x <= 0; y <= (y == 10'd524) ? 10'd0 : y + 1'b1; end else x <= x + 1'b1;
    end
    wire act_x = (x >= 10'd95) && (x < 10'd815);
    wire act_y = (y >= 10'd39) && (y < 10'd519);
    wire [9:0] ax = x - 10'd95;
    reg [23:0] bar;
    always @(*) case (ax / 10'd90)
        0: bar = 24'hFFFFFF; 1: bar = 24'hFFFF00; 2: bar = 24'h00FFFF; 3: bar = 24'h00FF00;
        4: bar = 24'hFF00FF; 5: bar = 24'hFF0000; 6: bar = 24'h0000FF; default: bar = 24'h000000;
    endcase
    wire f_de = act_x & act_y;
    wire f_hs = ~((x >= 10'd831) && (x < 10'd893));
    reg [9:0] y_hs = 0; always @(posedge clk_pixel) if (x == 10'd831) y_hs <= y;     // vsync changes with the hsync leading edge
    wire f_vs = ~((y_hs >= 10'd3) && (y_hs < 10'd9));
    wire f_row = act_y;
    wire f_last = (y == 10'd518);

    assign rgb  = fallback ? (f_de ? bar : 24'd0) : c_rgb;
    assign de   = fallback ? f_de   : c_de;
    assign hs   = fallback ? f_hs   : c_hs;
    assign vs   = fallback ? f_vs   : c_vs;
    assign row  = fallback ? f_row  : c_row;
    assign last = fallback ? f_last : c_last;
endmodule
