-- Equivalence test: old dpram wiring vs new sdpram wiring, for the three
-- memories changed in patches 0003 and 0005. The "new" blocks repeat the
-- patched statements from huc6270.vhd / pce_top_extram.vhd line for line.
-- MODE generic: 0 = unconstrained random traffic, 1 = only traffic the real
-- core can produce (see the notes printed at the end).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_mem is
    generic (MODE : integer := 1; CYCLES : integer := 400000);
end entity;

architecture sim of tb_mem is
    signal clk : std_logic := '0';
    signal done : boolean := false;

    -- shared random stimulus
    signal dma_we, clr_we : std_logic := '0';
    signal dma_a, clr_a, eval_a : std_logic_vector(7 downto 0) := (others => '0');
    signal dma_d : std_logic_vector(15 downto 0) := (others => '0');

    -- SAT, old
    signal sat_addr : std_logic_vector(7 downto 0);
    signal sat_q_old, sat_q_new : std_logic_vector(15 downto 0);
    -- SAT, new
    signal s_wa : std_logic_vector(7 downto 0);
    signal s_wd, s_raw : std_logic_vector(15 downto 0);
    signal s_we, s_clrd : std_logic := '0';

    -- line buffer, old/new (one half)
    signal l_wr_we, l_clr_en : std_logic := '0';
    signal l_wr_a, l_rd_a : std_logic_vector(8 downto 0) := (others => '0');
    signal l_wr_d : std_logic_vector(9 downto 0) := (others => '0');
    signal l_q_old, l_q_new, l_raw : std_logic_vector(9 downto 0);
    signal l_wa : std_logic_vector(8 downto 0);
    signal l_wd : std_logic_vector(9 downto 0);
    signal l_we, l_clrd : std_logic := '0';

    -- work RAM, old/new
    signal w_cpu_we : std_logic := '0';
    signal w_a, w_clra : std_logic_vector(12 downto 0) := (others => '0');
    signal w_d : std_logic_vector(7 downto 0) := (others => '0');
    signal w_q_old, w_q_new, w_raw, w_held : std_logic_vector(7 downto 0);
    signal w_wa : std_logic_vector(12 downto 0);
    signal w_wd : std_logic_vector(7 downto 0);
    signal w_we, w_byp : std_logic := '0';
    signal w_clr_we : std_logic := '0';

    signal bad_sat, bad_lb, bad_w : integer := 0;
    signal skip_sat, skip_lb, skip_w : integer := 0;
