--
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

entity pce_scaler is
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
        IDLE_LINES  : natural := 525;   -- lines per frame while no console feeds the scaler (the raster keeps running by itself, with colour bars)
        H_RD_ALIGN  : natural := 8;     -- ox at the first synchronised source line start; must be < H_ACT_START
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
        last_row  : out std_logic                       -- the last such line
    );
end entity;

architecture rtl of pce_scaler is
    -- source side, clk_sys
    type lb_t is array (0 to 1023) of std_logic_vector(8 downto 0);
    signal lb        : lb_t := (others => (others => '0'));
    signal wr_dot    : unsigned(9 downto 0) := (others => '0');
    signal hbl_d     : std_logic := '1';
    signal vs_d      : std_logic := '0';
    signal wr_sel    : std_logic := '0';
    signal fs_toggle : std_logic := '0';
    signal lane_dcc  : std_logic_vector(3 downto 0) := (others => '0');
    signal lane_vbl  : std_logic_vector(1 downto 0) := "11";

    -- sink side, clk_pixel
    signal wsel_m, wsel_s, wsel_sd : std_logic := '0';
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
    signal q         : std_logic_vector(8 downto 0) := (others => '0');
    signal de_d, hs_d, vs_dly, blank_d, over_d : std_logic := '0';
begin
    -- ---------------- source side ----------------
    process (clk_sys)
        variable line_begin : boolean;
        variable next_lane  : integer range 0 to 1;
        variable wlane      : integer range 0 to 1;
    begin
        if rising_edge(clk_sys) then
            hbl_d <= hbl; vs_d <= vs;
            line_begin := (hbl_d = '1' and hbl = '0');
            if wr_sel = '0' then next_lane := 1; wlane := 0; else next_lane := 0; wlane := 1; end if;
            if line_begin then
                wr_sel <= not wr_sel; wr_dot <= (others => '0');
                lane_dcc(next_lane * 2 + 1 downto next_lane * 2) <= dcc;
                lane_vbl(next_lane) <= vbl;
            elsif ce = '1' and hbl = '0' and wr_dot < 512 then
                lb(wlane * 512 + to_integer(wr_dot(8 downto 0))) <= r & g & b;
                wr_dot <= wr_dot + 1;
            end if;
            if vs = '1' and vs_d = '0' then fs_toggle <= not fs_toggle; end if;
        end if;
    end process;

    -- ---------------- sink side ----------------
    process (clk_pixel)
        variable ls, fs     : std_logic;
        variable rd_lane    : integer range 0 to 1;
        variable rd_dcc     : std_logic_vector(1 downto 0);
        variable ox_n       : unsigned(9 downto 0);
        variable acc_n      : unsigned(10 downto 0);
        variable x_bar      : integer;
    begin
        if rising_edge(clk_pixel) then
            wsel_m <= wr_sel; wsel_s <= wsel_m; wsel_sd <= wsel_s;
            fs_m <= fs_toggle; fs_s <= fs_m; fs_sd <= fs_s;
            ls := wsel_s xor wsel_sd;
            fs := fs_s xor fs_sd;
            if wsel_s = '0' then rd_lane := 1; else rd_lane := 0; end if;
            rd_dcc := lane_dcc(rd_lane * 2 + 1 downto rd_lane * 2);

            -- Steady state: a console line starts every 1820 pixel clocks = two output lines, so at the moment `ls` fires ox is always H_RD_ALIGN - 1 (+- the synchroniser's jitter).
            -- A console that restarts (game reset, new game) has another line phase: ox is somewhere else when `ls` fires, and the read position must be re-aligned or the picture is torn
            -- (left part of a row from one console line, right part from the next). Done at once, even if the pause was too short for the loss detection below to notice.
            if ls = '1' and (locked = '0' or ox > H_RD_ALIGN + 1 or ox < H_RD_ALIGN - 3) then
                ox <= to_unsigned(H_RD_ALIGN, 10); locked <= '1';
            elsif ox = OLINE - 1 then ox <= (others => '0');
            else ox <= ox + 1; end if;

            if fs = '1' then fs_pend <= '1'; end if;
            if ox = OLINE - 1 then
                if fs_pend = '1' or fs = '1' then oy <= (others => '0'); fs_pend <= '0'; src_ok <= '1';
                elsif src_ok = '0' and oy = IDLE_LINES - 1 then oy <= (others => '0');                    -- no console: free-running frame
                elsif src_ok = '1' and oy = 527 then oy <= (others => '0'); src_ok <= '0'; locked <= '0';  -- console lost (a normal frame is 524 to 526 lines): free-run, re-align at its next line
                elsif oy /= 1023 then oy <= oy + 1; end if;
            end if;

            -- start of the active window: latch the line's mode, restart the Bresenham walk
            if ox = H_ACT_START then
                if rd_dcc = "00" then ndot <= to_unsigned(NDOT0, 10);
                elsif rd_dcc = "01" then ndot <= to_unsigned(NDOT1, 10);
                else ndot <= to_unsigned(NDOT2, 10); end if;
                blank_line <= lane_vbl(rd_lane);
                acc <= (others => '0'); dot <= (others => '0'); in_win <= '1';
            elsif in_win = '1' then
                if ox = H_ACT_START + H_ACT_W then in_win <= '0'; end if;
                acc_n := ('0' & acc) + ('0' & ndot);
                if acc_n >= H_ACT_W then
                    acc <= resize(acc_n - H_ACT_W, 10); dot <= dot + 1;
                else
                    acc <= acc_n(9 downto 0);
                end if;
            end if;

            -- pixel fetch (one clock of RAM latency) and the sync pipeline
            q <= lb(rd_lane * 512 + to_integer(dot(8 downto 0)));
            if ox >= H_ACT_START + 1 and ox < H_ACT_START + H_ACT_W + 1 and oy >= V_ACT_START and oy < V_ACT_START + V_ACT_H then
                de_d <= '1'; else de_d <= '0'; end if;
            if ox >= HS_START and ox < HS_START + HS_WIDTH then hs_d <= '0'; else hs_d <= '1'; end if;
            if ox = HS_START then oy_hs <= oy; end if;
            if oy_hs >= VS_START and oy_hs < VS_START + VS_LINES then vs_dly <= '0'; else vs_dly <= '1'; end if;
            blank_d <= blank_line;
            if dot >= ndot then over_d <= '1'; else over_d <= '0'; end if;

            de <= de_d; hsync <= hs_d; vsync <= vs_dly;
            if oy >= V_ACT_START and oy < V_ACT_START + V_ACT_H then act_row <= '1'; else act_row <= '0'; end if;
            if oy = V_ACT_START + V_ACT_H - 1 then last_row <= '1'; else last_row <= '0'; end if;
            if de_d = '1' and src_ok = '0' then
                -- no console: eight colour bars, 90 pixels each
                x_bar := to_integer(ox) - (H_ACT_START + 2);
                if x_bar < 90 then rgb <= x"FFFFFF"; elsif x_bar < 180 then rgb <= x"FFFF00"; elsif x_bar < 270 then rgb <= x"00FFFF"; elsif x_bar < 360 then rgb <= x"00FF00";
                elsif x_bar < 450 then rgb <= x"FF00FF"; elsif x_bar < 540 then rgb <= x"FF0000"; elsif x_bar < 630 then rgb <= x"0000FF"; else rgb <= x"000000"; end if;
            elsif de_d = '1' and blank_d = '0' and over_d = '0' then
                rgb <= q(8 downto 6) & q(8 downto 6) & q(8 downto 7) &
                       q(5 downto 3) & q(5 downto 3) & q(5 downto 4) &
                       q(2 downto 0) & q(2 downto 0) & q(2 downto 1);
            else
                rgb <= (others => '0');
            end if;
        end if;
    end process;
end architecture;
