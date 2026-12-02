-- simulation stand-in for the ecppll module `pll`: 50 MHz in, 42.857 MHz out, locked after 2 us
library ieee; use ieee.std_logic_1164.all;
entity pll is port (clkin : in std_logic; clkout0 : out std_logic; locked : out std_logic); end entity;
architecture sim of pll is
    signal c : std_logic := '0';
begin
    c <= not c after 11667 ps;
    clkout0 <= c;
    locked <= '0', '1' after 2 us;
end architecture;
