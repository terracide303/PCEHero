-- tb_cd_core.vhd: the whole phase 6 core part (pcehero_p6_core: HuC6280, VDC, CD block with MiSTer's SCSI, cd_spi, scaler) with the CD unit on, a ROM model, a CD RAM model, a model of the MCU
-- on the CD link (byte level, like firmware/pcecd/pcecd_link.cpp) and the UART decoded. The ROM is sim/testrom/make_cd_rom.py's program, which does a SCSI TEST UNIT READY like the BIOS and a CD RAM test
-- and reports through VRAM writes, which the core's UART logger sends out. PASS only if the 32 lines are what the program must produce.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use std.textio.all;
entity tb_cd_core is
    generic (ROM_FILE : string := "rom.hex"; SIM_CYCLES : natural := 600000; MODE : natural := 0);   -- MODE 1: the ROM does READ(6) of one sector (make_cd_rom.py --read6); MODE 2: the ROM sends the play command (--play), the MCU model gives one audio sector, the CD-DA samples at the core's output are checked
end entity;
architecture sim of tb_cd_core is
    signal clk, clk_pix : std_logic := '0';
    signal led : std_logic_vector(4 downto 0); signal uart_tx : std_logic;
    signal px_rgb : std_logic_vector(23 downto 0); signal px_de, px_hs, px_vs, px_row, px_last : std_logic;
    signal joy_out : std_logic_vector(1 downto 0); signal joy_in : std_logic_vector(3 downto 0) := "1111";
    signal rom_rd, rom_rdy : std_logic; signal rom_a : std_logic_vector(21 downto 0); signal rom_do : std_logic_vector(7 downto 0);
    signal xr_ce, xr_rd, xr_wr, xr_cpu_ce : std_logic; signal xr_a : std_logic_vector(17 downto 0); signal xr_do, xr_di : std_logic_vector(7 downto 0);
    signal cd_strobe, cd_start, cd_int, cd_en_mcu : std_logic := '0'; signal cd_to, cd_from : std_logic_vector(7 downto 0) := (others => '0');
    signal cdda_l, cdda_r, adpcm_o, psg_l, psg_r : signed(15 downto 0);
    type rom_t is array (0 to 8191) of std_logic_vector(7 downto 0);
    impure function load_rom return rom_t is
        file f : text open read_mode is ROM_FILE; variable l : line; variable r : rom_t := (others => x"FF"); variable v : std_logic_vector(7 downto 0); variable i : natural := 0;
    begin
        while not endfile(f) loop readline(f, l); hread(l, v); r(i) := v; i := i + 1; end loop;
        return r;
    end function;
    constant rom : rom_t := load_rom;
    type ram_t is array (0 to 262143) of std_logic_vector(7 downto 0);
    signal cdram : ram_t := (others => x"00");
    shared variable fails : natural := 0;
    function hexd(n : natural) return character is begin if n < 10 then return character'val(48 + n); else return character'val(55 + n); end if; end function;
    signal done, rx_done : boolean := false;
    signal cmds_seen : natural := 0; signal audio_pairs : natural := 0;
    signal psg_lmin, psg_lmax, psg_rmin, psg_rmax : integer := 0;      -- MODE 4 (make_cd_rom.py --psg): range of the PSG output after 2 ms
begin
    clk <= not clk after 11667 ps when not done;
    clk_pix <= not clk_pix after 17500 ps when not done;
    dut : entity work.pcehero_p6_core
        generic map (UART_DIV => 8, RST_BITS => 4)
        port map (clk => clk, clk_pix => clk_pix, locked => '1', hold => '0', led => led, uart_tx => uart_tx, px_rgb => px_rgb, px_de => px_de, px_hs => px_hs, px_vs => px_vs,
                  px_row => px_row, px_last => px_last, joy_out => joy_out, joy_in => joy_in, rom_rd => rom_rd, rom_a => rom_a, rom_do => rom_do, rom_rdy => rom_rdy, rom_sz => x"04",
                  cd_en => cd_en_mcu, xr_ce => xr_ce, xr_rd => xr_rd, xr_wr => xr_wr, xr_a => xr_a, xr_do => xr_do, xr_di => xr_di, xr_cpu_ce => xr_cpu_ce, xr_rdy => '1',
                  cd_strobe => cd_strobe, cd_start => cd_start, cd_to => cd_to, cd_from => cd_from, cd_int => cd_int, cd_en_mcu => cd_en_mcu,
                  cdda_l => cdda_l, cdda_r => cdda_r, adpcm_o => adpcm_o, psg_l => psg_l, psg_r => psg_r);
    rom_rdy <= '1';
    rom_do <= rom(to_integer(unsigned(rom_a(12 downto 0))));
    -- CD RAM: written while the write strobe is high, read asynchronously
    process (clk) begin
        if rising_edge(clk) then
            if xr_ce = '1' and xr_wr = '1' then cdram(to_integer(unsigned(xr_a))) <= xr_do; end if;
        end if;
    end process;
    xr_di <= cdram(to_integer(unsigned(xr_a)));

    -- the MCU: ENABLE, then answer every CD block request like the drive code does (TEST UNIT READY: status good, message good)
    mcu : process
        procedure byte(b : std_logic_vector(7 downto 0); st : std_logic) is
        begin
            wait until rising_edge(clk); cd_to <= b; cd_start <= st; cd_strobe <= '1';
            wait until rising_edge(clk); cd_strobe <= '0'; cd_start <= '0';
            for i in 1 to 6 loop wait until rising_edge(clk); end loop;
        end procedure;
        variable w : std_logic_vector(111 downto 0);
    begin
        wait for 2 us;
        byte(x"04", '1'); byte(x"01", '0');                                      -- ENABLE: the CD unit on
        loop
            wait until cd_int = '1';
            byte(x"00", '1'); byte(x"00", '0');                                  -- GET, dummy
            byte(x"00", '0');                                                    -- the counter is on MISO now; clocking it in loads byte 0
            for i in 0 to 13 loop w(i * 8 + 7 downto i * 8) := cd_from; byte(x"00", '0'); end loop;
            if w(103 downto 96) = x"00" then
                cmds_seen <= cmds_seen + 1;
                report "MCU: command " & integer'image(to_integer(unsigned(w(7 downto 0))));
                if w(7 downto 0) = x"00" then
                    byte(x"01", '1'); byte(x"00", '0'); byte(x"00", '0'); byte(x"00", '0'); byte(x"00", '0');        -- SET: status good, message good
                elsif w(7 downto 0) = x"D8" and MODE = 2 then                                                       -- SAPSP: one audio sector, pair n = (n + 1, 1000 + n) 16-bit signed, then status good
                    byte(x"02", '1'); byte(x"03", '0'); byte(x"30", '0'); byte(x"09", '0');                         -- DATA, channel 3, 2352 bytes
                    for n in 0 to 587 loop
                        byte(std_logic_vector(to_unsigned((n + 1) mod 256, 8)), '0'); byte(std_logic_vector(to_unsigned((n + 1) / 256, 8)), '0');
                        byte(std_logic_vector(to_unsigned((1000 + n) mod 256, 8)), '0'); byte(std_logic_vector(to_unsigned((1000 + n) / 256, 8)), '0');
                    end loop;
                    byte(x"01", '1'); byte(x"00", '0'); byte(x"00", '0'); byte(x"00", '0'); byte(x"00", '0');
                elsif w(7 downto 0) = x"08" and MODE = 1 then
                    byte(x"02", '1'); byte(x"02", '0'); byte(x"00", '0'); byte(x"88", '0');                         -- DATA, channel 2, header 0x8800 = data mode, 2048 bytes
                    for i in 0 to 2047 loop byte(std_logic_vector(to_unsigned(i mod 256, 8)), '0'); end loop;       -- sector 0: byte i = i mod 256
                else
                    report "FAIL: unexpected command" severity error; fails := fails + 1;
                end if;
            elsif w(103 downto 96) = x"02" then                                                                     -- the data phase is over: the block wants the next sector, there is none: status good
                byte(x"01", '1'); byte(x"00", '0'); byte(x"00", '0'); byte(x"00", '0'); byte(x"00", '0');
            end if;
            wait for 100 ns;
        end loop;
    end process;

    -- CD-DA observer: every new non-silent (cdda_l, cdda_r) pair is recorded; the first pairs must be (1, 1000), (2, 1001), ... in order, each times 1023/1024 rounded down
    -- (cd.vhd's full-volume fade value is 1023 of 1024, as in MiSTer: that makes every small positive sample one lower)
    audio : process (clk)
        variable last_l, last_r : signed(15 downto 0) := (others => '0'); variable n : natural := 0; variable t1, spacing : time := 0 ns;
    begin
        if rising_edge(clk) then
            if (cdda_l /= last_l or cdda_r /= last_r) and (cdda_l /= 0 or cdda_r /= 0) then
                n := n + 1; audio_pairs <= n;
                if n = 1 then t1 := now; end if;
                if n = 200 then      -- average spacing of the pairs = the CD-DA sample period: 22.676 us at 44.1 kHz (patches/0011), 22.727 us at 44.0 kHz (MiSTer's constants at our clock)
                    spacing := (now - t1) / 199;
                    report "CD-DA sample period " & time'image(spacing);
                    if spacing < 22600 ns or spacing > 22700 ns then fails := fails + 1; report "FAIL: CD-DA sample period is not 44.1 kHz" severity error; end if;
                end if;
                if n <= 200 and (to_integer(cdda_l) /= (n * 1023) / 1024 or to_integer(cdda_r) /= ((999 + n) * 1023) / 1024) then
                    fails := fails + 1; if fails < 8 then report "FAIL: audio pair " & integer'image(n) & " = " & integer'image(to_integer(cdda_l)) & " / " & integer'image(to_integer(cdda_r)) severity error; end if;
                end if;
            end if;
            last_l := cdda_l; last_r := cdda_r;
        end if;
    end process;

    -- UART receiver (8N1, bit time = UART_DIV clocks) and the check
    rx : process
        type lines_t is array (0 to 40) of string(1 to 9);
        variable ls : lines_t; variable nl : natural := 0; variable cur : string(1 to 9) := (others => ' '); variable pos : natural := 0;
        variable b : std_logic_vector(7 downto 0);
        constant T : time := 8 * 23334 ps;
        type exp_t is array (0 to 31) of string(1 to 9);
        variable exp : exp_t := ("0000:00D0", "0001:00D8", "0002:0000", "0003:00F8", "0004:0000", "0005:00FF", others => "0000:BEEF");
    begin
        if MODE = 2 then exp(5) := "0005:0000"; end if;
        if MODE = 1 then exp(0) := "0000:00C8"; exp(1) := "0001:FC00"; exp(2) := "0002:00FF"; exp(3) := "0003:0000"; exp(4) := "0004:0000"; exp(5) := "0005:0800"; end if;
        for i in 6 to 31 loop
            exp(i) := "0000:BEEF";
            exp(i)(3) := hexd(i / 16); exp(i)(4) := hexd(i mod 16);
        end loop;
        wait for 50 us;
        while not done loop
            wait until falling_edge(uart_tx) or done;
            exit when done;
            wait for T / 2;
            for i in 0 to 7 loop wait for T; b(i) := uart_tx; end loop;
            wait for T;
            if b = x"0A" then
                if pos = 9 and nl <= 40 then ls(nl) := cur; nl := nl + 1; end if;
                pos := 0;
            elsif b = x"23" then nl := 0; pos := 0;                              -- '#' = start of a dump
            elsif pos < 9 then pos := pos + 1; cur(pos) := character'val(to_integer(unsigned(b))); end if;
            if nl = 32 then
                for i in 0 to 31 loop
                    if ls(i) /= exp(i) then fails := fails + 1; if fails < 8 then report "FAIL: line " & integer'image(i) & " = " & ls(i) & " want " & exp(i) severity error; end if; end if;
                end loop;
                if cmds_seen < 1 then fails := fails + 1; report "FAIL: the MCU saw no command" severity error; end if;
                report "lines: " & ls(0) & " " & ls(1) & " " & ls(2) & " " & ls(3) & " " & ls(4) & " " & ls(5) & " " & ls(6) & "; commands seen by the MCU: " & integer'image(cmds_seen);
                if fails = 0 then report "CD CORE SIM: PASS"; else report "CD CORE SIM: FAIL"; end if;
                rx_done <= true; exit;
            end if;
        end loop;
        wait;
    end process;
    psg_obs : process (clk)
        variable lmin, lmax, rmin, rmax : integer := 0;
    begin
        if rising_edge(clk) and now > 2 ms then
            if to_integer(psg_l) < lmin then lmin := to_integer(psg_l); end if;
            if to_integer(psg_l) > lmax then lmax := to_integer(psg_l); end if;
            if to_integer(psg_r) < rmin then rmin := to_integer(psg_r); end if;
            if to_integer(psg_r) > rmax then rmax := to_integer(psg_r); end if;
            psg_lmin <= lmin; psg_lmax <= lmax; psg_rmin <= rmin; psg_rmax <= rmax;
        end if;
    end process;
    control : process begin
        if MODE = 4 then
            wait for 10 ms;
            report "PSG output range: left " & integer'image(psg_lmin) & " .. " & integer'image(psg_lmax) & ", right " & integer'image(psg_rmin) & " .. " & integer'image(psg_rmax);
            if psg_lmax - psg_lmin > 1000 and psg_rmax - psg_rmin > 1000 then report "PSG SIM: PASS"; else report "PSG SIM: FAIL (the PSG output does not move)" severity error; end if;
            done <= true; wait;
        end if;
        if not rx_done then wait until rx_done for SIM_CYCLES * 23334 ps; end if;
        if not rx_done then report "CD CORE SIM: FAIL (timeout, no complete dump)" severity error; end if;
        if MODE = 2 then
            wait for 6 ms;
            report "CD-DA pairs seen: " & integer'image(audio_pairs);
            if audio_pairs < 200 then fails := fails + 1; report "FAIL: too few CD-DA samples" severity error; end if;
            if fails = 0 then report "CD DA SIM: PASS"; else report "CD DA SIM: FAIL"; end if;
        end if;
        wait for 1 us; done <= true; wait;
    end process;
end architecture;
