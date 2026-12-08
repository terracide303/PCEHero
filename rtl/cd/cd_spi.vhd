--
-- cd_spi.vhd - the MCU's way to the CD block (SPI target 5 of the FPGA Companion link). New code. It does what MiSTer's `hps_ext.v` and the CD part of `TurboGrafx16.sv` do for the
-- HPS, but on the byte interface of mcu_spi.v (strobe / start / data), so the drive can run as software on the MCU (firmware/pcecd, MiSTer's own drive code).
--
-- Messages (the first byte after the target byte is the command; it comes with `start`):
--   0  GET     MCU reads: one dummy byte, then the request counter (1 byte), then 14 bytes: the seven 16-bit words of the pending request, low byte first. Words 0 to 5 are the 96-bit
--              SCSI command (or 80-bit info word); word 6: low byte = type (0 command, 1 info data, 2 next sector please, 255 reset), bit 15 = fast seek flag.
--   1  SET     MCU writes 4 bytes: status, message, flags low, flags high (flags bit 0: the drive asks for MODE SELECT data, bit 1: region). Applied after the 4th byte.
--   2  DATA    MCU writes: channel byte (2 data, 3 audio, 4 subcode), header word (length low, then bit 15 = data mode flag and length bits 14:8), then `length` bytes. Each byte goes to the CD block
--              with the strobe of its channel.
--   3  STATUS  MCU reads: one dummy byte, then the request counter, then flags (bit 0: the CD block's data FIFO is half full).
--   5  BRM_SET MCU writes: address low byte, address high byte (3 bits), then any number of data bytes: byte n goes to the backup memory at address + n (the address pointer then stays after the last byte).
--   6  BRM_GET MCU reads: one dummy byte, then the backup memory bytes from the address pointer on (pointer + 1 after each byte). Starting this command clears the `dirty` flag.
--   4  ENABLE  MCU writes 1 byte: bit 1 = the Arcade Card is on (AC_EN of the core, phase 8; older firmware sends bit 1 = 0), bit 0 = the CD unit is on (CD_EN of the core: a CD is mounted and the System Card is loaded). Kept across the FPGA's own resets and also accepted while the FPGA is in reset; only the MCU changes it.
-- cd_int stays low-active-free: it is high while the request counter has changed since the MCU last read it with GET or STATUS.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cd_spi is
    port (
        clk          : in  std_logic;
        reset        : in  std_logic;
        -- byte interface to mcu_spi.v
        in_strobe    : in  std_logic;
        in_start     : in  std_logic;
        in_data      : in  std_logic_vector(7 downto 0);
        out_data     : out std_logic_vector(7 downto 0);
        cd_int       : out std_logic;
        -- the CD block
        cd_comm      : in  std_logic_vector(95 downto 0);
        cd_comm_send : in  std_logic;
        cd_dout      : in  std_logic_vector(79 downto 0);
        cd_dout_send : in  std_logic;
        cd_dat_req   : in  std_logic;                      -- CD_DATA_END: the block wants the next sector
        cd_reset_req : in  std_logic;                      -- CD_RESET
        fast_seek    : in  std_logic;
        fifo_half    : in  std_logic;
        cd_stat      : out std_logic_vector(7 downto 0);
        cd_msg       : out std_logic_vector(7 downto 0);
        cd_stat_get  : out std_logic;
        cd_dout_req  : out std_logic;
        cd_region    : out std_logic;
        cd_en        : out std_logic;
        ac_en        : out std_logic;                      -- ENABLE bit 1 (optional: leave open when there is no Arcade Card)
        cd_data      : out std_logic_vector(7 downto 0);
        cd_data_wr   : out std_logic;
        cd_audio_wr  : out std_logic;
        cd_subcd_wr  : out std_logic;
        cd_dm        : out std_logic;
        -- the backup memory of the CD unit (pce_brm.v); all optional
        brm_dirty    : in  std_logic := '0';                 -- STATUS bit 1: the core wrote the backup memory since the MCU last started reading it
        brm_wa       : out std_logic_vector(10 downto 0) := (others => '0');
        brm_wd       : out std_logic_vector(7 downto 0) := (others => '0');
        brm_we       : out std_logic;
        brm_ra       : out std_logic_vector(10 downto 0);
        brm_rd       : in  std_logic_vector(7 downto 0) := (others => '0');   -- the byte at brm_ra, one clock later
        brm_dirty_clr : out std_logic
    );
end entity;

architecture rtl of cd_spi is
    signal req_cnt   : unsigned(7 downto 0) := (others => '0');
    signal req_seen  : unsigned(7 downto 0) := (others => '0');
    signal req_words : std_logic_vector(111 downto 0) := (others => '0');
    signal old_comm, old_dout, old_dat, old_rst : std_logic := '0';

    signal command   : std_logic_vector(7 downto 0) := (others => '0');
    signal state     : natural range 0 to 255 := 0;
    signal s_stat, s_msg, s_flags : std_logic_vector(7 downto 0) := (others => '0');
    signal chan      : std_logic_vector(7 downto 0) := (others => '0');
    signal len_lo    : std_logic_vector(7 downto 0) := (others => '0');
    signal len_cnt   : unsigned(14 downto 0) := (others => '0');
    signal dm_r      : std_logic := '0';
    signal data_r    : std_logic_vector(7 downto 0) := (others => '0');
    signal out_r     : std_logic_vector(7 downto 0) := (others => '0');
    signal en_r      : std_logic := '0';
    signal ac_r      : std_logic := '0';
    signal brm_ptr   : unsigned(10 downto 0) := (others => '0');
begin
    brm_ra <= std_logic_vector(brm_ptr);
    cd_en    <= en_r;
    ac_en    <= ac_r;
    out_data <= out_r;
    cd_int   <= '1' when req_cnt /= req_seen else '0';
    cd_data  <= data_r;
    cd_dm    <= dm_r;


    -- ENABLE (command 4) is handled apart from the rest, so that it also works while the core is held in reset (the firmware mounts a disc before it releases the reset)
    process (clk)
        variable en_pending : boolean := false;
    begin
        if rising_edge(clk) then
            if in_strobe = '1' then
                if in_start = '1' then en_pending := (in_data = x"04");
                elsif en_pending then en_r <= in_data(0); ac_r <= in_data(1); en_pending := false;
                end if;
            end if;
        end if;
    end process;

    process (clk)
        variable idx : natural;
    begin
        if rising_edge(clk) then
            -- one-clock pulses to the CD block
            cd_stat_get <= '0'; cd_dout_req <= '0'; cd_data_wr <= '0'; cd_audio_wr <= '0'; cd_subcd_wr <= '0'; brm_we <= '0'; brm_dirty_clr <= '0';

            if reset = '1' then
                req_cnt <= (others => '0'); req_seen <= (others => '0'); state <= 0; command <= (others => '0');
                old_comm <= '0'; old_dout <= '0'; old_dat <= '0'; old_rst <= '0'; cd_region <= '0';
                cd_stat <= (others => '0'); cd_msg <= (others => '0');
            else
                -- events from the CD block become requests for the MCU, as in TurboGrafx16.sv (cd_in): one request per event, in this priority
                old_comm <= cd_comm_send; old_dout <= cd_dout_send; old_dat <= cd_dat_req; old_rst <= cd_reset_req;
                if cd_comm_send = '1' and old_comm = '0' then
                    req_words <= fast_seek & "000000000000000" & cd_comm; req_cnt <= req_cnt + 1;
                elsif cd_dout_send = '1' and old_dout = '0' then
                    req_words <= x"0001" & x"0000" & cd_dout; req_cnt <= req_cnt + 1;
                elsif cd_dat_req = '1' and old_dat = '0' then
                    req_words(111 downto 96) <= x"0002"; req_cnt <= req_cnt + 1;
                elsif cd_reset_req = '1' and old_rst = '0' then
                    req_words(111 downto 96) <= x"00FF"; req_cnt <= req_cnt + 1;
                end if;

                -- the MCU's messages
                if in_strobe = '1' then
                    if in_start = '1' then
                        command <= in_data; state <= 0; out_r <= (others => '0');
                        if in_data = x"06" then brm_dirty_clr <= '1'; end if;
                    else
                        if state /= 255 then state <= state + 1; end if;
                        if command = x"00" then                              -- GET: dummy byte (state 0), then the counter, then the words
                            if state = 0 then out_r <= std_logic_vector(req_cnt); req_seen <= req_cnt;
                            else
                                idx := state - 1;
                                if idx < 14 then out_r <= req_words(idx * 8 + 7 downto idx * 8); end if;
                            end if;
                        elsif command = x"03" then                           -- STATUS
                            if state = 0 then out_r <= std_logic_vector(req_cnt); req_seen <= req_cnt;
                            elsif state = 1 then out_r <= "000000" & brm_dirty & fifo_half; end if;
                        elsif command = x"05" then                           -- BRM_SET: address low, address high, data bytes
                            if state = 0 then brm_ptr(7 downto 0) <= unsigned(in_data);
                            elsif state = 1 then brm_ptr(10 downto 8) <= unsigned(in_data(2 downto 0));
                            else brm_wa <= std_logic_vector(brm_ptr); brm_wd <= in_data; brm_we <= '1'; brm_ptr <= brm_ptr + 1; end if;
                        elsif command = x"06" then                           -- BRM_GET: every byte clocked loads the next one (the first, a dummy byte, loads byte 0)
                            out_r <= brm_rd; brm_ptr <= brm_ptr + 1;
                        elsif command = x"01" then                           -- SET: status, message, flags low, flags high
                            if state = 0 then s_stat <= in_data;
                            elsif state = 1 then s_msg <= in_data;
                            elsif state = 2 then s_flags <= in_data;
                            elsif state = 3 then
                                cd_stat <= s_stat; cd_msg <= s_msg; cd_region <= s_flags(1);
                                if s_flags(0) = '1' then cd_dout_req <= '1'; else cd_stat_get <= '1'; end if;
                            end if;
                        elsif command = x"02" then                           -- DATA: channel, header word, bytes
                            if state = 0 then chan <= in_data;
                            elsif state = 1 then len_lo <= in_data;
                            elsif state = 2 then dm_r <= in_data(7); len_cnt <= unsigned(in_data(6 downto 0) & len_lo);
                            elsif len_cnt /= 0 then
                                data_r <= in_data; len_cnt <= len_cnt - 1;
                                if chan = x"02" then cd_data_wr <= '1';
                                elsif chan = x"03" then cd_audio_wr <= '1';
                                elsif chan = x"04" then cd_subcd_wr <= '1'; end if;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;
end architecture;
