-- tb_p2.vhd: runs pcehero_p2_top in simulation and decodes its UART (8N1) against expected_writes.txt.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_p2 is end entity;

architecture sim of tb_p2 is
    constant DIV : natural := 8;
    signal clk50 : std_logic := '0';
    signal s2    : std_logic := '1';
    signal led   : std_logic_vector(4 downto 0);
    signal tx    : std_logic;
begin
    clk50 <= not clk50 after 10 ns;

    dut : entity work.pcehero_p2_top
        generic map (UART_DIV => DIV, RST_BITS => 14)
        port map (clk50 => clk50, s2 => s2, led => led, uart_tx => tx);

    rx : process
        file f : text;
        variable ln : line;
        variable exp : line;
        variable c : std_logic_vector(7 downto 0);
        variable got : string(1 to 9);
        variable n, lines_ok, lines_bad, pass : natural := 0;
        variable st : file_open_status;
        type exp_t is array (0 to 31) of string(1 to 9);
        variable ex : exp_t;
        variable bit_t : time := 23333 ps * DIV;   -- clk_sys period 23.333 ns
        variable idx : integer;
        variable phase : natural := 0;
        variable k : natural;
    begin
        file_open(st, f, "expected_writes.txt", READ_MODE);
        assert st = OPEN_OK report "no expected_writes.txt" severity failure;
        for i in 0 to 31 loop
            readline(f, exp);
            ex(i) := exp.all(1 to 9);
        end loop;
        file_close(f);

        -- receive characters
        idx := -1; k := 0;
        loop
            wait until falling_edge(tx);
            wait for bit_t * 3 / 2;
            for b in 0 to 7 loop
                c(b) := tx;
                wait for bit_t;
            end loop;
            -- (stop bit consumed by the wait above reaching its middle)
            if n < 40 then report "RX " & to_hstring(c) & " t=" & time'image(now); n := n + 1; end if;
            if c = x"23" then
                idx := 0; k := 0;                       -- header '#': next line is entry 0
            elsif c = x"0A" then
                if idx >= 0 and k = 9 then
                    if got = ex(idx) then lines_ok := lines_ok + 1;
                    else
                        lines_bad := lines_bad + 1;
                        report "LINE " & integer'image(idx) & " got '" & got & "' expected '" & ex(idx) & "'" severity warning;
                    end if;
                    idx := idx + 1;
                    if idx = 32 then
                        report "PASS LINES ok=" & integer'image(lines_ok) & " bad=" & integer'image(lines_bad) &
                               " leds=" & to_string(led);
                        std.env.stop;
                    end if;
                end if;
                k := 0;
            else
                if k < 9 then k := k + 1; got(k) := character'val(to_integer(unsigned(c))); end if;
            end if;
        end loop;
    end process;

    ledlog : process (led) begin report "LED " & to_string(led) & " t=" & time'image(now); end process;
    txlog : process (tx) variable n : natural := 0; begin if n < 6 then report "TX " & std_logic'image(tx) & " t=" & time'image(now); n := n + 1; end if; end process;

    watchdog : process begin
        wait for 40 ms;
        report "TIMEOUT leds=" & to_string(led) severity failure;
    end process;
end architecture;
