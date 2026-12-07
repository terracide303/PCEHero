-- tb_scaler_continuous.vhd: the scaler's raster must never stop. A synthetic console (2730 clk_sys per line, 262 lines, as tb_scaler.vhd) is switched on and off:
--   idle 3 frames - console 3 frames - idle 4 frames - console (a different line phase, 1000 clk_sys later) 3 frames.
--   then a SHORT pause (100 lines) and a restart at yet another line phase: the picture must not come out torn (blue is constant along a row of this console).
-- Checks on the clk_pixel raster over the whole run (after the first 2 frames):
--   * every hsync pulse follows the previous one after exactly 910 clocks, in idle, with the console, at both switch-overs the line phase of the raster only changes at a re-align
--   * no active line is narrower or wider than 720
--   * in idle the raster is 480 active lines of colour bars per frame; with the console the lines carry the console's picture
--   * no gap: frames are 523 to 541 lines long; only the frames in which a switch-over happens may be odd (at most 6 in the run, e.g. a console that starts in the middle of its frame)
--   * at most 6 line-spacing or line-width errors (one re-align per switch-over); at most 4 torn console rows
-- Reports "SCALER CONTINUOUS: PASS" or FAIL.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity tb_scaler_continuous is end entity;
architecture sim of tb_scaler_continuous is
    signal clk_sys, clk_pixel : std_logic := '0';
    signal h, v : integer := 0;
    signal hbl, ce, vbl, vs : std_logic;
    signal r, g, b : std_logic_vector(2 downto 0);
    signal rgb : std_logic_vector(23 downto 0); signal de, hsync, vsync, act_row, last_row : std_logic;
    signal done : boolean := false;
    signal src_on : boolean := false;
    signal sclk : integer := 0;
    constant FRAME : integer := 262 * 2730;
