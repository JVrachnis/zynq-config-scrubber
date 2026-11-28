-- gpm_bank_tb.vhd - unit bench for golden_parity_mem bank addressing (BANK.md).
-- (A) pair test of the AREA.md claim: column c (0..15) and c+40, bottom half,
--     every subgroup, DIFFERENT contents, read both back.
-- (B) full sweep: a distinct frame into EVERY (subgroup, half, column 0..55)
--     slot, then every slot read back. Any bank aliasing shows as a mismatch.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.log2_pkg.all;
use work.scrubber_ip_pkg.all;

entity gpm_bank_tb is
  generic (SUBG_G : integer := subgroups_per_group_c);
end entity;

architecture tb of gpm_bank_tb is
  constant WPF  : integer := 101;
  constant COLS : integer := cols_per_row_c;
  signal clk : std_logic := '0';
  signal reset : std_logic := '1';
  signal word_write, new_frame_write, word_read, new_frame_read : std_logic := '0';
  signal group_wr_addr, group_rd_addr : std_logic_vector(25 downto 0) := (others => '0');
  signal sub_wr, sub_rd : std_logic_vector(log2(SUBG_G)-1 downto 0) := (others => '0');
  signal wr_data, rd_data : std_logic_vector(31 downto 0) := (others => '0');
  signal rd_valid, rd_perr : std_logic;
  signal done : boolean := false;

  function far(bot, col : integer) return std_logic_vector is
    variable f : std_logic_vector(25 downto 0) := (others => '0');
  begin
    if bot = 1 then f(22) := '1'; end if;
    f(16 downto 7) := std_logic_vector(to_unsigned(col, 10));
    return f;
  end function;
  function pat(s, bot, col, w : integer) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned(s, 4)) & std_logic_vector(to_unsigned(bot, 4)) &
           std_logic_vector(to_unsigned(col, 8)) & std_logic_vector(to_unsigned(w, 8)) & x"A5";
  end function;
begin
  clk <= not clk after 5 ns when not done;

  dut : entity work.golden_parity_mem
    generic map (cols_per_row => COLS, subgroups_per_group => SUBG_G,
                 frames_per_mem => frames_per_mem_c)
    port map (clk => clk, reset => reset,
      word_write => word_write, new_frame_write => new_frame_write,
      group_wr_addr => group_wr_addr, subgroup_wr_addr => sub_wr, word_wr_data => wr_data,
      word_read => word_read, new_frame_read => new_frame_read,
      group_rd_addr => group_rd_addr, subgroup_rd_addr => sub_rd,
      word_rd_valid => rd_valid, word_rd_data => rd_data, word_rd_perr => rd_perr);

  stim : process
    variable errs : integer := 0;
    variable got : std_logic_vector(31 downto 0);
    procedure wr_frame(s, bot, col : integer) is
    begin
      group_wr_addr <= far(bot, col); sub_wr <= std_logic_vector(to_unsigned(s, sub_wr'length));
      for w in 0 to WPF-1 loop
        word_write <= '1'; wr_data <= pat(s, bot, col, w);
        if w = 0 then new_frame_write <= '1'; else new_frame_write <= '0'; end if;
        wait until rising_edge(clk);
      end loop;
      word_write <= '0'; new_frame_write <= '0';
      for i in 0 to 5 loop wait until rising_edge(clk); end loop;
    end procedure;
    procedure rd_check(s, bot, col : integer; tag : string) is
      variable n, bad : integer := 0;
      procedure sample is
      begin
        if rd_valid = '1' then
          if rd_data /= pat(s, bot, col, n) or rd_perr = '1' then
            bad := bad + 1;
            if bad = 1 then got := rd_data; end if;
          end if;
          n := n + 1;
        end if;
      end procedure;
    begin
      group_rd_addr <= far(bot, col); sub_rd <= std_logic_vector(to_unsigned(s, sub_rd'length));
      for w in 0 to WPF-1 loop
        word_read <= '1';
        if w = 0 then new_frame_read <= '1'; else new_frame_read <= '0'; end if;
        wait until rising_edge(clk);
        sample;
      end loop;
      word_read <= '0'; new_frame_read <= '0';
      while n < WPF loop
        wait until rising_edge(clk);
        sample;
      end loop;
      if bad /= 0 then
        errs := errs + 1;
        report tag & " FAIL sub " & integer'image(s) & " half " & integer'image(bot) &
               " col " & integer'image(col) & ": " & integer'image(bad) &
               " bad words; first bad word carries col tag " &
               integer'image(to_integer(unsigned(got(23 downto 16)))) severity error;
      end if;
      for i in 0 to 5 loop wait until rising_edge(clk); end loop;
    end procedure;
  begin
    for i in 0 to 4 loop wait until rising_edge(clk); end loop;
    reset <= '0';
    for i in 0 to 4 loop wait until rising_edge(clk); end loop;
    for s in 0 to SUBG_G-1 loop
      for c in 0 to 15 loop
        wr_frame(s, 1, c);
        wr_frame(s, 1, c + 40);
        rd_check(s, 1, c, "PAIR");
        rd_check(s, 1, c + 40, "PAIR");
      end loop;
    end loop;
    report "PAIR test done, failed slots: " & integer'image(errs) severity note;
    for s in 0 to SUBG_G-1 loop for b in 0 to 1 loop for c in 0 to COLS-1 loop
      wr_frame(s, b, c); end loop; end loop; end loop;
    for s in 0 to SUBG_G-1 loop for b in 0 to 1 loop for c in 0 to COLS-1 loop
      rd_check(s, b, c, "SWEEP"); end loop; end loop; end loop;
    if errs = 0 then
      report "GPM BANK TB: ALL CHECKS PASSED (" & integer'image(SUBG_G) & " subgroups x 2 halves x " &
             integer'image(COLS) & " columns, banks per set = " &
             integer'image((COLS-1)/frames_per_mem_c + 1) & ")" severity note;
    else
      report "GPM BANK TB: " & integer'image(errs) & " FAILED slot checks" severity failure;
    end if;
    done <= true; wait;
  end process;
end architecture;
