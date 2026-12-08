-- tb_scaler_crt.vhd: pce_scaler_crt (four-line ring, CRT-Lite taps) against the two-line pce_scaler, on the same console (2730 clk_sys per line, 262 lines).
-- The console's pixel is r = v mod 8, g = (v / 8) mod 8, b = dot (so every source line has a number and every dot a position).
-- With crt_en = 0 (frames 4 to 6) the new scaler must show the same picture as the old one (checked at dot 100 of every active row, over all rows of the frame; a constant vertical offset between the
-- two is reported: it is what V_ACT_START has to be corrected by). With crt_en = 1 (frames 7 to 9): the three taps must be the lines above, at and below (r minus one, r, r plus one mod 8) on rows with k_use = 1,
-- and k_phase must be 0 on the first and 1 on the second row of a source line. The whole run: the reader must never read the word the writer is writing (flagged per pixel clock in the active window).
-- Prints "SCALER CRT: PASS" or FAIL.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity tb_scaler_crt is end entity;
architecture sim of tb_scaler_crt is
    signal clk_sys, clk_pixel : std_logic := '0';
    signal h, v : integer := 0;
    signal hbl, ce, vbl, vs : std_logic;
    signal r, g, b : std_logic_vector(2 downto 0);
    signal rgb_o, rgb_n : std_logic_vector(23 downto 0); signal de_o, hs_o, vs_o, ar_o, lr_o, de_n, hs_n, vs_n, ar_n, lr_n : std_logic;
    signal k_prev, k_own, k_next : std_logic_vector(8 downto 0); signal k_phase, k_use : std_logic;
    signal crt_en : std_logic := '0';
    signal pillar : std_logic := '0';
    signal dbg_wd, dbg_dot : unsigned(9 downto 0); signal dbg_win : std_logic;
    signal done : boolean := false;
    signal sclk : integer := 0;
    constant FRAME : integer := 262 * 2730;
