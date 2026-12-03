--
-- pcehero_p4_core.vhd - PCEHero phase 4 core part for the Icepi Zero 45F: phase 3 with the ROM taken from the SDRAM (card #13). The clocks, the SDRAM and the
-- inout pins are in the Verilog top pcehero_p4_top.v (yosys cannot map the SDRAM data pins when they pass through a VHDL top).
--
-- The PC Engine core (pce_top) with everything in block RAM: an 8 KB test ROM (the test picture,
-- sim/testrom), 32K x 16 VRAM, work RAM inside the core. No SDRAM, no sound output. New: the console's video goes
-- through pce_scaler (720x480-style raster timed by the console) and dvi_tx to the GPDI pins. The UART of phase 2 is kept:
-- it sends the first 32 VRAM writes as text, over and over:
--
--     #
--     AAAA:DDDD      (address, data in hex; 32 lines)
--
-- Clocks: the 50 MHz board oscillator into one ECP5 PLL (module `pll_video`): 42.857 MHz clk_sys (0.23% below the PC Engine's
-- 2 x 21.477 MHz), 28.571 MHz clk_pixel = clk_sys * 2/3, 142.857 MHz = 5 x clk_pixel for the TMDS serializer.
-- Written new for PCEHero; no upstream code.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.testpic_rom_pkg.all;

entity pcehero_p4_core is
    generic (
        UART_DIV : natural := 372;      -- clk_sys / baud; 42.857 MHz / 115200 = 372
        RST_BITS : natural := 17        -- reset held for 2**RST_BITS clocks
    );
    port (
        clk      : in  std_logic;                       -- 42.857 MHz system clock
        clk_pix  : in  std_logic;                       -- 28.571 MHz
        clk_x5   : in  std_logic;                       -- 142.857 MHz
        clk_sd   : in  std_logic;                       -- 85.714 MHz, SDRAM and loader image read
        locked   : in  std_logic;
        s2       : in  std_logic;                       -- reset button, low = pressed
        led      : out std_logic_vector(4 downto 0);    -- active high (as MiniMig and snescore on the Icepi Zero XL)
        uart_tx  : out std_logic;
        gpdi_dp  : out std_logic_vector(2 downto 0);    -- HDMI: data B, G, R (pads LVCMOS33D: the N pin of each pair follows)
        gpdi_clkp : out std_logic;
        rom_rd   : out std_logic;                       -- ROM interface to the SDRAM adapter
        rom_a    : out std_logic_vector(21 downto 0);
        rom_do   : in  std_logic_vector(7 downto 0);
        rom_rdy  : in  std_logic;
        ld_addr  : in  std_logic_vector(21 downto 0);   -- loader: image word address (clk_sd domain)
        ld_data  : out std_logic_vector(15 downto 0);
        ld_done  : in  std_logic
    );
end entity;

architecture rtl of pcehero_p4_core is

    component dvi_tx is
        port (clk_pixel, clk_x5, reset : in std_logic; rgb : in std_logic_vector(23 downto 0); de, hsync, vsync : in std_logic;
              data_p : out std_logic_vector(2 downto 0); clk_p : out std_logic);
    end component;

    signal ld_done_m, ld_done_s : std_logic := '0';
    signal px_rgb    : std_logic_vector(23 downto 0);
    signal px_de, px_hs, px_vs : std_logic;
    signal led_n     : std_logic_vector(4 downto 0);

    signal rst_cnt   : unsigned(RST_BITS downto 0) := (others => '0');
    signal reset_s   : std_logic := '1';

    -- ROM

    -- VRAM
    signal vram0_a   : std_logic_vector(15 downto 0);
    signal vram0_do  : std_logic_vector(15 downto 0);
    signal vram0_di  : std_logic_vector(15 downto 0) := (others => '0');
    signal vram0_rd, vram0_we : std_logic;
    signal vram1_a   : std_logic_vector(15 downto 0);
    signal vram1_rd, vram1_we : std_logic;

    type vram_t is array (0 to 32767) of std_logic_vector(15 downto 0);
    signal vram      : vram_t := (others => (others => '0'));

    -- unused core outputs
    signal brm_a     : std_logic_vector(10 downto 0);
    signal brm_di    : std_logic_vector(7 downto 0);
    signal brm_we    : std_logic;
    signal rom_clken : std_logic;
    signal gg_avail  : std_logic;
    signal joy_out   : std_logic_vector(1 downto 0);
    signal ext_ram_a : std_logic_vector(21 downto 0);
    signal ext_ram_do: std_logic_vector(7 downto 0);
    signal ext_ram_ce, ext_ram_rd, ext_ram_wr : std_logic;
    signal adram_a   : std_logic_vector(16 downto 0);
    signal adram_di  : std_logic_vector(3 downto 0);
    signal adram_we, adram_rd : std_logic;
    signal cd_comm   : std_logic_vector(95 downto 0);
    signal cd_comm_send : std_logic;
    signal cd_dout   : std_logic_vector(79 downto 0);
    signal cd_dout_send, cd_reset, cd_data_end, cd_stat_get, cd_fifo_halffull : std_logic;
    signal cdda_sl, cdda_sr, adpcm_s, psg_sl, psg_sr : signed(15 downto 0);
    signal v_dcc     : std_logic_vector(1 downto 0);
    signal v_r, v_g, v_b : std_logic_vector(2 downto 0);
    signal v_bw, v_ce, v_ce_fs, v_vs, v_hs, v_hbl, v_vbl : std_logic;

    -- logger
    type log_t is array (0 to 31) of std_logic_vector(31 downto 0);
    signal logmem    : log_t := (others => (others => '0'));
    signal logcnt    : unsigned(5 downto 0) := (others => '0');
    signal seen_wr   : std_logic := '0';
    signal prev_we   : std_logic := '0';
    signal prev_a    : std_logic_vector(15 downto 0) := (others => '0');
    signal full      : std_logic := '0';

    -- uart
    signal baud_cnt  : unsigned(15 downto 0) := (others => '0');
    signal tx_sh     : std_logic_vector(9 downto 0) := (others => '1');
    signal tx_bits   : unsigned(3 downto 0) := (others => '0');
    signal tx_busy   : std_logic := '0';
    signal ch_idx    : unsigned(3 downto 0) := (others => '0');   -- 0..10 within a line
    signal line_idx  : unsigned(5 downto 0) := (others => '0');   -- 0 = header, 1..32 = entries
    signal hb        : unsigned(25 downto 0) := (others => '0');
    signal anchor    : std_logic := '0';

    function hexc(n : std_logic_vector(3 downto 0)) return std_logic_vector is
        variable u : unsigned(3 downto 0) := unsigned(n);
    begin
        if u < 10 then return std_logic_vector(to_unsigned(48 + to_integer(u), 8));
        else return std_logic_vector(to_unsigned(55 + to_integer(u), 8)); end if;
    end function;

begin

    -- the ROM image the loader copies into the SDRAM at start-up (8 KB, in a block RAM; read one clock after the address)
    process (clk_sd)
        variable a : integer range 0 to 4095;
    begin
        if rising_edge(clk_sd) then
            a := to_integer(unsigned(ld_addr(11 downto 0)));
            ld_data <= TEST_ROM(2 * a + 1) & TEST_ROM(2 * a);
        end if;
    end process;
    process (clk)                                   -- loader done, into the system clock domain
    begin
        if rising_edge(clk) then ld_done_m <= ld_done; ld_done_s <= ld_done_m; end if;
    end process;

    u_scaler : entity work.pce_scaler
        port map (clk_sys => clk, ce => v_ce, r => v_r, g => v_g, b => v_b, vs => v_vs, hbl => v_hbl, vbl => v_vbl, dcc => v_dcc,
                  clk_pixel => clk_pix, rgb => px_rgb, de => px_de, hsync => px_hs, vsync => px_vs);

    u_tx : dvi_tx
        port map (clk_pixel => clk_pix, clk_x5 => clk_x5, reset => reset_s, rgb => px_rgb, de => px_de, hsync => px_hs, vsync => px_vs,
                  data_p => gpdi_dp, clk_p => gpdi_clkp);

    -- Reset: held until the PLL is locked and the counter has run out; the button restarts it.
    process (clk, locked, s2)
    begin
        if locked = '0' or s2 = '0' then
            rst_cnt <= (others => '0');
            reset_s <= '1';
        elsif rising_edge(clk) then
            if rst_cnt(RST_BITS) = '0' then
                rst_cnt <= rst_cnt + 1;
            end if;
            reset_s <= (not rst_cnt(RST_BITS)) or (not ld_done_s);
        end if;
    end process;

    core : entity work.pce_top
        generic map (LITE => 1, WITH_CD => 0, PSG_O_WIDTH => 16, MAX_SPRITES => 64, USE_INTERNAL_RAM => 1)
        port map (
            RESET => reset_s, COLD_RESET => reset_s, CLK => clk,
            ROM_RD => rom_rd, ROM_RDY => rom_rdy, ROM_A => rom_a, ROM_DO => rom_do,
            ROM_SZ => x"04", ROM_POP => '1', ROM_CLKEN => rom_clken,
            BRM_A => brm_a, BRM_DI => brm_di, BRM_DO => x"00", BRM_WE => brm_we,
            VRAM0_A => vram0_a, VRAM0_DO => vram0_do, VRAM0_RD => vram0_rd,
            VRAM0_WE => vram0_we, VRAM0_DI => vram0_di,
            VRAM1_A => vram1_a, VRAM1_DO => open, VRAM1_RD => vram1_rd,
            VRAM1_WE => vram1_we, VRAM1_DI => x"0000",
            GG_EN => '0', GG_CODE => (others => '0'), GG_RESET => '0', GG_AVAIL => gg_avail,
            SP64 => '0', SGX => '0',
            JOY_OUT => joy_out, JOY_IN => "1111",
            CD_EN => '0', EXT_RAM_A => ext_ram_a, EXT_RAM_DO => ext_ram_do,
            EXT_RAM_DI => x"00", EXT_RAM_CE => ext_ram_ce, EXT_RAM_RD => ext_ram_rd,
            EXT_RAM_WR => ext_ram_wr, AC_EN => '0',
            ADRAM_A => adram_a, ADRAM_DI => adram_di, ADRAM_DO => x"0",
            ADRAM_WE => adram_we, ADRAM_RD => adram_rd,
            CD_STAT => x"00", CD_MSG => x"00", CD_STAT_GET => cd_stat_get,
            CD_COMM => cd_comm, CD_COMM_SEND => cd_comm_send,
            CD_DOUT_REQ => '0', CD_DOUT => cd_dout, CD_DOUT_SEND => cd_dout_send,
            CD_REGION => '0', CD_RESET => cd_reset, CD_DATA => x"00", CD_WR => '0',
            CD_DATA_END => cd_data_end, CD_DM => '0', CD_FIFO_HALFFULL => cd_fifo_halffull,
            CDDA_SL => cdda_sl, CDDA_SR => cdda_sr, ADPCM_S => adpcm_s,
            PSG_SL => psg_sl, PSG_SR => psg_sr,
            BG_EN => '1', SPR_EN => '1', GRID_EN => "00", CPU_PAUSE_EN => '0',
            BORDER_EN => '1', ReducedVBL => '0',
            VIDEO_DCC => v_dcc, VIDEO_R => v_r, VIDEO_G => v_g, VIDEO_B => v_b,
            VIDEO_BW => v_bw, VIDEO_CE => v_ce, VIDEO_CE_FS => v_ce_fs,
            VIDEO_VS => v_vs, VIDEO_HS => v_hs, VIDEO_HBL => v_hbl, VIDEO_VBL => v_vbl
        );

    -- VRAM: one address, read-first.
    process (clk)
    begin
        if rising_edge(clk) then
            if vram0_we = '1' then
                vram(to_integer(unsigned(vram0_a(14 downto 0)))) <= vram0_do;
            end if;
            vram0_di <= vram(to_integer(unsigned(vram0_a(14 downto 0))));
        end if;
    end process;

    -- Logger: remember the first 32 VRAM writes. The VDC holds VRAM0_WE for several clocks per
    -- word, so a write counts once: on the rising edge of WE or when the address changes.
    process (clk)
    begin
        if rising_edge(clk) then
            prev_we <= vram0_we;
            prev_a  <= vram0_a;
            if reset_s = '1' then
                logcnt <= (others => '0'); seen_wr <= '0'; full <= '0';
            elsif vram0_we = '1' and (prev_we = '0' or prev_a /= vram0_a) then
                seen_wr <= '1';
                if logcnt < 32 then
                    logmem(to_integer(logcnt(4 downto 0))) <= vram0_a & vram0_do;
                    logcnt <= logcnt + 1;
                    if logcnt = 31 then full <= '1'; end if;
                end if;
            end if;
        end if;
    end process;

    -- UART 8N1: header "#\n", then 32 lines "AAAA:DDDD\n", forever, once the log is full.
    process (clk)
        variable ent  : std_logic_vector(31 downto 0);
        variable c    : std_logic_vector(7 downto 0);
        variable last : boolean;
    begin
        if rising_edge(clk) then
            hb <= hb + 1;
            if reset_s = '1' or full = '0' then
                tx_busy <= '0'; tx_sh <= (others => '1'); ch_idx <= (others => '0');
                line_idx <= (others => '0'); baud_cnt <= (others => '0');
            else
                if baud_cnt = UART_DIV - 1 then
                    baud_cnt <= (others => '0');
                    if tx_busy = '1' then
                        tx_sh <= '1' & tx_sh(9 downto 1);
                        if tx_bits = 9 then tx_busy <= '0'; else tx_bits <= tx_bits + 1; end if;
                    else
                        -- pick the next character
                        ent := logmem(to_integer(line_idx(4 downto 0) - 1));
                        if line_idx = 0 then
                            if ch_idx = 0 then c := x"23"; else c := x"0A"; end if;
                            last := (ch_idx = 1);
                        else
                            case to_integer(ch_idx) is
                                when 0 => c := hexc(ent(31 downto 28));
                                when 1 => c := hexc(ent(27 downto 24));
                                when 2 => c := hexc(ent(23 downto 20));
                                when 3 => c := hexc(ent(19 downto 16));
                                when 4 => c := x"3A";
                                when 5 => c := hexc(ent(15 downto 12));
                                when 6 => c := hexc(ent(11 downto 8));
                                when 7 => c := hexc(ent(7 downto 4));
                                when 8 => c := hexc(ent(3 downto 0));
                                when others => c := x"0A";
                            end case;
                            last := (ch_idx = 9);
                        end if;
                        tx_sh <= '1' & c & '0';
                        tx_busy <= '1'; tx_bits <= (others => '0');
                        if last then
                            ch_idx <= (others => '0');
                            if line_idx = 32 then line_idx <= (others => '0'); else line_idx <= line_idx + 1; end if;
                        else
                            ch_idx <= ch_idx + 1;
                        end if;
                    end if;
                else
                    baud_cnt <= baud_cnt + 1;
                end if;
            end if;
        end if;
    end process;

    uart_tx <= tx_sh(0) when tx_busy = '1' else '1';

    led_n(0) <= locked;
    led_n(1) <= not reset_s;
    led_n(2) <= seen_wr;
    led_n(3) <= full;
    -- Anchor: the sound outputs have no pins yet; fold them into one flip-flop that is xored into led 4 so synthesis
    -- keeps the PSG (video is kept by the HDMI path). led 4 is a heartbeat plus sound activity.
    process (clk)
        variable x : std_logic;
    begin
        if rising_edge(clk) then
            x := '0';
            for i in 0 to 15 loop x := x xor psg_sl(i) xor psg_sr(i); end loop;
            anchor <= x;
        end if;
    end process;
    led_n(4) <= hb(25) xor anchor;
    led <= led_n;                                     -- active high on the Icepi Zero XL (snescore XL leaves LED_N undefined)

end architecture;
