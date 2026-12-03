--
-- sc_fifo_fwft.vhd - single-clock FIFO, first word fall-through, in block RAM. New code, to replace Altera's scfifo in MiSTer's CD block (CDDA_FIFO, CDSUBC_FIFO).
-- Same behaviour as the megafunction was set up there (lpm_showahead ON, overflow and underflow checking ON): q shows the oldest word without a read, rdreq takes it,
-- a write when full and a read when empty are ignored, sclr empties it. The RAM is read every clock at the address of the head (or the next one when a read happens in
-- the same clock); a word written in the clock before is handed past the RAM in a bypass register.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sc_fifo_fwft is
    generic (WIDTH : natural := 8; DEPTH : natural := 512);
    port (
        clock : in  std_logic;
        sclr  : in  std_logic;
        data  : in  std_logic_vector(WIDTH - 1 downto 0);
        wrreq : in  std_logic;
        rdreq : in  std_logic;
        q     : out std_logic_vector(WIDTH - 1 downto 0);
        empty : out std_logic;
        full  : out std_logic
    );
end entity;

architecture rtl of sc_fifo_fwft is
    type ram_t is array (0 to DEPTH - 1) of std_logic_vector(WIDTH - 1 downto 0);
    signal ram     : ram_t;
    signal wr_ptr, rd_ptr : natural range 0 to DEPTH - 1 := 0;
    signal count   : natural range 0 to DEPTH := 0;
    signal ram_q   : std_logic_vector(WIDTH - 1 downto 0) := (others => '0');
    signal byp     : std_logic := '0';
    signal byp_d   : std_logic_vector(WIDTH - 1 downto 0) := (others => '0');
    signal empty_i, full_i, wr_ok, rd_ok : std_logic;
    signal rd_addr : natural range 0 to DEPTH - 1;

    function nxt(p : natural) return natural is
    begin
        if p = DEPTH - 1 then return 0; else return p + 1; end if;
    end function;
begin
    empty_i <= '1' when count = 0 else '0';
    full_i  <= '1' when count = DEPTH else '0';
    wr_ok   <= wrreq and not full_i;
    rd_ok   <= rdreq and not empty_i;
    rd_addr <= nxt(rd_ptr) when rd_ok = '1' else rd_ptr;

    process (clock)
    begin
        if rising_edge(clock) then
            if sclr = '1' then
                wr_ptr <= 0; rd_ptr <= 0; count <= 0; byp <= '0';
            else
                if wr_ok = '1' then ram(wr_ptr) <= data; wr_ptr <= nxt(wr_ptr); end if;
                if rd_ok = '1' then rd_ptr <= nxt(rd_ptr); end if;
                if wr_ok = '1' and rd_ok = '0' then count <= count + 1;
                elsif wr_ok = '0' and rd_ok = '1' then count <= count - 1; end if;
                if wr_ok = '1' and wr_ptr = rd_addr then byp <= '1'; else byp <= '0'; end if;
                byp_d <= data;
            end if;
            ram_q <= ram(rd_addr);
        end if;
    end process;

    q     <= byp_d when byp = '1' else ram_q;
    empty <= empty_i;
    full  <= full_i;
end architecture;
