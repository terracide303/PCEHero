--
-- dc_fifo_fwft.vhd - dual-clock FIFO, first word fall-through, in block RAM, with gray-coded pointers. New code, to replace Altera's dcfifo in MiSTer's CD block (SCSI_FIFO).
-- Cummings-style: the write pointer crosses into the read clock domain and the read pointer into the write domain through two flip-flops in gray code; rdempty and wrfull
-- are registered flags computed against the synchronised pointer of the other side, so they are late, never early (a full flag can stay up a little after a read,
-- an empty flag a little after a write). aclr clears both sides (asynchronously). The RAM is read every read clock at the address of the head (or the next one when a read
-- happens), so q is the head whenever rdempty is low.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity dc_fifo_fwft is
    generic (WIDTH : natural := 8; ABITS : natural := 12);
    port (
        aclr    : in  std_logic := '0';
        data    : in  std_logic_vector(WIDTH - 1 downto 0);
        wrclk   : in  std_logic;
        wrreq   : in  std_logic;
        rdclk   : in  std_logic;
        rdreq   : in  std_logic;
        q       : out std_logic_vector(WIDTH - 1 downto 0);
        rdempty : out std_logic;
        wrfull  : out std_logic
    );
end entity;

architecture rtl of dc_fifo_fwft is
    type ram_t is array (0 to 2 ** ABITS - 1) of std_logic_vector(WIDTH - 1 downto 0);
    signal ram : ram_t;
    -- pointers have one extra bit to tell full from empty
    signal wptr, wptr_gray : unsigned(ABITS downto 0) := (others => '0');
    signal rptr, rptr_gray : unsigned(ABITS downto 0) := (others => '0');
    signal wq1, wq2 : unsigned(ABITS downto 0) := (others => '0');       -- write pointer (gray) in the read domain
    signal rq1, rq2 : unsigned(ABITS downto 0) := (others => '0');       -- read pointer (gray) in the write domain
    signal full_r : std_logic := '0';
    signal empty_r : std_logic := '1';
    signal ram_q : std_logic_vector(WIDTH - 1 downto 0) := (others => '0');
    signal rd_ok : std_logic;
    signal rptr_n, rptr_gray_n : unsigned(ABITS downto 0);
    signal wptr_n, wptr_gray_n : unsigned(ABITS downto 0);
    signal wr_ok : std_logic;
    signal rd_addr : unsigned(ABITS - 1 downto 0);
    function to_gray(b : unsigned) return unsigned is
    begin
        return b xor ('0' & b(b'left downto 1));
    end function;
begin
    -- write side
    wr_ok        <= wrreq and not full_r;
    wptr_n       <= wptr + 1 when wr_ok = '1' else wptr;
    wptr_gray_n  <= to_gray(wptr_n);
    process (wrclk, aclr)
    begin
        if aclr = '1' then
            wptr <= (others => '0'); wptr_gray <= (others => '0'); full_r <= '0'; rq1 <= (others => '0'); rq2 <= (others => '0');
        elsif rising_edge(wrclk) then
            wptr <= wptr_n; wptr_gray <= wptr_gray_n;
            rq1 <= rptr_gray; rq2 <= rq1;
            -- full when the next write pointer equals the read pointer with the two top gray bits inverted
            if wptr_gray_n = ((not rq2(ABITS downto ABITS - 1)) & rq2(ABITS - 2 downto 0)) then full_r <= '1'; else full_r <= '0'; end if;
        end if;
    end process;

    process (wrclk)                                 -- the RAM write has no reset
    begin
        if rising_edge(wrclk) then
            if wr_ok = '1' then ram(to_integer(wptr(ABITS - 1 downto 0))) <= data; end if;
        end if;
    end process;

    -- read side
    rd_ok        <= rdreq and not empty_r;
    rptr_n       <= rptr + 1 when rd_ok = '1' else rptr;
    rptr_gray_n  <= to_gray(rptr_n);
    rd_addr      <= rptr_n(ABITS - 1 downto 0);
    process (rdclk, aclr)
    begin
        if aclr = '1' then
            rptr <= (others => '0'); rptr_gray <= (others => '0'); empty_r <= '1'; wq1 <= (others => '0'); wq2 <= (others => '0');
        elsif rising_edge(rdclk) then
            rptr <= rptr_n; rptr_gray <= rptr_gray_n;
            wq1 <= wptr_gray; wq2 <= wq1;
            if rptr_gray_n = wq2 then empty_r <= '1'; else empty_r <= '0'; end if;
        end if;
    end process;
    process (rdclk)
    begin
        if rising_edge(rdclk) then ram_q <= ram(to_integer(rd_addr)); end if;
    end process;

    q       <= ram_q;
    rdempty <= empty_r;
    wrfull  <= full_r;
end architecture;
