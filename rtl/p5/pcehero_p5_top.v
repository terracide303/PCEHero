// pcehero_p5_top.v: phase 5 top for the IcePi Zero 45F: the game comes from the SD card, picked in the on-screen menu of the FPGA Companion (the board's MCU).
//   MCU --SPI--> pce_companion (SYS, HID, OSD, SDC targets; SD card engine) --bytes--> rom_sdram_wrap (stream loader, SDRAM, ROM adapter) --> core (VHDL)
//   core video --> pce_scaler (in the VHDL part) --> pce_osd_mix (menu overlay) --> hdmi_audio_tx --> HDMI (video and sound); MCU gamepad bits --> pce_pads --> joypad --> core
// New glue, written after MiSTle-Dev/snescore's snestang_top.v; the pins are those of its icepi-zero-xl pin file.
module pcehero_p5_top (
    input  wire        clk50,
    input  wire        s0_n, s1_n,                  // buttons, active low: s0 = reset, s1 = menu
    output wire [4:0]  led,
    output wire        uart_tx,
    output wire [2:0]  gpdi_dp,
    output wire        gpdi_clkp,
    // SD card
    output wire        sdclk,
    inout  wire        sdcmd,
    inout  wire [3:0]  sddat,
    // FPGA Companion (MCU)
    input  wire        mcu_din, mcu_clk, mcu_ss,
    output wire        mcu_dout, mcu_intn,
    // SDRAM
    output wire        O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n,
    inout  wire [15:0] IO_sdram_dq,
    output wire [12:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba, O_sdram_dqm
);
    wire clk_x5, clk_sys, clk_pix, clk_sd, locked;
    pll_p4 pll (.clkin(clk50), .clkout0(clk_x5), .clkout1(clk_sys), .clkout2(clk_pix), .clkout3(clk_sd), .locked(locked));

    // the two board buttons through a debounce and stuck-button guard (rtl/input/pce_button_filter.v): a button that stays pressed (as on the Tang Nano) is dropped after 12.5 s
    wire s0_p, s1_p;
    pce_button_filter f_s0 (.clk(clk_sys), .in_n(s0_n), .out(s0_p));
    pce_button_filter f_s1 (.clk(clk_sys), .in_n(s1_n), .out(s1_p));
    wire menu_ac, menu_scan;
    wire resetn = locked & ~s0_p;

    // ---- companion: SD card, menu, pads ----
    wire [7:0] st_data; wire st_valid, st_loading, st_loaded; wire [23:0] rom_bytes;
    wire [11:0] joy1, joy2; wire system_reset;
    wire        osd_enable; wire [14:0] osd_color; wire [7:0] osd_x, osd_y;
    pce_companion companion (
        .clk(clk_sys), .resetn(resetn),
        .sd_clk(sdclk), .sd_cmd(sdcmd), .sd_dat(sddat),
        .mcu_din(mcu_din), .mcu_dout(mcu_dout), .mcu_clk(mcu_clk), .mcu_ss(mcu_ss), .mcu_intn(mcu_intn), .mcu_spare(1'b0),
        .osd_clk(clk_pix), .osd_enable(osd_enable), .osd_x(osd_x), .osd_y(osd_y), .osd_color(osd_color),
        .cd_strobe(), .cd_start(), .cd_data_to_cd(), .cd_data_from_cd(8'h00), .cd_int(1'b0),
        .buttons({s1_p, s0_p}), .joy1_btns(joy1), .joy2_btns(joy2), .system_reset(system_reset), .menu_ac(menu_ac), .menu_scan(menu_scan),
        .dout(st_data), .dout_valid(st_valid), .loading(st_loading), .rom_bytes(rom_bytes), .loaded(st_loaded));

    // ROM size: ROM_SZ for the core is the size in 64 KB units (what MiSTer does too); the core's own address mangling then makes 384 KB, 768 KB and 2.5 MB HuCards
    // (ABABCCCC and so on) come out right. The adapter's mask is only the next power of two, minus one: the core never asks beyond the image.
    wire [23:0] sz1 = rom_bytes - 24'd1;
    wire [23:0] sz2 = sz1 | (sz1 >> 1); wire [23:0] sz3 = sz2 | (sz2 >> 2); wire [23:0] sz4 = sz3 | (sz3 >> 4);
    wire [23:0] sz5 = sz4 | (sz4 >> 8); wire [23:0] mask24 = sz5 | (sz5 >> 16);
    wire [21:0] mask = mask24[21:0];

    // ---- ROM in the SDRAM ----
    wire        rom_rd, rom_rdy, ld_done, st_ovf;
    wire [21:0] rom_a, ld_addr;
    wire [7:0]  rom_do;
    rom_sdram_wrap rom (.clk_sys(clk_sys), .rom_rd(rom_rd), .rom_a(rom_a), .mask(mask), .rom_do(rom_do), .rom_rdy(rom_rdy),
                        .clk(clk_sd), .resetn(resetn), .ld_src_addr(ld_addr), .ld_src_data(16'h0000), .ld_done(ld_done),
                        .stream_mode(1'b1), .st_loading(st_loading), .st_valid(st_valid), .st_data(st_data), .st_overflow(st_ovf),
                        .O_sdram_clk(O_sdram_clk), .O_sdram_cke(O_sdram_cke), .O_sdram_cs_n(O_sdram_cs_n), .O_sdram_cas_n(O_sdram_cas_n),
                        .O_sdram_ras_n(O_sdram_ras_n), .O_sdram_wen_n(O_sdram_wen_n), .IO_sdram_dq(IO_sdram_dq), .O_sdram_addr(O_sdram_addr),
                        .O_sdram_ba(O_sdram_ba), .O_sdram_dqm(O_sdram_dqm));
    reg ld_m = 0, ld_s = 0; always @(posedge clk_sys) begin ld_m <= ld_done; ld_s <= ld_m; end
    // the core runs when a game is loaded, the OSD has not asked for a reset and nothing is being streamed
    wire hold = ~ld_s | system_reset | st_loading;

    // ---- pads ----
    wire [1:0] joy_out; wire [3:0] joy_in; wire [7:0] p1, p2; wire [3:0] t1, t2;
    pce_pads pads1 (.joy(joy1), .pad(p1), .turbo(t1));
    pce_pads pads2 (.joy(joy2), .pad(p2), .turbo(t2));
    joypad #(.MULTITAP(1)) joypad (.clk(clk_sys), .joy_out_sel(joy_out[0]), .joy_out_clr(joy_out[1]), .p1(p1), .p2(p2), .p1_turbo(t1), .p2_turbo(t2), .turbo_en(1'b0), .six(1'b0), .tap_en(1'b1), .joy_in(joy_in));

    // ---- core, picture ----
    wire [23:0] c_rgb, px_rgb, mx_rgb; wire c_de, c_hs, c_vs, c_row, c_last, px_de, px_hs, px_vs, mx_de, mx_hs, mx_vs, px_row, px_last; wire signed [15:0] psg_l, psg_r; wire bars_on;
    pcehero_p5_core core (.clk(clk_sys), .clk_pix(clk_pix), .locked(locked), .hold(hold), .led(led), .uart_tx(uart_tx),
                          .px_rgb(c_rgb), .px_de(c_de), .px_hs(c_hs), .px_vs(c_vs), .px_row(c_row), .px_last(c_last), .psg_l(psg_l), .psg_r(psg_r), .joy_out(joy_out), .joy_in(joy_in),
                          .rom_rd(rom_rd), .rom_a(rom_a), .rom_do(rom_do), .rom_rdy(rom_rdy), .rom_sz(rom_bytes[23:16]));
    // While the core is held (no game yet, or the menu asked for a reset) its raster counters still run and make a few vsync pulses in the first milliseconds after power-up; the selector
    // must not take those for a picture (it would switch to the core's raster and, 36 ms later, back to the bars: a disturbance at power-up that silenced the HDMI sound in the tone tests).
    reg ok_m = 1'b0, core_ok = 1'b0; always @(posedge clk_pix) begin ok_m <= ~hold; core_ok <= ok_m; end
    // colour bars on the same raster whenever the core gives no picture (no game loaded, core held in reset): proves HDMI and the menu overlay work without a game
    // 2026-12-06: the raster never stops now (pce_scaler runs free with colour bars when no console feeds it), so no source switch is needed; pce_video_select is no longer used here.
    assign px_rgb = c_rgb; assign px_de = c_de; assign px_hs = c_hs; assign px_vs = c_vs; assign px_row = c_row; assign px_last = c_last; assign bars_on = 1'b0;
    // CRT scanlines (menu toggle): every second output line is dimmed; rtl/video/pce_scanlines.v
    wire [23:0] sl_rgb;
    pce_scanlines scan (.clk_pixel(clk_pix), .en(menu_scan), .rgb_i(px_rgb), .de_i(px_de), .vsync_i(px_vs), .rgb_o(sl_rgb));
    pce_osd_mix osd_mix (.clk_pixel(clk_pix), .rgb_i(sl_rgb), .de_i(px_de), .hsync_i(px_hs), .vsync_i(px_vs), .rgb_o(mx_rgb), .de_o(mx_de), .hsync_o(mx_hs), .vsync_o(mx_vs),
                         .osd_x(osd_x), .osd_y(osd_y), .osd_enable(osd_enable), .osd_color(osd_color));
    // ---- sound: PSG mixed (pce_audio_mix), 48 kHz, into the HDMI data islands (hdmi_audio_tx)
    wire [15:0] au_l, au_r; wire au_tick, au_clk;
`ifdef PCEHERO_TONE
    // debug build only (TONE=1 in build_p5.sh): a steady 1 kHz square wave is added through the ADPCM input (half level on both sides), to tell a silent PSG from a rejected HDMI audio stream
    reg [15:0] tcnt = 0; reg tsq = 0; always @(posedge clk_sys) if (tcnt == 16'd21427) begin tcnt <= 0; tsq <= ~tsq; end else tcnt <= tcnt + 1'b1;
    wire signed [15:0] tone = tsq ? 16'sd12000 : -16'sd12000;
`else
    wire signed [15:0] tone = 16'sd0;
`endif
    pce_audio_mix mix (.clk_sys(clk_sys), .psg_l(psg_l), .psg_r(psg_r), .cdda_l(16'sd0), .cdda_r(16'sd0), .adpcm(tone),
                       .clk_pixel(clk_pix), .tick(au_tick), .audio_l(au_l), .audio_r(au_r));
    hdmi_audio_tx tx (.clk_pixel(clk_pix), .clk_x5(clk_x5), .reset(~locked), .rgb(mx_rgb), .de(mx_de), .hsync(mx_hs), .vsync(mx_vs), .row_act(px_row), .last_row(px_last),
                      .audio_l(au_l), .audio_r(au_r), .clk_audio_o(au_clk), .audio_tick(au_tick), .data_p(gpdi_dp), .clk_p(gpdi_clkp));
endmodule
