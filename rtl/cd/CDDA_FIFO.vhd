-- CDDA_FIFO: replaces the Quartus-generated scfifo wrapper of MiSTer's CD block (4096 x 32, one clock, first word fall-through). Same entity name and ports.
library ieee;
use ieee.std_logic_1164.all;
entity CDDA_FIFO is
    port (
        clock : in  std_logic;
        data  : in  std_logic_vector(31 downto 0);
        rdreq : in  std_logic;
        sclr  : in  std_logic;
        wrreq : in  std_logic;
        empty : out std_logic;
        full  : out std_logic;
        q     : out std_logic_vector(31 downto 0)
    );
end entity;
architecture rtl of CDDA_FIFO is
begin
    f : entity work.sc_fifo_fwft generic map (WIDTH => 32, DEPTH => 4096)
        port map (clock => clock, sclr => sclr, data => data, wrreq => wrreq, rdreq => rdreq, q => q, empty => empty, full => full);
end architecture;