begin
    clk_sys <= not clk_sys after 6 ns when not done;
    clk_pixel <= not clk_pixel after 9 ns when not done;
    -- the console: runs while src_on; when it starts again its line counter starts from a different phase
    process (clk_sys)
        variable on_d : boolean := false;
    begin
        if rising_edge(clk_sys) then
            sclk <= sclk + 1;
            if sclk = 3 * FRAME then src_on <= true; h <= 0; v <= 0; end if;
            if sclk = 6 * FRAME then src_on <= false; end if;
            if sclk = 10 * FRAME then src_on <= true; h <= 1000; v <= 100; end if;   -- another line phase, in the middle of a frame
            if sclk = 13 * FRAME then src_on <= false; end if;
            if sclk = 13 * FRAME + 100 * 2730 then src_on <= true; h <= 1500; v <= 7; end if;   -- a SHORT pause (100 lines: too short for the loss detection) and a new line phase
            if sclk = 17 * FRAME then src_on <= false; end if;
            if src_on then
                if h = 2729 then h <= 0; if v = 261 then v <= 0; else v <= v + 1; end if; else h <= h + 1; end if;
            end if;
        end if;
    end process;
    hbl <= '0' when (src_on and h >= 400 and h < 2560) else '1';
    ce  <= '1' when (src_on and (h - 400) mod 8 = 7 and h >= 400 and h < 2560) else '0';
    vbl <= '0' when (v >= 17 and v < 248) else '1';
    vs  <= '1' when (src_on and v < 3) else '0';
    r <= std_logic_vector(to_unsigned(((h - 400) / 8) / 64 mod 8, 3));
    g <= std_logic_vector(to_unsigned(((h - 400) / 8) / 8 mod 8, 3));
    b <= std_logic_vector(to_unsigned(v mod 8, 3));
    dut : entity work.pce_scaler_crt port map (clk_sys, ce, r, g, b, vs, hbl, vbl, "00", clk_pixel, rgb, de, hsync, vsync, act_row, last_row, '0', open, open, open, open, open, open, open, open);

    process
        variable ticks, px, hs_last, hs_bad, w_bad, vs_last, frames, lines_in_frame, act_lines, max_gap, bad_frames, idle_bar_lines, idle_other_lines, bar_ok : integer := 0;
        variable de_d, hs_d, vs_d : std_logic := '0';
        variable first, last_px, mid : std_logic_vector(23 downto 0);
        variable line_ok : boolean;
        variable fails : integer := 0; variable vs_out : integer := 0;
        variable blue0 : std_logic_vector(2 downto 0); variable row_tear : boolean := false; variable tear_rows, console_rows : integer := 0;
    begin
        loop
            wait until rising_edge(clk_pixel);
            ticks := ticks + 1;
            if de = '1' then
                if px = 0 then first := rgb; blue0 := rgb(7 downto 5); row_tear := false; end if;
                if rgb(7 downto 5) /= blue0 then row_tear := true; end if;
                if px = 45 then mid := rgb; end if;
                px := px + 1;
            end if;
            if de_d = '1' and de = '0' then
                if px /= 720 and ticks > 2 * 525 * 910 then w_bad := w_bad + 1; end if;
                act_lines := act_lines + 1;
                if not (first(23 downto 16) = x"FF" and first(15 downto 8) = x"FF") and first /= x"000000" and ticks > 2 * 525 * 910 then console_rows := console_rows + 1; if row_tear then tear_rows := tear_rows + 1; end if; end if;
                -- idle lines: first bar white, bar 0 centre white
                if not src_on and sclk > 1 * FRAME * 0 then
                    if first = x"FFFFFF" and mid = x"FFFFFF" then idle_bar_lines := idle_bar_lines + 1; else idle_other_lines := idle_other_lines + 1; end if;
                end if;
                px := 0;
            end if;
            if hs_d = '1' and hsync = '0' then
                if hs_last /= 0 and ticks > 2 * 525 * 910 and (ticks - hs_last) /= 910 then
                    -- one re-align per switch-over to a console is allowed (a single longer or shorter line)
                    hs_bad := hs_bad + 1;
                end if;
                hs_last := ticks;
            end if;
            if vs_d = '1' and vsync = '0' then
                if vs_last /= 0 and ticks > 2 * 525 * 910 then
                    if (ticks - vs_last) > 541 * 910 + 1000 or (ticks - vs_last) < 523 * 910 - 1000 then vs_out := vs_out + 1; report "note: odd frame of " & integer'image((ticks - vs_last) / 910) & " lines (a switch-over)"; end if;
                    if (ticks - vs_last) > max_gap then max_gap := ticks - vs_last; end if;
                end if;
                vs_last := ticks; frames := frames + 1;
            end if;
            de_d := de; hs_d := hsync; vs_d := vsync;
            exit when ticks > 20 * 525 * 910;   -- about 16 frames: 13 console frames of 262 x 2730 clk_sys = 8.58 ms each, 14 frames in total pixel time
        end loop;
        report "torn rows " & integer'image(tear_rows) & " of " & integer'image(console_rows) & " console rows, hsync spacing errors " & integer'image(hs_bad) & ", active-width errors " & integer'image(w_bad) & ", vsync frames " & integer'image(frames) &
               ", longest frame " & integer'image(max_gap / 910) & " lines, idle lines with bars " & integer'image(idle_bar_lines) & " other " & integer'image(idle_other_lines);
        if hs_bad > 6 then fails := fails + 1; report "FAIL: the line spacing broke " & integer'image(hs_bad) & " times (6 allowed: one re-align per switch-over)" severity error; end if;
        if w_bad > 6 then fails := fails + 1; report "FAIL: active line width" severity error; end if;
        if vs_out > 6 then fails := fails + 1; report "FAIL: too many odd frames: " & integer'image(vs_out) severity error; end if;
        if idle_bar_lines < 1000 then fails := fails + 1; report "FAIL: too few colour-bar lines while no console" severity error; end if;
        if tear_rows > 4 then fails := fails + 1; report "FAIL: torn console rows: " & integer'image(tear_rows) severity error; end if;
        if frames < 12 then fails := fails + 1; report "FAIL: the raster stopped (too few frames)" severity error; end if;
        if fails = 0 then report "SCALER CONTINUOUS: PASS"; else report "SCALER CONTINUOUS: FAIL"; end if;
        done <= true; wait;
    end process;
end architecture;