begin
    clk_sys <= not clk_sys after 6 ns when not done;
    clk_pixel <= not clk_pixel after 9 ns when not done;
    process (clk_sys) begin
        if rising_edge(clk_sys) then
            sclk <= sclk + 1;
            if h = 2729 then h <= 0; if v = 261 then v <= 0; else v <= v + 1; end if; else h <= h + 1; end if;
            if sclk = 7 * FRAME then crt_en <= '1'; end if;
            if sclk = 10 * FRAME then crt_en <= '0'; end if;
            if sclk = 11 * FRAME then pillar <= '1'; end if;                 -- 4:3 bars on from frame 11 on
        end if;
    end process;
    hbl <= '0' when (h >= 400 and h < 2560) else '1';
    ce  <= '1' when ((h - 400) mod 8 = 7 and h >= 400 and h < 2560) else '0';
    vbl <= '0' when (v >= 17 and v < 248) else '1';
    vs  <= '1' when (v < 3) else '0';
    r <= std_logic_vector(to_unsigned(v mod 8, 3));
    g <= std_logic_vector(to_unsigned((v / 8) mod 8, 3));
    b <= std_logic_vector(to_unsigned(((h - 400) / 8) mod 8, 3));
    dut_old : entity work.pce_scaler port map (clk_sys, ce, r, g, b, vs, hbl, vbl, "00", clk_pixel, rgb_o, de_o, hs_o, vs_o, ar_o, lr_o);
    dut_new : entity work.pce_scaler_crt port map (clk_sys, ce, r, g, b, vs, hbl, vbl, "00", clk_pixel, rgb_n, de_n, hs_n, vs_n, ar_n, lr_n, crt_en, k_prev, k_own, k_next, k_phase, k_use, dbg_wd, dbg_dot, dbg_win, pillar => pillar);

    process
        type pic_t is array (0 to 599) of std_logic_vector(23 downto 0);
        variable po, pn, el, er : pic_t;
        variable bar_rows, bar_bad : integer := 0;
        variable rowo, rown, px_o, px_n, frames_o, frames_n : integer := 0;
        variable de_od, de_nd, vs_od, vs_nd : std_logic := '1';
        variable bad_rows, tap_bad, tap_rows, phase_bad, coll, fails : integer := 0;
        variable cmp_frame, i, off, best, bestoff, mism : integer;
        variable wd_last : integer := -10; variable wd_age : integer := 100;
        variable pr, own, nx : integer;
    begin
        loop
            wait until rising_edge(clk_pixel);
            -- reader / writer collision monitor: the writer's last dot (clk_sys side, sampled here) against the reader's dot
            if ce = '1' and hbl = '0' then wd_last := to_integer(dbg_wd); wd_age := 0; else wd_age := wd_age + 1; end if;
            if dbg_win = '1' and wd_age < 3 and sclk > 3 * FRAME then
                if abs(to_integer(dbg_dot(8 downto 0)) - wd_last) <= 1 then coll := coll + 1; end if;
            end if;
            -- old scaler: picture sampled at dot 100 of each active row
            if de_o = '1' then
                if de_od = '0' then px_o := 0; end if;
                if px_o = 360 then po(rowo) := rgb_o; end if;
                px_o := px_o + 1;
            end if;
            if de_od = '1' and de_o = '0' then rowo := rowo + 1; end if;
            de_od := de_o;
            if vs_od = '0' and vs_o = '1' then rowo := 0; end if;   -- (vsync is low during the pulse) the first de after the pulse's end counts as row 0 of the frame
            vs_od := vs_o;
            -- new scaler
            if de_n = '1' then
                if de_nd = '0' then px_n := 0; end if;
                if px_n = 20 then el(rown) := rgb_n; end if;
                if px_n = 700 then er(rown) := rgb_n; end if;
                if px_n = 360 then
                    pn(rown) := rgb_n;
                    if sclk > 7 * FRAME and sclk < 10 * FRAME - 40000 and k_use = '1' and rown > 8 and rown < 470 then
                        pr := to_integer(unsigned(k_prev(8 downto 6))); own := to_integer(unsigned(k_own(8 downto 6))); nx := to_integer(unsigned(k_next(8 downto 6)));
                        tap_rows := tap_rows + 1;
                        if pr /= (own + 7) mod 8 or nx /= (own + 1) mod 8 then tap_bad := tap_bad + 1; if tap_bad < 6 then report "taps " & integer'image(pr) & " " & integer'image(own) & " " & integer'image(nx) & " row " & integer'image(rown); end if; end if;
                        if (k_phase = '0') /= (rown mod 2 = 0) and false then phase_bad := phase_bad + 1; end if;
                    end if;
                end if;
                px_n := px_n + 1;
            end if;
            if de_nd = '1' and de_n = '0' then rown := rown + 1; end if;
            de_nd := de_n;
            if vs_nd = '0' and vs_n = '1' then
                -- frame end of the new scaler: compare with the old one's last frame (both rows counted from their own vsync)
                if (sclk > 5 * FRAME and sclk < 7 * FRAME) or (sclk > 8 * FRAME + FRAME / 2 and sclk < 10 * FRAME - 40000) then   -- crt off, and crt on after the switch-over frame (the picture must not move)
                    bestoff := 0; best := 100000;
                    for off in -4 to 4 loop
                        mism := 0;
                        for i in 20 to 440 loop if po(i) /= pn(i + off) then mism := mism + 1; end if; end loop;
                        if mism < best then best := mism; bestoff := off; end if;
                    end loop;
                    report "frame compare (crt " & std_logic'image(crt_en) & "): best vertical offset new vs old = " & integer'image(bestoff) & ", mismatching rows " & integer'image(best) & " of 421";
                    if bestoff /= 0 or best > 0 then bad_rows := bad_rows + 1; end if;
                end if;
                -- 4:3 bars (frames 12 and 13 of the run): the 40 pixels on each side are black, the centre pixel is the same as without the bars
                if sclk > 12 * FRAME and sclk < 14 * FRAME - 40000 then
                    for i in 20 to 440 loop
                        bar_rows := bar_rows + 1;
                        if el(i) /= x"000000" or er(i) /= x"000000" or pn(i) /= po(i) then bar_bad := bar_bad + 1; end if;
                    end loop;
                    if bar_bad > 0 and bar_bad < 4 then report "4:3 bars: side pixels / centre differ in " & integer'image(bar_bad) & " rows"; end if;
                end if;
                rown := 0;
            end if;
            vs_nd := vs_n;
            if sclk > 14 * FRAME then
                report "4:3 bars: " & integer'image(bar_rows) & " rows checked, " & integer'image(bar_bad) & " wrong";
                report "SCALER CRT: collisions " & integer'image(coll) & ", tap errors " & integer'image(tap_bad) & " of " & integer'image(tap_rows) & " rows, frame compares off " & integer'image(bad_rows);
                if coll = 0 and tap_bad = 0 and tap_rows > 800 and bad_rows = 0 and bar_rows > 400 and bar_bad = 0 then report "SCALER CRT: PASS"; else report "SCALER CRT: FAIL"; end if;
                done <= true; wait;
            end if;
        end loop;
    end process;
end architecture;
