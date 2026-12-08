-- tb_cd_spi.vhd: cd_spi at byte level, played by a model of the MCU (the bytes mcu_spi.v would hand over: strobe with start for the command, strobes for the rest).
-- Checks: events from the CD block become requests (GET reads them back byte for byte, the interrupt follows the counter), SET gives the status pulses with the right values and flags,
-- DATA gives one strobe per byte on the right channel with the right data and the data-mode flag, STATUS reports the FIFO flag.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity tb_cd_spi is end entity;
architecture sim of tb_cd_spi is
    signal clk : std_logic := '0';
    signal reset, in_strobe, in_start : std_logic := '0';
    signal in_data, out_data : std_logic_vector(7 downto 0) := (others => '0');
    signal cd_int : std_logic;
    signal cd_comm : std_logic_vector(95 downto 0) := (others => '0');
    signal cd_comm_send, cd_dout_send, cd_dat_req, cd_reset_req, fast_seek, fifo_half : std_logic := '0';
    signal cd_dout : std_logic_vector(79 downto 0) := (others => '0');
    signal cd_stat, cd_msg, cd_data : std_logic_vector(7 downto 0);
    signal cd_en : std_logic;
    signal cd_stat_get, cd_dout_req, cd_region, cd_data_wr, cd_audio_wr, cd_subcd_wr, cd_dm : std_logic;
    signal errors : natural := 0;
    signal n_data, n_audio, n_sub : natural := 0;
    signal data_sum, audio_sum : natural := 0;
    signal stat_pulses, dout_req_pulses : natural := 0;
    signal last_stat, last_msg : std_logic_vector(7 downto 0) := (others => '0');
    -- backup memory model (what pce_brm.v does: registered read, a dirty flag set by the core's writes)
    type mem_t is array (0 to 2047) of std_logic_vector(7 downto 0);
    signal mem : mem_t := (others => (others => '0'));
    signal brm_wa, brm_ra : std_logic_vector(10 downto 0);
    signal brm_wd, brm_rd : std_logic_vector(7 downto 0) := (others => '0');
    signal brm_we, brm_dirty_clr, brm_dirty, core_we : std_logic := '0';
begin
    process (clk) begin
        if rising_edge(clk) then
            if brm_we = '1' then mem(to_integer(unsigned(brm_wa))) <= brm_wd; end if;
            brm_rd <= mem(to_integer(unsigned(brm_ra)));
            if core_we = '1' then brm_dirty <= '1'; elsif brm_dirty_clr = '1' then brm_dirty <= '0'; end if;
        end if;
    end process;
    clk <= not clk after 10 ns;
    dut : entity work.cd_spi port map (clk, reset, in_strobe, in_start, in_data, out_data, cd_int, cd_comm, cd_comm_send, cd_dout, cd_dout_send, cd_dat_req, cd_reset_req, fast_seek, fifo_half,
                                       cd_stat, cd_msg, cd_stat_get, cd_dout_req, cd_region, cd_en, cd_data => cd_data, cd_data_wr => cd_data_wr, cd_audio_wr => cd_audio_wr, cd_subcd_wr => cd_subcd_wr, cd_dm => cd_dm,
                                       brm_dirty => brm_dirty, brm_wa => brm_wa, brm_wd => brm_wd, brm_we => brm_we, brm_ra => brm_ra, brm_rd => brm_rd, brm_dirty_clr => brm_dirty_clr);
    -- observers
    process (clk) begin
        if rising_edge(clk) then
            if cd_data_wr = '1' then n_data <= n_data + 1; data_sum <= data_sum + to_integer(unsigned(cd_data)); end if;
            if cd_audio_wr = '1' then n_audio <= n_audio + 1; audio_sum <= audio_sum + to_integer(unsigned(cd_data)); end if;
            if cd_subcd_wr = '1' then n_sub <= n_sub + 1; end if;
            if cd_stat_get = '1' then stat_pulses <= stat_pulses + 1; last_stat <= cd_stat; last_msg <= cd_msg; end if;
            if cd_dout_req = '1' then dout_req_pulses <= dout_req_pulses + 1; end if;
        end if;
    end process;

    process
        procedure byte(b : std_logic_vector(7 downto 0); is_start : std_logic) is
        begin
            wait until rising_edge(clk); in_data <= b; in_start <= is_start; in_strobe <= '1';
            wait until rising_edge(clk); in_strobe <= '0'; in_start <= '0';
            for i in 1 to 6 loop wait until rising_edge(clk); end loop;          -- bytes arrive at most every 8 clocks (20 MHz SPI at 42.9 MHz)
        end procedure;
        procedure rd(variable r : out std_logic_vector(7 downto 0)) is
        begin
            r := out_data;                                                        -- the byte now on MISO is the one the MCU clocks in during the next byte transfer
            byte(x"00", '0');
        end procedure;
        variable r : std_logic_vector(7 downto 0);
        variable cmdv : std_logic_vector(95 downto 0);
        variable exp : std_logic_vector(111 downto 0);
        variable bad : natural := 0;
        procedure check(c : boolean; msg : string) is begin if not c then bad := bad + 1; report "FAIL: " & msg severity error; end if; end procedure;
    begin
        reset <= '1'; wait for 100 ns; reset <= '0'; wait for 100 ns;
        -- 1. a command from the CD block
        for i in 0 to 11 loop cmdv(i * 8 + 7 downto i * 8) := std_logic_vector(to_unsigned(16#A0# + i, 8)); end loop;
        fast_seek <= '1';
        cd_comm <= cmdv; wait until rising_edge(clk); cd_comm_send <= '1'; wait until rising_edge(clk); cd_comm_send <= '0'; wait for 50 ns;
        check(cd_int = '1', "interrupt after a command");
        byte(x"00", '1'); byte(x"00", '0');                                       -- GET command, dummy byte
        rd(r); check(r = x"01", "request counter 1");
        for i in 0 to 11 loop rd(r); check(r = std_logic_vector(to_unsigned(16#A0# + i, 8)), "command byte " & integer'image(i)); end loop;
        rd(r); check(r = x"00", "type low byte (command = 0)");
        rd(r); check(r = x"80", "fast seek flag in the high byte");
        check(cd_int = '0', "interrupt cleared by GET");
        -- 2. info data, next sector, reset
        cd_dout <= x"0123456789ABCDEF0123"; wait until rising_edge(clk); cd_dout_send <= '1'; wait until rising_edge(clk); cd_dout_send <= '0';
        byte(x"00", '1'); byte(x"00", '0'); rd(r); check(r = x"02", "counter 2");
        rd(r); check(r = x"23", "info byte 0"); rd(r); check(r = x"01", "info byte 1");
        for i in 2 to 9 loop rd(r); end loop; rd(r); rd(r); rd(r); check(r = x"01", "type 1 after the 12 bytes read so far");
        wait until rising_edge(clk); cd_dat_req <= '1'; wait until rising_edge(clk); cd_dat_req <= '0';
        byte(x"00", '1'); byte(x"00", '0'); rd(r); check(r = x"03", "counter 3");
        for i in 0 to 11 loop rd(r); end loop; rd(r); check(r = x"02", "type 2 (next sector)");
        wait until rising_edge(clk); cd_reset_req <= '1'; wait until rising_edge(clk); cd_reset_req <= '0';
        fifo_half <= '1'; wait for 40 ns;
        byte(x"03", '1'); byte(x"00", '0'); rd(r); check(r = x"04", "STATUS counter 4"); rd(r); check(r = x"01", "STATUS fifo flag");
        -- 3. SET: status 0x00 message 0x00 (good), then status 0x02 message 0x05 with the info request flag and region
        byte(x"01", '1'); byte(x"00", '0'); byte(x"00", '0'); byte(x"00", '0'); byte(x"00", '0'); wait for 40 ns;
        byte(x"01", '1'); byte(x"02", '0'); byte(x"05", '0'); byte(x"03", '0'); byte(x"00", '0'); wait for 40 ns;
        check(stat_pulses = 1 and dout_req_pulses = 1, "SET pulses: stat " & integer'image(stat_pulses) & " dout_req " & integer'image(dout_req_pulses));
        check(last_stat = x"00" and last_msg = x"00", "status of the first SET");
        check(cd_region = '1', "region flag");
        -- 4. DATA: 5 bytes on the data channel, data mode set; 3 bytes of audio; 2 of subcode
        byte(x"02", '1'); byte(x"02", '0'); byte(x"05", '0'); byte(x"80", '0');
        for i in 1 to 5 loop byte(std_logic_vector(to_unsigned(i * 10, 8)), '0'); end loop;
        wait for 100 ns; check(n_data = 5 and data_sum = 150 and cd_dm = '1', "data channel: " & integer'image(n_data) & " bytes, sum " & integer'image(data_sum));
        byte(x"02", '1'); byte(x"03", '0'); byte(x"03", '0'); byte(x"00", '0'); byte(x"01", '0'); byte(x"02", '0'); byte(x"03", '0');
        wait for 100 ns; check(n_audio = 3 and audio_sum = 6 and cd_dm = '0', "audio channel: " & integer'image(n_audio) & " bytes");
        byte(x"02", '1'); byte(x"04", '0'); byte(x"02", '0'); byte(x"00", '0'); byte(x"07", '0'); byte(x"08", '0'); byte(x"09", '0');   -- one byte too many: must be ignored
        wait for 100 ns; check(n_sub = 2 and n_data = 5, "subcode channel: " & integer'image(n_sub) & " bytes");
        -- 5. ENABLE: the MCU switches the CD unit on and off; the FPGA's own reset does not change it
        check(cd_en = '0', "cd_en off at power-up");
        byte(x"04", '1'); byte(x"01", '0'); wait for 40 ns; check(cd_en = '1', "cd_en on after ENABLE 1");
        reset <= '1'; wait for 100 ns; reset <= '0'; wait for 50 ns; check(cd_en = '1', "cd_en kept across a reset");
        byte(x"04", '1'); byte(x"00", '0'); wait for 40 ns; check(cd_en = '0', "cd_en off after ENABLE 0");
        reset <= '1'; wait for 50 ns; byte(x"04", '1'); byte(x"01", '0'); wait for 40 ns; check(cd_en = '1', "ENABLE is accepted while the core is in reset"); reset <= '0'; wait for 50 ns; check(cd_en = '1', "cd_en still on after the reset ends");
        -- 6. backup memory: BRM_SET writes at an address (low, high), BRM_GET reads back from the pointer, the dirty flag follows the core's writes and is cleared by starting BRM_GET
        byte(x"05", '1'); byte(x"10", '0'); byte(x"01", '0'); byte(x"A1", '0'); byte(x"A2", '0'); byte(x"A3", '0'); wait for 100 ns;
        check(mem(16#110#) = x"A1" and mem(16#111#) = x"A2" and mem(16#112#) = x"A3", "BRM_SET wrote three bytes at 0x110");
        check(mem(16#10F#) = x"00" and mem(16#113#) = x"00", "BRM_SET wrote nothing else");
        byte(x"05", '1'); byte(x"10", '0'); byte(x"01", '0'); wait for 100 ns;                  -- address only: the pointer
        byte(x"06", '1'); byte(x"00", '0'); rd(r); check(r = x"A1", "BRM_GET byte 0"); rd(r); check(r = x"A2", "BRM_GET byte 1"); rd(r); check(r = x"A3", "BRM_GET byte 2");
        byte(x"05", '1'); byte(x"FE", '0'); byte(x"07", '0'); byte(x"11", '0'); byte(x"22", '0'); byte(x"33", '0'); wait for 100 ns;
        check(mem(16#7FE#) = x"11" and mem(16#7FF#) = x"22" and mem(0) = x"33", "BRM_SET wraps from 0x7FF to 0");
        check(brm_dirty = '0', "not dirty before the core writes");
        wait until rising_edge(clk); core_we <= '1'; wait until rising_edge(clk); core_we <= '0'; wait for 40 ns;
        byte(x"03", '1'); byte(x"00", '0'); rd(r); rd(r); check(r(1) = '1', "STATUS bit 1: dirty after a core write");
        byte(x"06", '1'); byte(x"00", '0'); wait for 100 ns; check(brm_dirty = '0', "BRM_GET start clears dirty");
        byte(x"03", '1'); byte(x"00", '0'); rd(r); rd(r); check(r(1) = '0', "STATUS bit 1 clear after BRM_GET");
        if bad = 0 then report "CD_SPI: PASS"; else report "CD_SPI: FAIL " & integer'image(bad); end if;
        std.env.stop; wait;
    end process;
end architecture;
