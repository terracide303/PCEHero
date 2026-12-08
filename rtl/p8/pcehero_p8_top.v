// pcehero_p8_top.v: phase 8 = phase 6 plus the Arcade Card (a copy of pcehero_p6_top.v: the 22-bit external RAM address, the two-port RAM client, the card switched on by the MCU's ENABLE bit 1). Needs `-DPCEHERO_BSRAM_4MB` for the controller. Header of phase 6 follows.
// pcehero_p8_top.v: phase 6 top for the IcePi Zero 45F: phase 5 plus the CD unit: the CD RAM in the SDRAM (rom_ram_sdram_wrap8), the MCU's CD drive link (cd_spi, SPI target 5),
// CD_EN from the MCU (cd_spi command 4; switched off again whenever a HuCard / System Card image streams in). Derived from pcehero_p5_top.v, whose header follows.
// pcehero_p5_top.v: phase 5 top for the IcePi Zero 45F: the game comes from the SD card, picked in the on-screen menu of the FPGA Companion (the board's MCU).
//   MCU --SPI--> pce_companion (SYS, HID, OSD, SDC targets; SD card engine) --bytes--> rom_sdram_wrap (stream loader, SDRAM, ROM adapter) --> core (VHDL)
//   core video --> pce_scaler (in the VHDL part) --> pce_osd_mix (menu overlay) --> hdmi_audio_tx --> HDMI (video and sound); MCU gamepad bits --> pce_pads --> joypad --> core
// New glue, written after MiSTle-Dev/snescore's snestang_top.v; the pins are those of its icepi-zero-xl pin file.
module pcehero_p8_top (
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

    wire menu_ac, menu_scan, menu_bars, menu_tap, menu_over, menu_border, menu_sp64; wire [5:0] menu_gp, menu_gc, menu_ga; wire [6:0] menu_gm; wire [1:0] menu_pad;
    wire [23:0] c_rgb; wire c_de, c_hs, c_vs, c_kphase, c_kuse; wire [8:0] c_kprev, c_kown, c_knext;
    wire resetn = locked & s0_n;

    // ---- companion: SD card, menu, pads ----
    wire [7:0] st_data; wire st_valid, st_loading, st_loaded; wire [23:0] rom_bytes;
    wire [11:0] joy1, joy2; wire system_reset;
    wire        osd_enable; wire [14:0] osd_color; wire [7:0] osd_x, osd_y;
    wire cd_strobe, cd_start, cd_int; wire [7:0] cd_to, cd_from;
    // The MCU's interrupt line carries no CD requests (the firmware polls the CD link every millisecond anyway): with them on, the menu button was dead while the System Card ran
    // (phase 6 board test 2026-12-07). Build with -DPCEHERO_CDIRQ (VDEF env) to get them back.
`ifdef PCEHERO_CDIRQ
    wire cd_int_mcu = cd_int;
`else
    wire cd_int_mcu = 1'b0;
`endif
    pce_companion companion (
        .clk(clk_sys), .resetn(resetn),
        .sd_clk(sdclk), .sd_cmd(sdcmd), .sd_dat(sddat),
        .mcu_din(mcu_din), .mcu_dout(mcu_dout), .mcu_clk(mcu_clk), .mcu_ss(mcu_ss), .mcu_intn(mcu_intn), .mcu_spare(1'b0),
        .osd_clk(clk_pix), .osd_enable(osd_enable), .osd_x(osd_x), .osd_y(osd_y), .osd_color(osd_color),
        .cd_strobe(cd_strobe), .cd_start(cd_start), .cd_data_to_cd(cd_to), .cd_data_from_cd(cd_from), .cd_int(cd_int_mcu),
        .buttons({~s1_n, ~s0_n}), .joy1_btns(joy1), .joy2_btns(joy2), .system_reset(system_reset), .menu_ac(menu_ac), .menu_scan(menu_scan), .menu_bars(menu_bars), .menu_pad(menu_pad), .menu_tap(menu_tap), .menu_over(menu_over), .menu_border(menu_border), .menu_sp64(menu_sp64), .menu_gp(menu_gp), .menu_gc(menu_gc), .menu_ga(menu_ga), .menu_gm(menu_gm),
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
    wire xr_ce, xr_rd, xr_wr, xr_cpu_ce, xr_rdy; wire [21:0] xr_a; wire [7:0] xr_do, xr_di;
    rom_ram_sdram_wrap8 rom (.clk_sys(clk_sys), .rom_rd(rom_rd), .rom_a(rom_a), .mask(mask), .rom_do(rom_do), .rom_rdy(rom_rdy),
                        .xr_cpu_ce(xr_cpu_ce), .xr_ce(xr_ce), .xr_rd(xr_rd), .xr_wr(xr_wr), .xr_a(xr_a), .xr_do(xr_do), .xr_di(xr_di), .xr_rdy(xr_rdy),
                        .clk(clk_sd), .resetn(resetn), .ld_src_addr(ld_addr), .ld_src_data(16'h0000), .ld_done(ld_done),
                        .stream_mode(1'b1), .st_loading(st_loading), .st_valid(st_valid), .st_data(st_data), .st_overflow(st_ovf),
                        .O_sdram_clk(O_sdram_clk), .O_sdram_cke(O_sdram_cke), .O_sdram_cs_n(O_sdram_cs_n), .O_sdram_cas_n(O_sdram_cas_n),
                        .O_sdram_ras_n(O_sdram_ras_n), .O_sdram_wen_n(O_sdram_wen_n), .IO_sdram_dq(IO_sdram_dq), .O_sdram_addr(O_sdram_addr),
                        .O_sdram_ba(O_sdram_ba), .O_sdram_dqm(O_sdram_dqm));
    reg ld_m = 0, ld_s = 0; always @(posedge clk_sys) begin ld_m <= ld_done; ld_s <= ld_m; end
    // the core runs when a game is loaded, the OSD has not asked for a reset and nothing is being streamed
    wire hold = ~ld_s | system_reset | st_loading;

    // ---- CD drive link: cd_spi is inside the core part (VHDL) ----
    wire cd_en_mcu;
    // ---- backup memory of the CD unit (2 KB in logic cells, rtl/cd/pce_brm.v): the core's port and the MCU's (cd_spi commands 5, 6)
    wire [10:0] brm_a, brm_mwa, brm_mra; wire [7:0] brm_di, brm_do, brm_mwd, brm_mrd; wire brm_we, brm_mwe, brm_dirty, brm_dclr;
    pce_brm brm (.clk(clk_sys), .a(brm_a), .di(brm_di), .we(brm_we), .dout(brm_do), .m_wa(brm_mwa), .m_wd(brm_mwd), .m_we(brm_mwe), .m_ra(brm_mra), .m_rd(brm_mrd), .dirty_clr(brm_dclr), .dirty(brm_dirty));
    // CD_EN: on when the MCU says a disc is mounted; off again when it says so, or when a HuCard / System Card image starts to stream (so the order is: System Card first, then the .cue)
    reg cd_en_d = 0, ld_prev = 0, cd_on = 0;
    always @(posedge clk_sys) begin
        cd_en_d <= cd_en_mcu; ld_prev <= st_loading;
        if (st_loading & ~ld_prev) cd_on <= 1'b0;
        else if (cd_en_mcu & ~cd_en_d) cd_on <= 1'b1;
        else if (~cd_en_mcu & cd_en_d) cd_on <= 1'b0;
    end
    wire signed [15:0] cdda_l, cdda_r, adpcm_o, psg_l, psg_r;

    // ---- pads ----
    wire [1:0] joy_out; wire [3:0] joy_in; wire [7:0] p1, p2; wire [3:0] t1, t2;
    pce_pads pads1 (.joy(joy1), .pad(p1), .turbo(t1));
    pce_pads pads2 (.joy(joy2), .pad(p2), .turbo(t2));
    joypad #(.MULTITAP(1)) joypad (.clk(clk_sys), .joy_out_sel(joy_out[0]), .joy_out_clr(joy_out[1]), .p1(p1), .p2(p2), .p1_turbo(t1), .p2_turbo(t2), .turbo_en(menu_pad == 2'd1), .six(menu_pad == 2'd2), .tap_en(menu_tap), .joy_in(joy_in));

    // ---- core, picture ----
    wire [23:0] px_rgb, mx_rgb; wire px_de, px_hs, px_vs, mx_de, mx_hs, mx_vs, px_row, px_last;
    pcehero_p8_core core (.clk(clk_sys), .clk_pix(clk_pix), .locked(locked), .hold(hold), .led(led), .uart_tx(uart_tx),
                          .px_rgb(c_rgb), .px_de(c_de), .px_hs(c_hs), .px_vs(c_vs), .px_row(px_row), .px_last(px_last), .px_kprev(c_kprev), .px_kown(c_kown), .px_knext(c_knext), .px_kphase(c_kphase), .px_kuse(c_kuse), .crt_en(menu_scan), .pillar(menu_bars), .overscan(menu_over), .border_black(menu_border), .sp64(menu_sp64), .joy_out(joy_out), .joy_in(joy_in),
                          .rom_rd(rom_rd), .rom_a(rom_a), .rom_do(rom_do), .rom_rdy(rom_rdy), .rom_sz(rom_bytes[23:16]),
                          .cd_en(cd_on), .xr_ce(xr_ce), .xr_rd(xr_rd), .xr_wr(xr_wr), .xr_a(xr_a), .xr_do(xr_do), .xr_di(xr_di), .xr_cpu_ce(xr_cpu_ce), .xr_rdy(xr_rdy),
                          .cd_strobe(cd_strobe), .cd_start(cd_start), .cd_to(cd_to), .cd_from(cd_from), .cd_int(cd_int), .cd_en_mcu(cd_en_mcu),
        .brm_a_o(brm_a), .brm_di_o(brm_di), .brm_we_o(brm_we), .brm_do_i(brm_do),
        .brm_mwa_o(brm_mwa), .brm_mwd_o(brm_mwd), .brm_mwe_o(brm_mwe), .brm_mra_o(brm_mra), .brm_mrd_i(brm_mrd), .brm_dirty_i(brm_dirty), .brm_dclr_o(brm_dclr), .ac_menu(menu_ac),
                          .cdda_l(cdda_l), .cdda_r(cdda_r), .adpcm_o(adpcm_o), .psg_l(psg_l), .psg_r(psg_r));
    // CRT-Lite beam kernel behind the scaler (menu toggle "CRT scanlines"): rtl/video/pce_crtlite_out.v, kernel crt_lite_px.v (vendored from PCEHeroTN / CRTLiteTN)
    
    pce_crtlite_out crtlite (.clk_pixel(clk_pix), .rgb_i(c_rgb), .de_i(c_de), .hs_i(c_hs), .vs_i(c_vs), .k_prev(c_kprev), .k_own(c_kown), .k_next(c_knext), .k_phase(c_kphase), .k_use(c_kuse),
                             .rgb_o(px_rgb), .de_o(px_de), .hs_o(px_hs), .vs_o(px_vs));
    pce_osd_mix osd_mix (.clk_pixel(clk_pix), .rgb_i(px_rgb), .de_i(px_de), .hsync_i(px_hs), .vsync_i(px_vs), .rgb_o(mx_rgb), .de_o(mx_de), .hsync_o(mx_hs), .vsync_o(mx_vs),
                         .osd_x(osd_x), .osd_y(osd_y), .osd_enable(osd_enable), .osd_color(osd_color));
    // ---- sound: PSG + CD-DA + ADPCM mixed (pce_audio_mix), 48 kHz, into the HDMI data islands (hdmi_audio_tx)
    wire [15:0] au_l, au_r; wire au_tick, au_clk;
    pce_audio_mix #(.GAINS(1)) mix (.g_psg(menu_gp), .g_cd(menu_gc), .g_adpcm(menu_ga), .g_main(menu_gm), .clk_sys(clk_sys), .psg_l(psg_l), .psg_r(psg_r), .cdda_l(cdda_l), .cdda_r(cdda_r), .adpcm(adpcm_o),
                       .clk_pixel(clk_pix), .tick(au_tick), .audio_l(au_l), .audio_r(au_r));
    hdmi_audio_tx #(.HS_TO_DE(175)) tx (.clk_pixel(clk_pix), .clk_x5(clk_x5), .reset(~locked), .rgb(mx_rgb), .de(mx_de), .hsync(mx_hs), .vsync(mx_vs), .row_act(px_row), .last_row(px_last),
                      .audio_l(au_l), .audio_r(au_r), .clk_audio_o(au_clk), .audio_tick(au_tick), .data_p(gpdi_dp), .clk_p(gpdi_clkp));
endmodule
