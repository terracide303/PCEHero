--
-- sdpram.vhd - simple dual-port RAM for PCEHero (yosys / ECP5 block RAM)
--
-- One write port, one read port, one clock. Read is registered and returns
-- the OLD contents when the same address is written in the same cycle. This
-- is the shape yosys maps to a single DP16KD; a RAM with a second write port
-- falls back to flip-flops (docs/dev/PHASE0-TOOLCHAIN-RESULTS.md, 2026-12-02).
-- Written new for PCEHero; no upstream code.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sdpram is
    generic (
        addr_width : integer := 8;
        data_width : integer := 8
    );
    port (
        clock     : in  std_logic;
        wr_addr   : in  std_logic_vector(addr_width-1 downto 0);
        wr_data   : in  std_logic_vector(data_width-1 downto 0);
        wr_en     : in  std_logic;
        rd_addr   : in  std_logic_vector(addr_width-1 downto 0);
        rd_data   : out std_logic_vector(data_width-1 downto 0)
    );
end entity;

architecture rtl of sdpram is
    type ram_t is array (0 to 2**addr_width - 1) of std_logic_vector(data_width-1 downto 0);
    signal ram : ram_t := (others => (others => '0'));
begin
    process (clock)
    begin
        if rising_edge(clock) then
            if wr_en = '1' then
                ram(to_integer(unsigned(wr_addr))) <= wr_data;
            end if;
            rd_data <= ram(to_integer(unsigned(rd_addr)));
        end if;
    end process;
end architecture;
