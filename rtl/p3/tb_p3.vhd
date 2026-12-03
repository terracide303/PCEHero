-- tb_p3.vhd: runs pcehero_p3_top (core + scaler + DVI stand-in that dumps the picture) for SIM_US microseconds of 50 MHz time.
library ieee; use ieee.std_logic_1164.all;
entity tb_p3 is generic (SIM_US : natural := 100000); end entity;
architecture sim of tb_p3 is
    signal clk50 : std_logic := '0'; signal s2 : std_logic := '1';
    signal led : std_logic_vector(4 downto 0); signal tx : std_logic;
    signal dp, dn : std_logic_vector(2 downto 0); signal cp, cn : std_logic;
begin
    clk50 <= not clk50 after 10 ns;
    dut : entity work.pcehero_p3_top generic map (UART_DIV => 8, RST_BITS => 14)
        port map (clk50 => clk50, s2 => s2, led => led, uart_tx => tx, gpdi_dp => dp, gpdi_dn => dn, gpdi_clkp => cp, gpdi_clkn => cn);
    process begin
        wait for SIM_US * 1 us;
        report "SIM_DONE";
        std.env.stop; wait;
    end process;
end architecture;
