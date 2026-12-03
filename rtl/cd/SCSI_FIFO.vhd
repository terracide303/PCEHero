-- SCSI_FIFO: replaces the Quartus-generated dcfifo wrapper of MiSTer's CD block (4096 x 8, two clocks, first word fall-through). Same entity name and ports.
library ieee;
use ieee.std_logic_1164.all;
entity SCSI_FIFO is
    port (
        aclr    : in  std_logic := '0';
        data    : in  std_logic_vector(7 downto 0);
        rdclk   : in  std_logic;
        rdreq   : in  std_logic;
        wrclk   : in  std_logic;
        wrreq   : in  std_logic;
        q       : out std_logic_vector(7 downto 0);
        rdempty : out std_logic;
        wrfull  : out std_logic
    );
end entity;
architecture rtl of SCSI_FIFO is
begin
    f : entity work.dc_fifo_fwft generic map (WIDTH => 8, ABITS => 12)
        port map (aclr => aclr, data => data, wrclk => wrclk, wrreq => wrreq, rdclk => rdclk, rdreq => rdreq, q => q, rdempty => rdempty, wrfull => wrfull);
end architecture;
