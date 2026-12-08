-- tb_scaler_dump_switch.vhd: the real four-line scaler (pce_scaler_crt) with a console that stops and restarts at other line phases (what a game switch does), raster written to raster.txt
-- for tb_hdmi_audio.v (-DREAL), which replays it into hdmi_audio_tx; tools check_hdmi_audio.py then decodes the TMDS words (sample ramp must never jump or stop). Idle 1 frame, console 2 frames,
-- idle 1 frame, console (another phase) 2 frames, a 100-line pause, console (another phase) 2 frames, idle. New for PCEHero (board report 2026-12-08: sound dies after a few game switches).
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use std.textio.all;
entity tb_scaler_dump_switch is end entity;
architecture sim of tb_scaler_dump_switch is
    signal clk_sys, clk_pixel : std_logic := '0';
    signal h, v : integer := 0;
    signal hbl, ce, vbl, vs : std_logic;
    signal r, g, b : std_logic_vector(2 downto 0);
    signal rgb : std_logic_vector(23 downto 0); signal de, hsync, vsync, act_row, last_row : std_logic;
    signal done : boolean := false;
    signal src_on : boolean := false;
    signal sclk : integer := 0;
    signal crt_en : std_logic := '0';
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
            if sclk = 1 * FRAME then src_on <= true; h <= 0; v <= 0; end if;
            if sclk = 3 * FRAME then src_on <= false; end if;
            if sclk = 4 * FRAME then src_on <= true; h <= 1000; v <= 100; end if;   -- another line phase, in the middle of a frame
            if sclk = 6 * FRAME then src_on <= false; end if;
            if sclk = 6 * FRAME + 100 * 2730 then src_on <= true; h <= 1500; v <= 7; end if;   -- a SHORT pause (100 lines: too short for the loss detection) and a new line phase
            if sclk = 8 * FRAME then src_on <= false; end if;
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
    dut : entity work.pce_scaler_crt port map (clk_sys, ce, r, g, b, vs, hbl, vbl, "00", clk_pixel, rgb, de, hsync, vsync, act_row, last_row, crt_en, open, open, open, open, open, open, open, open);

    crt_en <= '1' when sclk > 4 * FRAME else '0';   -- scanlines switch on in the middle of the run, too

    writer : process
        file f : text open write_mode is "raster.txt";
        variable l : line;
        variable n : integer := 0;
    begin
        loop
            wait until rising_edge(clk_pixel);
            write(l, std_logic'image(de)(2)); write(l, std_logic'image(hsync)(2)); write(l, std_logic'image(vsync)(2));
            write(l, std_logic'image(act_row)(2)); write(l, std_logic'image(last_row)(2)); write(l, ' ');
            hwrite(l, rgb); writeline(f, l);
            n := n + 1; exit when n > 4800000;
        end loop;
        done <= true; wait;
    end process;
end architecture;
