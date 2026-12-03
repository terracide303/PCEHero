-- simulation stand-in for the Verilog module `dvi_tx`: writes the picture it is given (what would go on the cable, before TMDS
-- encoding) to out/hdmi_N.txt, one line per active output line, 6 hex digits per pixel, one file per output frame (vsync to vsync).
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use std.textio.all;
entity dvi_tx is
    port (clk_pixel, clk_x5, reset : in std_logic; rgb : in std_logic_vector(23 downto 0); de, hsync, vsync : in std_logic;
          data_p, data_n : out std_logic_vector(2 downto 0); clk_p, clk_n : out std_logic);
end entity;
architecture sim of dvi_tx is
    function hex(v : std_logic_vector) return string is
        variable r : string(1 to v'length / 4); variable n : integer;
    begin
        for i in r'range loop
            n := to_integer(unsigned(v(v'left - (i - 1) * 4 downto v'left - (i - 1) * 4 - 3)));
            if n < 10 then r(i) := character'val(48 + n); else r(i) := character'val(87 + n); end if;
        end loop; return r;
    end function;
begin
    data_p <= "000"; data_n <= "111"; clk_p <= '0'; clk_n <= '1';
    process (clk_pixel)
        file fh : text; variable ln : line; variable st : file_open_status;
        variable n : natural := 0; variable opened : boolean := false; variable de_d, vs_d : std_logic := '0'; variable lines : natural := 0;
    begin
        if rising_edge(clk_pixel) then
            if vs_d = '1' and vsync = '0' then                 -- vsync falls: new output frame
                if opened then file_close(fh); end if;
                n := n + 1; lines := 0;
                file_open(st, fh, "out/hdmi_" & integer'image(n) & ".txt", WRITE_MODE); opened := (st = OPEN_OK);
            end if;
            if opened and de = '1' then write(ln, hex(rgb)); end if;
            if opened and de_d = '1' and de = '0' then writeline(fh, ln); lines := lines + 1; end if;
            de_d := de; vs_d := vsync;
        end if;
    end process;
end architecture;
