-- tb_fifos.vhd: random tests against queue models.
--   sc_fifo_fwft (WIDTH 8, DEPTH 7, not a power of two): every clock the flags and q are compared with the model; random sclr.
--   dc_fifo_fwft (ABITS 3, write clock 7 ns, read clock 11 ns): a queue shared between the two clock processes; every accepted write is pushed, every accepted read
--   is compared with the head and popped; the empty flag must never be low while the queue is empty; at the end the writer stops and the reader must drain everything.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use ieee.math_real.all;
entity tb_fifos is end entity;
architecture sim of tb_fifos is
    signal clk : std_logic := '0';
    signal s_sclr, s_wr, s_rd, s_empty, s_full : std_logic := '0';
    signal s_data, s_q : std_logic_vector(7 downto 0) := (others => '0');
    signal wclk, rclk : std_logic := '0';
    signal d_aclr, d_wr, d_rd, d_empty, d_full : std_logic := '0';
    signal d_data, d_q : std_logic_vector(7 downto 0) := (others => '0');
    signal done_s, done_d, reader_done : boolean := false;
    shared variable seed1 : positive := 11; shared variable seed2 : positive := 29;
    impure function rnd(n : natural) return natural is
        variable r : real;
    begin
        uniform(seed1, seed2, r); return natural(r * real(n)) mod n;
    end function;
    type q_t is array (0 to 65535) of natural;
    shared variable dref : q_t;
    shared variable dhead, dtail : natural := 0;
    shared variable stop_writes : boolean := false;
begin
    clk <= not clk after 5 ns when not done_s; wclk <= not wclk after 3500 ps when not done_d; rclk <= not rclk after 5500 ps when not done_d;
    s_fifo : entity work.sc_fifo_fwft generic map (WIDTH => 8, DEPTH => 7) port map (clk, s_sclr, s_data, s_wr, s_rd, s_q, s_empty, s_full);
    d_fifo : entity work.dc_fifo_fwft generic map (WIDTH => 8, ABITS => 3) port map (d_aclr, d_data, wclk, d_wr, rclk, d_rd, d_q, d_empty, d_full);

    p_s : process
        type r_t is array (0 to 63) of natural;
        variable ref : r_t; variable cnt, head, tail, nxt, bad, pops, pushes, flagbad : natural := 0;
        variable wr_ok, rd_ok, clr : boolean;
    begin
        for it in 0 to 30000 loop
            -- check the state of this cycle against the model, then decide the inputs and apply them at the rising edge
            wait until falling_edge(clk);
            if (s_empty = '1') /= (cnt = 0) then flagbad := flagbad + 1; end if;
            if (s_full = '1') /= (cnt = 7) then flagbad := flagbad + 1; end if;
            if cnt > 0 and s_q /= std_logic_vector(to_unsigned(ref(head) mod 256, 8)) then bad := bad + 1; end if;
            s_sclr <= '0'; if rnd(400) = 0 then s_sclr <= '1'; end if;
            s_wr <= '0'; s_rd <= '0';
            if rnd(100) < 55 then s_wr <= '1'; end if;
            if rnd(100) < 45 then s_rd <= '1'; end if;
            s_data <= std_logic_vector(to_unsigned((nxt) mod 256, 8));
            wait for 1 ns;
            clr := (s_sclr = '1'); wr_ok := (s_wr = '1') and cnt < 7; rd_ok := (s_rd = '1') and cnt > 0;
            wait until rising_edge(clk);
            if clr then cnt := 0; head := 0; tail := 0;
            else
                if rd_ok then head := (head + 1) mod 64; pops := pops + 1; end if;
                if wr_ok then ref(tail) := nxt; tail := (tail + 1) mod 64; nxt := nxt + 1; pushes := pushes + 1; end if;
                if wr_ok and not rd_ok then cnt := cnt + 1; elsif rd_ok and not wr_ok then cnt := cnt - 1; end if;
            end if;
        end loop;
        report "sc_fifo_fwft: pushes " & integer'image(pushes) & " pops " & integer'image(pops) & " wrong data " & integer'image(bad) & " wrong flags " & integer'image(flagbad);
        done_s <= true; wait;
    end process;

    p_w : process
        variable nxt, pushes : natural := 0;
    begin
        d_aclr <= '1'; wait for 40 ns; d_aclr <= '0'; wait for 40 ns;
        for it in 0 to 60000 loop
            wait until rising_edge(wclk);
            if d_wr = '1' and d_full = '0' then dref(dtail) := nxt; dtail := (dtail + 1) mod 65536; nxt := nxt + 1; pushes := pushes + 1; end if;
            d_wr <= '0';
            if it < 55000 and rnd(100) < (30 + 60 * ((it / 4000) mod 2)) then d_wr <= '1'; end if; -- alternating phases: reader-limited, then writer-limited
            d_data <= std_logic_vector(to_unsigned(nxt mod 256, 8));
        end loop;
        stop_writes := true;
        report "dc_fifo_fwft writer: pushed " & integer'image(pushes);
        wait until reader_done; done_d <= true; wait;
    end process;

    p_r : process
        variable bad, pops, early, drain : natural := 0;
    begin
        wait for 120 ns;
        loop
            wait until rising_edge(rclk);
            if d_empty = '0' then
                if dhead = dtail then early := early + 1;
                elsif d_rd = '1' then
                    if d_q /= std_logic_vector(to_unsigned(dref(dhead) mod 256, 8)) then bad := bad + 1; end if;
                    dhead := (dhead + 1) mod 65536; pops := pops + 1;
                end if;
            end if;
            d_rd <= '0'; if rnd(100) < (60 - 40 * ((pops / 3000) mod 2)) then d_rd <= '1'; end if;
            if stop_writes then d_rd <= '1'; end if;
            if stop_writes then drain := drain + 1; end if;
            exit when drain = 600;
        end loop;
        report "dc_fifo_fwft reader: popped " & integer'image(pops) & " wrong data " & integer'image(bad) & " empty low with no data " & integer'image(early) & " left in queue " & integer'image((dtail + 65536 - dhead) mod 65536);
        reader_done <= true; wait;
    end process;
end architecture;
