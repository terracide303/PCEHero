-- simulation stand-in for the Verilog module `pll_video`: sys and pixel clocks in exactly 2 : 3 (24 ns / 36 ns, slightly slower than
-- the real 23.33 / 35 ns so the ratio stays exact in integer picoseconds); the 142.857 MHz TMDS clock is not generated.
library ieee; use ieee.std_logic_1164.all;
entity pll_video is port (clkin : in std_logic; clkout0, clkout1, clkout2 : out std_logic; locked : out std_logic); end entity;
architecture sim of pll_video is
    signal s, p : std_logic := '0';
begin
    s <= not s after 12 ns;
    p <= not p after 18 ns;
    clkout0 <= '0'; clkout1 <= s; clkout2 <= p;
    locked <= '0', '1' after 2 us;
end architecture;
