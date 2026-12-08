-- tb_cd_scsi.vhd: the whole CD path in simulation, from the PC Engine's CPU to the MCU: MiSTer's CD block (cd.vhd, SCSI.vhd, with the generic FIFOs of this folder) + cd_spi + a model of the MCU.
--   * a CPU model does what the System Card BIOS does at $1800 to $1802: select the drive, send a SCSI command byte by byte with REQ/ACK, read the data phase, status and message
--   * an MCU model polls the interrupt line, reads the pending request with GET, answers the way MiSTer's drive code does (support/pcecd/pcecdd.cpp): TEST UNIT READY with status good,
--     GET DIR INFO 0 with a data message (header word 0x8004 + 4 bytes) and status good, on the same byte format as firmware/pcecd/pcecd_link.cpp sends (target-5 messages 0, 1, 2)
-- What it shows: the command reaches the MCU unchanged, the data and the status come back through the right channels, the SCSI phases come in the right order with the right values.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity tb_cd_scsi is end entity;
architecture sim of tb_cd_scsi is
    signal clk : std_logic := '0';
    signal rst_n : std_logic := '0';
    signal ext_a : std_logic_vector(20 downto 0) := (others => '0');
    signal ext_di, ext_do : std_logic_vector(7 downto 0) := (others => '0');
    signal ext_wr_n, ext_rd_n : std_logic := '1';
    signal cpu_ce : std_logic := '0';
    -- cd block <-> cd_spi
    signal cd_stat, cd_msg, cd_data : std_logic_vector(7 downto 0);
    signal cd_en : std_logic;
    signal cd_stat_get, cd_dout_req, cd_region, cd_data_wr, cd_audio_wr, cd_subcd_wr, cd_dm : std_logic;
    signal cd_comm : std_logic_vector(95 downto 0); signal cd_comm_send : std_logic;
    signal cd_dout : std_logic_vector(79 downto 0); signal cd_dout_send, cd_data_end, cd_reset : std_logic;
    signal cd_sl, cd_sr, ad_s : signed(15 downto 0);
    signal sel_n, irq_n, ram_cs_n, bram_en : std_logic;
    -- spi side
    signal in_strobe, in_start, cd_int, reset : std_logic := '0'; signal in_data, out_data : std_logic_vector(7 downto 0) := (others => '0');
    shared variable fails : natural := 0;
    signal done_cpu : boolean := false;
    signal audio_pairs : natural := 0;
    signal cpu_busy : std_logic := '0';
