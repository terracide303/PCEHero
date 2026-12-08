--
-- pce_scaler_crt.vhd - pce_scaler.vhd (below) with a four-line ring for the CRT-Lite beam kernel (rtl/video/crt_lite_px.v, vendored from CRTLiteTN as PCEHeroTN does).
-- Differences to pce_scaler.vhd (2026-12-07, board test pending):
--   * four lanes instead of two: two block RAMs (1024 x 9 bit written, 512 x 18 bit read: the tools map each into ONE DP16KD with A = 9 and B = 18 bits wide), so one dot of all four lines is read at once;
--   * the writer's lane counter goes to the reader Gray-coded (as PCEHeroTN's doubler does); the displayed line is the newest finished one, or the one before it with crt_en (the kernel needs the line below too);
--   * H_RD_ALIGN is 190: the rows are placed so that the reader never reads the word the writer is writing (the 18 bit read word contains the writer's lane): see the note at H_RD_ALIGN;
--   * outputs k_prev / k_own / k_next (the three vertical taps, 3/3/3 bits each), k_phase (row of the pair) and k_use (this pixel is a picture pixel and crt_en was on when the row began), registered together with rgb.
--     The kernel (5 clocks) and the delay of the plain path are in pce_crtlite_out.v.
-- pce_scaler.vhd - the PC Engine's picture into a 720x480-style raster, timed by the console (card #11).
-- New code for the ECP5 port. The method is the one proven on the Tang in PCEHeroTN's pce_scandoubler.v (#106); no code from it:
--   * clk_pixel is frequency-locked to clk_sys (clk_pixel = clk_sys * 2/3, both from one PLL), so one source line
--     (2730 clk_sys) is exactly 1820 clk_pixel = two output lines of OLINE = 910. Vertical x2 is free, nothing drifts.
--   * a two-line ping-pong RAM: the console writes line N on clk_sys while the raster reads line N-1 (twice) on clk_pixel.
--   * after the first source line the output raster is never reset: sync pulses are pure counter positions, so a monitor
--     stays locked. The source frame start (VS) only restarts the output line counter oy, in vertical blanking.
--   * horizontal: the visible dots of a line (270 / 360 / up to 512 by dot clock) are stretched over H_ACT_W output pixels
--     with a Bresenham step (nearest neighbour).
-- No vendor primitives: the line RAM is inferred (one block RAM, two clocks).
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pce_scaler_crt is
    generic (
        OLINE       : natural := 910;   -- output clocks per output line (= source line / 2 in clk_pixel)
        H_ACT_START : natural := 95;    -- first active output pixel in the line
        H_ACT_W     : natural := 720;
        V_ACT_START : natural := 39;    -- first active output line, counted from the source frame start (the first shown line of the core is at 48)
        V_ACT_H     : natural := 480;
        HS_START    : natural := 831;   -- CEA-like (2026-12-04, HDMI sound): 16 clocks after the active window (95 + 720 + 16), 62 wide, 112 clocks back porch. Was 16 / 64: a 111-clock front porch and a 15-clock back porch
        HS_WIDTH    : natural := 62;
        VS_START    : natural := 3;     -- counted in lines at the moment hsync starts; 3 .. 8 = 9 front-porch lines (519 .. 524, 0 .. 2) before it, about 30 back-porch lines after. Was 0 / 6, edge at the line start
        VS_LINES    : natural := 6;
        OY_DELAY    : natural := 1;     -- the four-lane reader shows each source line one output row later than the two-lane scaler did (sim/tb_scaler_crt.vhd measures it): the line counter starts that many lines below 0 (counts 1023, 0, 1 ..), which delays the active window and the vsync together, so the sync layout is the old one
        IDLE_LINES  : natural := 525;   -- lines per frame while no console feeds the scaler (the raster keeps running by itself, with colour bars)
        H_RD_ALIGN  : natural := 190;   -- ox at the first synchronised source line start. The two rows of the displayed line then begin 720 and 1630 clocks after the writer's line start; their pixel walks
                                        -- (720 clocks each, over n dots) meet the writer's dot position only if the row's content start, taken modulo 1820 clocks after the writer's line start, lies in
                                        -- [0, 720]; here it is 815 and 1725 - 1820 + 1820 = 1725 (checked by tb_scaler_crt.vhd, which flags every read of the word being written)
        NDOT0       : natural := 270;   -- visible dots per line at the 5.37 / 7.16 / 10.74 MHz dot clocks
        NDOT1       : natural := 360;
        NDOT2       : natural := 512
    );
    port (
        clk_sys   : in  std_logic;
        ce        : in  std_logic;                      -- one pulse per source dot
        r, g, b   : in  std_logic_vector(2 downto 0);
        vs        : in  std_logic;                      -- active high, once per frame
        hbl       : in  std_logic;                      -- 1 = blanking
        vbl       : in  std_logic;                      -- 1 = line outside the shown window: drawn black
        dcc       : in  std_logic_vector(1 downto 0);   -- dot clock: 00 = 5.37, 01 = 7.16, 1x = 10.74 MHz
        clk_pixel : in  std_logic;
        rgb       : out std_logic_vector(23 downto 0);
        de        : out std_logic;
        hsync     : out std_logic;                      -- 480p: low during the pulse
        vsync     : out std_logic;
        act_row   : out std_logic;                      -- this output line carries picture (the HDMI transmitter's preamble and guard band depend on it); not pipelined, valid across the line
        last_row  : out std_logic;                      -- the last such line
        crt_en    : in  std_logic := '0';               -- CRT-Lite on (taken at the next console frame start): the picture is read one source line later, the line counter starts two lines lower to compensate (the picture does not move), and the taps carry the lines above and below
        k_prev, k_own, k_next : out std_logic_vector(8 downto 0);
        k_phase   : out std_logic;                      -- 0 = first output row of the source line, 1 = second
        k_use     : out std_logic;                      -- this pixel is a picture pixel of a row that began with crt_en on
        dbg_wr_dot, dbg_dot : out unsigned(9 downto 0);   -- the writer's dot and the reader's dot (testbench: the reader must never read the word being written); left open in the builds
        dbg_in_win : out std_logic;
        pillar    : in  std_logic := '0'                -- 4:3 bars: the picture is walked over 640 of the 720 pixels (40 black pixels each side), as PCEHeroTN's H_CONT_W 640; taken per output row
    );
end entity;

architecture rtl of pce_scaler_crt is
    -- source side, clk_sys: four lanes (line buffers) of 512 dots, two blocks of two lanes each
    type lb_t is array (0 to 1023) of std_logic_vector(8 downto 0);
    signal lbA, lbB  : lb_t := (others => (others => '0'));       -- A: lanes 0 and 1, B: lanes 2 and 3; word = dot * 2 + (lane and 1)
    signal wr_dot    : unsigned(9 downto 0) := (others => '0');
    signal hbl_d     : std_logic := '1';
    signal vs_d      : std_logic := '0';
    signal wr_lane   : unsigned(1 downto 0) := (others => '0');
    signal wr_lane_g : std_logic_vector(1 downto 0) := "00";
    signal fs_toggle : std_logic := '0';
    signal lane_dcc  : std_logic_vector(7 downto 0) := (others => '0');
    signal lane_vbl  : std_logic_vector(3 downto 0) := "1111";

    -- sink side, clk_pixel
    signal wlg_m, wlg_s : std_logic_vector(1 downto 0) := "00";
    signal rd_wlane_d  : unsigned(1 downto 0) := (others => '0');
    signal fs_m, fs_s, fs_sd       : std_logic := '0';
    signal ox, oy    : unsigned(9 downto 0) := (others => '0');
    signal oy_hs     : unsigned(9 downto 0) := (others => '0');   -- the line number as it was when hsync started: vsync changes together with the leading edge of hsync (CEA-861, progressive)
    signal locked    : std_logic := '0';
    signal src_ok    : std_logic := '0';   -- 1 = a console frame start was seen recently; 0 = free-running raster with colour bars (power-up, game being loaded)
    signal fs_pend   : std_logic := '0';
    signal ndot      : unsigned(9 downto 0) := (others => '0');
    signal blank_line: std_logic := '0';
    signal acc, dot  : unsigned(9 downto 0) := (others => '0');
    signal in_win    : std_logic := '0';
    signal q36       : std_logic_vector(35 downto 0) := (others => '0');   -- the four lanes at one dot: lane k in [9k+8:9k]
    signal de_d, hs_d, vs_dly, blank_d, over_d : std_logic := '0';
    signal line_own, line_prv, line_nxt : unsigned(1 downto 0) := (others => '0');
    signal line_crt, line_row, nxt_row : std_logic := '0';
    signal cont_start, cont_w : unsigned(9 downto 0) := to_unsigned(H_ACT_START, 10);   -- where the picture starts in the active window and how wide it is (pillar: +40 and 640)
    signal cont_d    : std_logic := '0';   -- this output pixel is inside the picture (not in a side bar), aligned with de_d
    signal crt_sel   : std_logic := '0';   -- crt_en as it was at the console's last frame start: the whole frame (rows, taps, line counter) follows it, so a switch never changes a frame half way
    signal prv_black, nxt_black, prv_self, nxt_self : std_logic := '0';
begin
    dbg_wr_dot <= wr_dot; dbg_dot <= dot; dbg_in_win <= in_win;
    -- ---------------- source side ----------------
    process (clk_sys)
        variable line_begin : boolean;
        variable next_lane  : unsigned(1 downto 0);
        variable w          : unsigned(9 downto 0);
    begin
        if rising_edge(clk_sys) then
            hbl_d <= hbl; vs_d <= vs;
            line_begin := (hbl_d = '1' and hbl = '0');
            next_lane := wr_lane + 1;
            if line_begin then
                wr_lane <= next_lane; wr_dot <= (others => '0');
                wr_lane_g <= std_logic_vector(next_lane xor ('0' & next_lane(1 downto 1)));
                lane_dcc(to_integer(next_lane) * 2 + 1 downto to_integer(next_lane) * 2) <= dcc;
                lane_vbl(to_integer(next_lane)) <= vbl;
            elsif ce = '1' and hbl = '0' and wr_dot < 512 then
                w := wr_dot(8 downto 0) & wr_lane(0);
                if wr_lane(1) = '0' then lbA(to_integer(w)) <= r & g & b; else lbB(to_integer(w)) <= r & g & b; end if;
                wr_dot <= wr_dot + 1;
            end if;
            if vs = '1' and vs_d = '0' then fs_toggle <= not fs_toggle; end if;
        end if;
    end process;

    -- ---------------- sink side ----------------
    process (clk_pixel)
        variable ls, fs     : std_logic;
        variable rd_wlane   : unsigned(1 downto 0);
        variable own, prv, nxt : unsigned(1 downto 0);
        variable rd_dcc     : std_logic_vector(1 downto 0);
        variable acc_n      : unsigned(10 downto 0);
        variable x_bar      : integer;
        variable q_own, q_prv, q_nxt : std_logic_vector(8 downto 0);
        variable use_k      : std_logic;
    begin
        if rising_edge(clk_pixel) then
            wlg_m <= wr_lane_g; wlg_s <= wlg_m;
            rd_wlane := wlg_s(1) & (wlg_s(1) xor wlg_s(0));
            rd_wlane_d <= rd_wlane;
            fs_m <= fs_toggle; fs_s <= fs_m; fs_sd <= fs_s;
            if rd_wlane /= rd_wlane_d then ls := '1'; else ls := '0'; end if;
            fs := fs_s xor fs_sd;

            -- Steady state: a console line starts every 1820 pixel clocks = two output lines, so at the moment `ls` fires ox is always H_RD_ALIGN - 1 (+- the synchroniser's jitter).
            -- A console that restarts (game reset, new game) has another line phase: ox is somewhere else when `ls` fires, and the read position must be re-aligned or the picture is torn
            -- (left part of a row from one console line, right part from the next). Done at once, even if the pause was too short for the loss detection below to notice.
            -- 2026-12-08: only in vertical blanking, back porch lines VS_START + VS_LINES + 3 .. V_ACT_START - 4 (the jump makes one line of the wrong length; in the picture or next to the vsync pulse the
            -- monitor and the HDMI data islands see it - board: sound lost after game switches). A console that starts in the middle of the output frame waits for the next window: the raster shows
            -- the idle bars until then (src_ok = 0), and a console that starts at its frame top finds the window open (the line counter restarts at its first line).
            if ls = '1' and (locked = '0' or ox > H_RD_ALIGN + 1 or ox < H_RD_ALIGN - 3) and oy >= VS_START + VS_LINES + 3 and oy < V_ACT_START - 3 then
                ox <= to_unsigned(H_RD_ALIGN, 10); locked <= '1';
            elsif ox = OLINE - 1 then ox <= (others => '0');
            else ox <= ox + 1; end if;

            -- row of the pair: the first row that begins after a source line start is row 0
            if ox = OLINE - 1 then line_row <= nxt_row; nxt_row <= not nxt_row; end if;
            if ls = '1' then nxt_row <= '0'; end if;

            if fs = '1' then fs_pend <= '1'; end if;
            if ox = OLINE - 1 then
                if fs_pend = '1' or fs = '1' then
                    -- crt on: the picture is read one source line (two rows) later, so the line counter starts two lines lower and the picture, the window and vsync keep their place relative to each other
                    if crt_en = '1' then oy <= to_unsigned(1024 - OY_DELAY - 2, 10); else oy <= to_unsigned(1024 - OY_DELAY, 10); end if;
                    crt_sel <= crt_en; fs_pend <= '0'; src_ok <= '1';
                elsif src_ok = '0' and oy = IDLE_LINES - 1 then oy <= (others => '0');                    -- no console: free-running frame
                elsif src_ok = '1' and ((crt_sel = '0' and oy = 527 - OY_DELAY) or (crt_sel = '1' and oy = 525 - OY_DELAY)) then oy <= (others => '0'); src_ok <= '0'; locked <= '0';  -- console lost (a normal frame is 524 to 526 lines): free-run, re-align at its next line
                else oy <= oy + 1; end if;
            end if;

            -- the row's lanes, one clock before the active window: the newest finished line (crt_en: the one before it, so that the line below is finished too), the line above, the line below
            if ox = H_ACT_START - 1 then
                if pillar = '1' then cont_start <= to_unsigned(H_ACT_START + (H_ACT_W - 640) / 2, 10); cont_w <= to_unsigned(640, 10);
                else cont_start <= to_unsigned(H_ACT_START, 10); cont_w <= to_unsigned(H_ACT_W, 10); end if;
                if crt_sel = '1' then own := rd_wlane - 2; else own := rd_wlane - 1; end if;
                prv := own - 1; nxt := own + 1;
                line_own <= own; line_prv <= prv; line_nxt <= nxt; line_crt <= crt_sel;
                prv_black <= lane_vbl(to_integer(prv)); nxt_black <= lane_vbl(to_integer(nxt));
                if lane_dcc(to_integer(prv) * 2 + 1 downto to_integer(prv) * 2) /= lane_dcc(to_integer(own) * 2 + 1 downto to_integer(own) * 2) then prv_self <= '1'; else prv_self <= '0'; end if;
                if lane_dcc(to_integer(nxt) * 2 + 1 downto to_integer(nxt) * 2) /= lane_dcc(to_integer(own) * 2 + 1 downto to_integer(own) * 2) then nxt_self <= '1'; else nxt_self <= '0'; end if;
            end if;

            -- start of the active window: latch the line's mode, restart the Bresenham walk
            if ox = H_ACT_START then
                rd_dcc := lane_dcc(to_integer(line_own) * 2 + 1 downto to_integer(line_own) * 2);
                if rd_dcc = "00" then ndot <= to_unsigned(NDOT0, 10);
                elsif rd_dcc = "01" then ndot <= to_unsigned(NDOT1, 10);
                else ndot <= to_unsigned(NDOT2, 10); end if;
                blank_line <= lane_vbl(to_integer(line_own));
            end if;
            if ox = cont_start then
                acc <= (others => '0'); dot <= (others => '0'); in_win <= '1';
            elsif in_win = '1' then
                if ox = cont_start + cont_w then in_win <= '0'; end if;
                acc_n := ('0' & acc) + ('0' & ndot);
                if acc_n >= cont_w then
                    acc <= resize(acc_n - cont_w, 10); dot <= dot + 1;
                else
                    acc <= acc_n(9 downto 0);
                end if;
            end if;
            if ox >= cont_start + 1 and ox < cont_start + cont_w + 1 then cont_d <= '1'; else cont_d <= '0'; end if;

            -- pixel fetch (one clock of RAM latency: both blocks give two lanes each) and the sync pipeline
            q36 <= lbB(to_integer(dot(8 downto 0) & '1')) & lbB(to_integer(dot(8 downto 0) & '0')) & lbA(to_integer(dot(8 downto 0) & '1')) & lbA(to_integer(dot(8 downto 0) & '0'));
            if ox >= H_ACT_START + 1 and ox < H_ACT_START + H_ACT_W + 1 and oy >= V_ACT_START and oy < V_ACT_START + V_ACT_H then
                de_d <= '1'; else de_d <= '0'; end if;
            if ox >= HS_START and ox < HS_START + HS_WIDTH then hs_d <= '0'; else hs_d <= '1'; end if;
            if ox = HS_START then oy_hs <= oy; end if;
            if oy_hs >= VS_START and oy_hs < VS_START + VS_LINES then vs_dly <= '0'; else vs_dly <= '1'; end if;
            blank_d <= blank_line;
            if dot >= ndot then over_d <= '1'; else over_d <= '0'; end if;

            q_own := q36(to_integer(line_own) * 9 + 8 downto to_integer(line_own) * 9);
            q_prv := q36(to_integer(line_prv) * 9 + 8 downto to_integer(line_prv) * 9);
            q_nxt := q36(to_integer(line_nxt) * 9 + 8 downto to_integer(line_nxt) * 9);
            if prv_black = '1' then q_prv := (others => '0'); elsif prv_self = '1' then q_prv := q_own; end if;
            if nxt_black = '1' then q_nxt := (others => '0'); elsif nxt_self = '1' then q_nxt := q_own; end if;

            de <= de_d; hsync <= hs_d; vsync <= vs_dly;
            if oy >= V_ACT_START and oy < V_ACT_START + V_ACT_H then act_row <= '1'; else act_row <= '0'; end if;
            if oy = V_ACT_START + V_ACT_H - 1 then last_row <= '1'; else last_row <= '0'; end if;
            use_k := '0';
            if de_d = '1' and src_ok = '0' then
                -- no console: eight colour bars, 90 pixels each
                x_bar := to_integer(ox) - (H_ACT_START + 2);
                if x_bar < 90 then rgb <= x"FFFFFF"; elsif x_bar < 180 then rgb <= x"FFFF00"; elsif x_bar < 270 then rgb <= x"00FFFF"; elsif x_bar < 360 then rgb <= x"00FF00";
                elsif x_bar < 450 then rgb <= x"FF00FF"; elsif x_bar < 540 then rgb <= x"FF0000"; elsif x_bar < 630 then rgb <= x"0000FF"; else rgb <= x"000000"; end if;
            elsif de_d = '1' and blank_d = '0' and over_d = '0' and cont_d = '1' then
                rgb <= q_own(8 downto 6) & q_own(8 downto 6) & q_own(8 downto 7) &
                       q_own(5 downto 3) & q_own(5 downto 3) & q_own(5 downto 4) &
                       q_own(2 downto 0) & q_own(2 downto 0) & q_own(2 downto 1);
                use_k := line_crt;
            else
                rgb <= (others => '0');
            end if;
            k_prev <= q_prv; k_own <= q_own; k_next <= q_nxt; k_phase <= line_row; k_use <= use_k;
        end if;
    end process;
end architecture;