begin
    clk <= not clk after 5 ns when not done;

    ---------------------------------------------------------------- SAT old
    sat_addr <= eval_a when clr_we = '0' else clr_a;
    SAT_OLD : entity work.dpram generic map (8,16)
    port map (clock => clk, data_a => dma_d, address_a => dma_a, wren_a => dma_we,
              address_b => sat_addr, data_b => (others => '0'), wren_b => clr_we,
              q_b => sat_q_old);
    ---------------------------------------------------------------- SAT new
    s_wa  <= dma_a when dma_we = '1' else sat_addr;
    s_wd  <= dma_d when dma_we = '1' else (others => '0');
    s_we  <= dma_we or clr_we;
    SAT_NEW : entity work.sdpram generic map (8,16)
    port map (clock => clk, wr_addr => s_wa, wr_data => s_wd, wr_en => s_we,
              rd_addr => sat_addr, rd_data => s_raw);
    s_clrd <= (clr_we and not dma_we) when rising_edge(clk);
    sat_q_new <= (others => '0') when s_clrd = '1' else s_raw;

    ---------------------------------------------------- line buffer old/new
    LB_OLD : entity work.dpram generic map (9,10)
    port map (clock => clk, address_a => l_wr_a, data_a => l_wr_d, wren_a => l_wr_we,
              address_b => l_rd_a, wren_b => l_clr_en, q_b => l_q_old);
    l_wa <= l_wr_a when l_wr_we = '1' else l_rd_a;
    l_wd <= l_wr_d when l_wr_we = '1' else (others => '0');
    l_we <= l_wr_we or l_clr_en;
    LB_NEW : entity work.sdpram generic map (9,10)
    port map (clock => clk, wr_addr => l_wa, wr_data => l_wd, wr_en => l_we,
              rd_addr => l_rd_a, rd_data => l_raw);
    l_clrd <= (l_clr_en and not l_wr_we) when rising_edge(clk);
    l_q_new <= (others => '0') when l_clrd = '1' else l_raw;

    ------------------------------------------------------- work RAM old/new
    WR_OLD : entity work.dpram generic map (13,8)
    port map (clock => clk, address_a => w_a, data_a => w_d, wren_a => w_cpu_we, q_a => w_q_old,
              address_b => w_clra, data_b => (others => '0'), wren_b => w_clr_we);
    w_wa <= w_a when w_cpu_we = '1' else w_clra;
    w_wd <= w_d when w_cpu_we = '1' else (others => '0');
    WR_NEW : entity work.sdpram generic map (13,8)
    port map (clock => clk, wr_addr => w_wa, wr_data => w_wd, wr_en => w_cpu_we or w_clr_we,
              rd_addr => w_a, rd_data => w_raw);
    process (clk) begin
        if rising_edge(clk) then w_byp <= w_cpu_we; w_held <= w_d; end if;
    end process;
    w_q_new <= w_held when w_byp = '1' else w_raw;

    ------------------------------------------------------------- stimulus
    -- Small address spaces so that collisions are frequent.
    stim : process
        variable seed1, seed2 : positive := 7;
        impure function rnd(n : integer; dummy1, dummy2 : positive) return integer is
            variable x : real;
        begin
            uniform(seed1, seed2, x);
            return integer(floor(x * real(n)));
        end function;
        variable v_dma, v_clr, v_lwe, v_lclr, v_wwe, v_wclr : boolean;
    begin
        for i in 1 to CYCLES loop
            wait until falling_edge(clk);
            dma_we <= '0'; clr_we <= '0'; l_wr_we <= '0'; l_clr_en <= '0'; w_cpu_we <= '0';
            dma_a  <= std_logic_vector(to_unsigned(rnd(6, seed1, seed2), 8));
            clr_a  <= std_logic_vector(to_unsigned(rnd(6, seed1, seed2), 8));
            eval_a <= std_logic_vector(to_unsigned(rnd(6, seed1, seed2), 8));
            dma_d  <= std_logic_vector(to_unsigned(1 + rnd(65535, seed1, seed2), 16));
            l_wr_a <= std_logic_vector(to_unsigned(rnd(6, seed1, seed2), 9));
            l_rd_a <= std_logic_vector(to_unsigned(rnd(6, seed1, seed2), 9));
            l_wr_d <= std_logic_vector(to_unsigned(1 + rnd(1022, seed1, seed2), 10));
            w_a    <= std_logic_vector(to_unsigned(rnd(6, seed1, seed2), 13));
            w_clra <= std_logic_vector(to_unsigned(rnd(6, seed1, seed2), 13));
            w_d    <= std_logic_vector(to_unsigned(1 + rnd(255, seed1, seed2), 8));
            v_dma := rnd(2, seed1, seed2) = 0;
            v_clr := rnd(4, seed1, seed2) = 0;
            v_lwe := rnd(2, seed1, seed2) = 0;
            v_lclr := rnd(3, seed1, seed2) = 0;
            v_wwe := rnd(2, seed1, seed2) = 0;
            v_wclr := rnd(4, seed1, seed2) = 0;
            if MODE = 1 then
                -- Real core: the clear (CLR_MEM / SPR_LINE_CLR / COLD_RESET) and the other
                -- writer never fire in the same cycle, so the merged write port loses nothing.
                if v_clr then v_dma := false; end if;
                if v_lclr then v_lwe := false; end if;
                if v_wclr then v_wwe := false; end if;
            end if;
            if v_dma then dma_we <= '1'; end if;
            if v_clr then clr_we <= '1'; end if;
            if v_lwe then l_wr_we <= '1'; end if;
            if v_lclr then l_clr_en <= '1'; end if;
            if v_wwe then w_cpu_we <= '1'; end if;
            if v_wclr then w_clr_we <= '1'; else w_clr_we <= '0'; end if;
        end loop;
        done <= true;
        wait;
    end process;

    -- MODE 1 filters are applied in the checker (which cycles count), so the same
    -- random stream is used in both modes and the counts are comparable.
    check : process (clk)
        variable p_dma_we, p_clr_we, p_l_we, p_l_clr, p_w_we, p_w_clr : std_logic := '0';
        variable p_dma_a, p_sat_addr : std_logic_vector(7 downto 0) := (others => '0');
        variable p_l_wr_a, p_l_rd_a : std_logic_vector(9 downto 1) := (others => '0');
        variable p_w_a, p_w_clra : std_logic_vector(12 downto 0) := (others => '0');
        variable excl : boolean;
    begin
        if rising_edge(clk) then
            if now > 30 ns then
            -- outputs now reflect the inputs of the PREVIOUS edge (p_*)
            -- SAT
            excl := (p_dma_we = '1' and p_clr_we = '1') or
                    (p_dma_we = '1' and p_dma_a = p_sat_addr);
            if sat_q_old /= sat_q_new then
                if excl and MODE = 1 then skip_sat <= skip_sat + 1; else bad_sat <= bad_sat + 1; end if;
            end if;
            -- line buffer
            excl := (p_l_we = '1' and p_l_clr = '1') or
                    (p_l_we = '1' and p_l_wr_a = p_l_rd_a);
            if l_q_old /= l_q_new then
                if excl and MODE = 1 then skip_lb <= skip_lb + 1; else bad_lb <= bad_lb + 1; end if;
            end if;
            -- work RAM: q_a vs q_a; a clear at the same address as the read is a collision
            excl := (p_w_we = '1' and p_w_clr = '1') or
                    (p_w_clr = '1' and p_w_clra = p_w_a);
            if w_q_old /= w_q_new then
                if excl and MODE = 1 then skip_w <= skip_w + 1; else bad_w <= bad_w + 1; end if;
            end if;
            end if;
            p_dma_we := dma_we; p_clr_we := clr_we; p_dma_a := dma_a; p_sat_addr := sat_addr;
            p_l_we := l_wr_we; p_l_clr := l_clr_en;
            p_l_wr_a := l_wr_a; p_l_rd_a := l_rd_a;
            p_w_we := w_cpu_we; p_w_clr := w_clr_we; p_w_a := w_a; p_w_clra := w_clra;
        end if;
    end process;

    report_p : process
    begin
        wait until done;
        wait for 50 ns;
        report "MODE=" & integer'image(MODE) & " cycles=" & integer'image(CYCLES) &
               "  mismatches: SAT=" & integer'image(bad_sat) & " LB=" & integer'image(bad_lb) &
               " WRAM=" & integer'image(bad_w) &
               "  excluded(collision): SAT=" & integer'image(skip_sat) & " LB=" & integer'image(skip_lb) &
               " WRAM=" & integer'image(skip_w);
        wait;
    end process;
end architecture;