begin
    clk <= not clk after 11667 ps;                                  -- 42.857 MHz
    cd_blk : entity work.cd port map (
        RST_N => rst_n, CLK => clk, EN => '1', EXT_A => ext_a, EXT_DI => ext_di, EXT_DO => ext_do, EXT_WR_N => ext_wr_n, EXT_RD_N => ext_rd_n, CPU_CE => cpu_ce,
        SEL_N => sel_n, IRQ_N => irq_n, RAM_CS_N => ram_cs_n, BRAM_EN => bram_en,
        CD_STAT => cd_stat, CD_MSG => cd_msg, CD_STAT_GET => cd_stat_get, CD_COMM => cd_comm, CD_COMM_SEND => cd_comm_send,
        CD_DOUT_REQ => cd_dout_req, CD_DOUT => cd_dout, CD_DOUT_SEND => cd_dout_send, CD_REGION => cd_region, CD_RESET => cd_reset,
        CD_DATA => cd_data, CD_DATA_WR => cd_data_wr, CD_AUDIO_WR => cd_audio_wr, CD_SUBCD_WR => cd_subcd_wr, CD_DATA_END => cd_data_end, DM => cd_dm,
        CD_SL => cd_sl, CD_SR => cd_sr, AD_S => ad_s);
    link : entity work.cd_spi port map (clk, reset, in_strobe, in_start, in_data, out_data, cd_int, cd_comm, cd_comm_send, cd_dout, cd_dout_send, cd_data_end, cd_reset, '0', '0',
                                        cd_stat, cd_msg, cd_stat_get, cd_dout_req, cd_region, cd_en, cd_data => cd_data, cd_data_wr => cd_data_wr, cd_audio_wr => cd_audio_wr, cd_subcd_wr => cd_subcd_wr, cd_dm => cd_dm);

        -- audio observer: every new (cd_sl, cd_sr) pair that is not silence is recorded
    process (clk)
        variable last_l, last_r : signed(15 downto 0) := (others => '0'); variable n : natural := 0; variable bad : natural := 0;
    begin
        if rising_edge(clk) then
            if (cd_sl /= last_l or cd_sr /= last_r) then
                if cd_sl /= 0 or cd_sr /= 0 then
                    n := n + 1; audio_pairs <= n;
                    if n <= 4 then report "audio pair " & integer'image(n) & ": L " & integer'image(to_integer(cd_sl)) & " R " & integer'image(to_integer(cd_sr)); end if;
                end if;
                last_l := cd_sl; last_r := cd_sr;
            end if;
        end if;
    end process;

    -- CPU clock enable: every 6 clocks, as HUC6280.vhd does at high speed
    process (clk)
        variable n : natural := 0;
    begin
        if rising_edge(clk) then
            cpu_ce <= '0'; n := n + 1;
            if n = 6 then n := 0; cpu_ce <= '1'; end if;
        end if;
    end process;

    -- the CPU
    cpu : process
        procedure cpu_write(reg : natural; d : std_logic_vector(7 downto 0)) is
        begin
            wait until rising_edge(clk) and cpu_ce = '0';
            ext_a <= std_logic_vector(to_unsigned(16#1FF800# + reg, 21)); ext_di <= d; ext_wr_n <= '0';
            wait until rising_edge(clk) and cpu_ce = '1';
            wait until rising_edge(clk); ext_wr_n <= '1';
        end procedure;
        procedure cpu_read(reg : natural; d : out std_logic_vector(7 downto 0)) is
        begin
            wait until rising_edge(clk) and cpu_ce = '0';
            ext_a <= std_logic_vector(to_unsigned(16#1FF800# + reg, 21)); ext_rd_n <= '0';
            wait until rising_edge(clk) and cpu_ce = '1';
            d := ext_do; wait until rising_edge(clk); ext_rd_n <= '1';
        end procedure;
        variable r : std_logic_vector(7 downto 0);
        procedure wait_bus(mask, value : std_logic_vector(7 downto 0); what : string) is
            variable tries : natural := 0;
        begin
            loop
                cpu_read(0, r);
                exit when (r and mask) = value;
                tries := tries + 1;
                if tries > 200000 then report "FAIL: timeout waiting for " & what & ", $1800 = " & integer'image(to_integer(unsigned(r))) severity error; fails := fails + 1; exit; end if;
            end loop;
        end procedure;
        procedure send_cmd(cmd : std_logic_vector(7 downto 0); len : natural; b1 : std_logic_vector(7 downto 0)) is
        begin
            cpu_write(1, x"81"); cpu_write(0, x"00");                                      -- select
            for i in 0 to len - 1 loop
                wait_bus(x"D8", x"D0", "REQ in command phase");                            -- BSY, REQ, C/D, not I/O, not MSG   ($1800 bits 7,6,4,3,5)
                if i = 0 then cpu_write(1, cmd); elsif i = 1 then cpu_write(1, b1); else cpu_write(1, x"00"); end if;
                cpu_write(2, x"80");                                                       -- ACK
                wait_bus(x"40", x"00", "REQ low");
                cpu_write(2, x"00");
            end loop;
        end procedure;
        procedure finish_status(expect_status : std_logic_vector(7 downto 0)) is
        begin
            wait_bus(x"F8", x"D8", "status phase");                                         -- BSY REQ C/D I/O
            cpu_read(1, r); if r /= expect_status then report "FAIL: status byte " & integer'image(to_integer(unsigned(r))) severity error; fails := fails + 1; end if;
            cpu_write(2, x"80"); wait_bus(x"40", x"00", "REQ low (status)"); cpu_write(2, x"00");
            wait_bus(x"F8", x"F8", "message phase");                                        -- BSY REQ MSG C/D I/O
            cpu_read(1, r); if r /= x"00" then report "FAIL: message byte " & integer'image(to_integer(unsigned(r))) severity error; fails := fails + 1; end if;
            cpu_write(2, x"80"); wait_bus(x"40", x"00", "REQ low (message)"); cpu_write(2, x"00");
            wait_bus(x"80", x"00", "bus free");
        end procedure;
    begin
        rst_n <= '0'; reset <= '1'; wait for 200 ns; rst_n <= '1'; reset <= '0'; wait for 400 ns;
        -- TEST UNIT READY
        send_cmd(x"00", 6, x"00");
        finish_status(x"00");
        report "TEST UNIT READY done";
        -- GET DIR INFO, mode 0: the data phase gives first track 1 and last track 2 (BCD) and two zero bytes
        send_cmd(x"DE", 10, x"00");
        wait_bus(x"F8", x"C8", "data-in phase");                                            -- BSY REQ I/O, not C/D, not MSG
        for i in 0 to 3 loop
            wait_bus(x"40", x"40", "REQ in data phase");
            cpu_read(1, r);
            case i is
                when 0 => if r /= x"01" then report "FAIL: data 0 = " & integer'image(to_integer(unsigned(r))) severity error; fails := fails + 1; end if;
                when 1 => if r /= x"02" then report "FAIL: data 1 = " & integer'image(to_integer(unsigned(r))) severity error; fails := fails + 1; end if;
                when others => if r /= x"00" then report "FAIL: data " & integer'image(i) & " = " & integer'image(to_integer(unsigned(r))) severity error; fails := fails + 1; end if;
            end case;
            cpu_write(2, x"80"); wait_bus(x"40", x"00", "REQ low (data)"); cpu_write(2, x"00");
        end loop;
        finish_status(x"00");
        report "GET DIR INFO done";
        -- READ(6), LBA 0, 2 sectors: two data-in phases of 2048 bytes, a "next sector" request in between (the MCU sends sector 2 only then), status at the end
        cpu_write(1, x"81"); cpu_write(0, x"00");
        for i in 0 to 5 loop
            wait_bus(x"D8", x"D0", "REQ in command phase (READ6)");
            if i = 0 then cpu_write(1, x"08"); elsif i = 4 then cpu_write(1, x"02"); else cpu_write(1, x"00"); end if;
            cpu_write(2, x"80"); wait_bus(x"40", x"00", "REQ low"); cpu_write(2, x"00");
        end loop;
        for sec in 0 to 1 loop
            wait_bus(x"F8", x"C8", "data-in phase (sector " & integer'image(sec) & ")");
            for i in 0 to 2047 loop
                wait_bus(x"40", x"40", "REQ in data phase");
                cpu_read(1, r);
                if r /= std_logic_vector(to_unsigned((sec * 7 + i) mod 256, 8)) then
                    fails := fails + 1; if fails < 6 then report "FAIL: sector " & integer'image(sec) & " byte " & integer'image(i) & " = " & integer'image(to_integer(unsigned(r))) severity error; end if;
                end if;
                cpu_write(2, x"80"); wait_bus(x"40", x"00", "REQ low (data)"); cpu_write(2, x"00");
            end loop;
        end loop;
        finish_status(x"00");
        report "READ6 done";
        -- SAPSP (play audio): the MCU sends one audio sector (2352 bytes on channel 3) and status; the sample pairs must come out at CD_SL / CD_SR in order
        send_cmd(x"D8", 10, x"00");
        finish_status(x"00");
        report "SAPSP done";
        wait for 12 ms;                                                                      -- 1176 sample pairs at 44.1 kHz = 26.7 ms: let some of them play
        done_cpu <= true; wait;
    end process;

    -- the MCU: a drive with canned answers, speaking the byte protocol of firmware/pcecd/pcecd_link.cpp
    mcu : process
        procedure byte(b : std_logic_vector(7 downto 0); is_start : std_logic) is
        begin
            wait until rising_edge(clk); in_data <= b; in_start <= is_start; in_strobe <= '1';
            wait until rising_edge(clk); in_strobe <= '0'; in_start <= '0';
            for i in 1 to 6 loop wait until rising_edge(clk); end loop;
        end procedure;
        variable r : std_logic_vector(7 downto 0);
        variable w : std_logic_vector(111 downto 0);
        procedure get_request is
        begin
            byte(x"00", '1'); byte(x"00", '0');                                             -- GET, dummy
            r := out_data; byte(x"00", '0');                                                -- the counter is on MISO now; clocking it in makes the FPGA load byte 0
            for i in 0 to 13 loop w(i * 8 + 7 downto i * 8) := out_data; byte(x"00", '0'); end loop;
        end procedure;
        procedure send_status(st, msg : std_logic_vector(7 downto 0)) is
        begin
            byte(x"01", '1'); byte(st, '0'); byte(msg, '0'); byte(x"00", '0'); byte(x"00", '0');
        end procedure;
        variable seen : natural := 0;
        variable sectors_left, sec_no : natural := 0;
        procedure send_sector(n : natural) is
        begin
            byte(x"02", '1'); byte(x"02", '0'); byte(x"00", '0'); byte(x"88", '0');                 -- DATA, channel 2, header word 0x8800 = data mode, 2048 bytes
            for i in 0 to 2047 loop byte(std_logic_vector(to_unsigned((n * 7 + i) mod 256, 8)), '0'); end loop;
        end procedure;
    begin
        wait until rst_n = '1';
        loop
            wait until cd_int = '1';
            get_request;
            if w(103 downto 96) = x"00" then                                                -- type 0: a command (the opcode is byte 0)
                seen := seen + 1;
                report "MCU: command " & integer'image(to_integer(unsigned(w(7 downto 0)))) & " byte1 " & integer'image(to_integer(unsigned(w(15 downto 8))));
                case w(7 downto 0) is
                    when x"00" => send_status(x"00", x"00");                                  -- TEST UNIT READY: good
                    when x"DE" =>                                                           -- GET DIR INFO: the answer the drive builds for mode 0, then good
                        byte(x"02", '1'); byte(x"02", '0'); byte(x"04", '0'); byte(x"80", '0');
                        byte(x"01", '0'); byte(x"02", '0'); byte(x"00", '0'); byte(x"00", '0');
                        send_status(x"00", x"00");
                    when x"D8" =>                                                           -- SAPSP: one audio sector, sample pair n = (n + 1, 1000 + n) as 16-bit signed, then status good
                        byte(x"02", '1'); byte(x"03", '0'); byte(x"30", '0'); byte(x"09", '0');             -- DATA, channel 3, header word 0x0930 = 2352 bytes, not data mode
                        for n in 0 to 587 loop
                            byte(std_logic_vector(to_unsigned((n + 1) mod 256, 8)), '0'); byte(std_logic_vector(to_unsigned((n + 1) / 256, 8)), '0');
                            byte(std_logic_vector(to_unsigned((1000 + n) mod 256, 8)), '0'); byte(std_logic_vector(to_unsigned((1000 + n) / 256, 8)), '0');
                        end loop;
                        send_status(x"00", x"00");
                    when x"08" =>                                                           -- READ(6): sector 0 now, the next ones when the CD block asks (type 2)
                        sectors_left := to_integer(unsigned(w(39 downto 32))); sec_no := 0;
                        send_sector(sec_no); sec_no := sec_no + 1; sectors_left := sectors_left - 1;
                    when others => report "FAIL: unexpected command" severity error; fails := fails + 1;
                end case;
            elsif w(103 downto 96) = x"02" then                                              -- type 2: the data phase is over, the block wants the next sector
                if sectors_left > 0 then
                    send_sector(sec_no); sec_no := sec_no + 1; sectors_left := sectors_left - 1;
                else
                    send_status(x"00", x"00");
                end if;
            end if;
            wait for 100 ns;
        end loop;
    end process;

    finish : process
    begin
        wait until done_cpu;
        wait for 20 us;
        report "audio sample pairs seen: " & integer'image(audio_pairs);
        if audio_pairs < 100 then fails := fails + 1; report "FAIL: too few audio samples" severity error; end if;
        if fails /= 0 then report "CD SCSI PATH: FAIL"; else report "CD SCSI PATH: PASS"; end if;
        std.env.stop; wait;
    end process;
    watchdog : process begin wait for 400 ms; report "CD SCSI PATH: FAIL (timeout)" severity error; std.env.stop; wait; end process;
end architecture;
