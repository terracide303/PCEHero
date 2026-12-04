library ieee; use ieee.std_logic_1164.all;
entity tb_cegen is end entity;
architecture sim of tb_cegen is
  signal clk, rst_n, ce1, ce2 : std_logic := '0'; signal n1, n2 : natural := 0; signal done : boolean := false;
begin
  clk <= not clk after 11667 ps when not done;   -- 42.857 MHz
  c1 : entity work.CEGen port map (CLK => clk, RST_N => rst_n, IN_CLK => 429545, OUT_CLK => 441, CE => ce1);
  c2 : entity work.CEGen port map (CLK => clk, RST_N => rst_n, IN_CLK => 428571, OUT_CLK => 441, CE => ce2);
  process (clk) begin if rising_edge(clk) then if ce1 = '1' then n1 <= n1 + 1; end if; if ce2 = '1' then n2 <= n2 + 1; end if; end if; end process;
  process begin wait for 1 us; rst_n <= '1'; wait for 100 ms;
    report "CE count in 100 ms at 42.857143 MHz: MiSTer constants " & integer'image(n1) & " (" & integer'image(n1 * 10) & " Hz), patched constants " & integer'image(n2) & " (" & integer'image(n2 * 10) & " Hz)";
    done <= true; wait; end process;
end architecture;
