-- tb_scaler_dump.vhd: tb_scaler.vhd with an added writer: every clk_pixel the scaler's outputs (de hsync vsync act_row last_row rgb) go to raster.txt, for tb_hdmi_audio_real.v to replay into hdmi_audio_tx.
-- Original header: pce_scaler against a synthetic console (2730 clk_sys per line, 262 lines, 270 visible dots, lines 17..247 shown),
-- clk_pixel = clk_sys * 2/3 exactly. Checks raster timing, the line pairing and the horizontal stretch.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use std.textio.all;
entity tb_scaler_dump is end entity;
architecture sim of tb_scaler_dump is
    signal clk_sys, clk_pixel : std_logic := '0';
    signal h, v : integer := 0;
    signal hbl, ce, vbl, vs : std_logic;
    signal r, g, b : std_logic_vector(2 downto 0);
    signal rgb : std_logic_vector(23 downto 0); signal de, hsync, vsync, act_row, last_row : std_logic;
    signal done : boolean := false;
begin
    clk_sys <= not clk_sys after 6 ns when not done;
    clk_pixel <= not clk_pixel after 9 ns when not done;
    process (clk_sys) begin
        if rising_edge(clk_sys) then
            if h = 2729 then h <= 0; if v = 261 then v <= 0; else v <= v + 1; end if; else h <= h + 1; end if;
        end if;
    end process;
    hbl <= '0' when (h >= 400 and h < 2560) else '1';
    ce  <= '1' when ((h - 400) mod 8 = 7 and h >= 400 and h < 2560) else '0';
    vbl <= '0' when (v >= 17 and v < 248) else '1';
    vs  <= '1' when v < 3 else '0';
    r <= std_logic_vector(to_unsigned(((h - 400) / 8) / 64 mod 8, 3));
    g <= std_logic_vector(to_unsigned(((h - 400) / 8) / 8 mod 8, 3));
    b <= std_logic_vector(to_unsigned(v mod 8, 3));
    dut : entity work.pce_scaler port map (clk_sys, ce, r, g, b, vs, hbl, vbl, "00", clk_pixel, rgb, de, hsync, vsync, act_row, last_row);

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
            n := n + 1; exit when n > 1900000;
        end loop;
        wait;
    end process;

    process
        type row_t is array (0 to 719) of std_logic_vector(23 downto 0);
        variable row, prev_row : row_t;
        variable px, de_lines, bad_w, bad_h, content, blank, eq, neq, hs_bad, frames, ticks, hs_last, lines_in_frame : integer := 0;
        variable de_d, hs_d, vs_d : std_logic := '0';
        variable have_prev : boolean := false; variable nz : integer; variable same : boolean;
        variable d, er, eg : integer;
        variable first_vs_fall, vs_period : integer := 0;
    begin
        loop
            wait until rising_edge(clk_pixel);
            if de = '1' then if px < 720 then row(px) := rgb; end if; px := px + 1; end if;
            if de_d = '1' and de = '0' then
                if px /= 720 then bad_w := bad_w + 1; end if;
                nz := 0; for i in 0 to 719 loop if row(i) /= x"000000" then nz := nz + 1; end if; end loop;
                if nz = 0 then blank := blank + 1; else
                    content := content + 1;
                    for i in 0 to 719 loop
                        d := i * 270 / 720;
                        er := ((d / 64) mod 8); eg := ((d / 8) mod 8);
                        if to_integer(unsigned(row(i)(23 downto 16))) /= (er * 36 + er / 2 * 0 + 0) and to_integer(unsigned(row(i)(23 downto 21))) /= er then bad_h := bad_h + 1;
                        elsif to_integer(unsigned(row(i)(15 downto 13))) /= eg then bad_h := bad_h + 1; end if;
                    end loop;
                    if have_prev then
                        same := true; for i in 0 to 719 loop if row(i) /= prev_row(i) then same := false; end if; end loop;
                        if same then eq := eq + 1; else neq := neq + 1; end if;
                    end if;
                end if;
                prev_row := row; have_prev := (nz /= 0); px := 0; de_lines := de_lines + 1;
            end if;
            if hs_d = '1' and hsync = '0' then
                if hs_last /= 0 and (ticks - hs_last) /= 910 then hs_bad := hs_bad + 1; end if; hs_last := ticks;
            end if;
            if vs_d = '1' and vsync = '0' then
                frames := frames + 1;
                if frames = 3 then first_vs_fall := ticks; elsif frames = 4 then vs_period := ticks - first_vs_fall; end if;
            end if;
            de_d := de; hs_d := hsync; vs_d := vsync; ticks := ticks + 1;
            exit when ticks > 1900000;
        end loop;
        report "content lines " & integer'image(content) & "  blank lines " & integer'image(blank) & "  width errors " & integer'image(bad_w) &
               "  horizontal errors " & integer'image(bad_h) & "  equal-to-previous " & integer'image(eq) & " / different " & integer'image(neq) &
               "  hsync period errors " & integer'image(hs_bad) & "  frames " & integer'image(frames) & "  vsync period " & integer'image(vs_period);
        done <= true; wait;
    end process;
end architecture;
