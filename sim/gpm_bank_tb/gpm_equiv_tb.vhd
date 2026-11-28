-- gpm_equiv_tb.vhd - Rev. 1.20c lockstep equivalence bench.
-- The reference golden_parity_mem_ref is the Rev. 1.20b+bank-fix RTL (git 92b1c85,
-- renamed by run_equiv.sh); the DUT is the working-tree golden_parity_mem (B2 read
-- pipeline, single parity check after the mux, parity generated once). Both get the
-- SAME random inputs every cycle - writes, reads, frame starts, any FAR (incl.
-- column codes 56..63), subgroup, occasional reset, and storage upsets through the
-- sim_corrupt hook (data and parity bits) - and word_rd_valid / word_rd_data /
-- word_rd_perr must be equal on every cycle. Frame-shaped phases (101-word writes
-- and reads of one slot) are mixed with fully random cycles so stored data is
-- actually read back.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.log2_pkg.all;
use work.scrubber_ip_pkg.all;

entity gpm_equiv_tb is
  generic (SUBG_G : integer := subgroups_per_group_c; CYCLES_G : integer := 400000; SEED_G : integer := 1);
end entity;

architecture tb of gpm_equiv_tb is
  constant SW : integer := 36;
  signal clk : std_logic := '0';
  signal reset : std_logic := '1';
  signal word_write, new_frame_write, word_read, new_frame_read : std_logic := '0';
  signal group_wr_addr, group_rd_addr : std_logic_vector(25 downto 0) := (others => '0');
  signal sub_wr, sub_rd : std_logic_vector(log2(SUBG_G)-1 downto 0) := (others => '0');
  signal wr_data : std_logic_vector(31 downto 0) := (others => '0');
  signal cp : std_logic := '0';
  signal ca : integer := 0;
  signal cm : std_logic_vector(SW-1 downto 0) := (others => '0');
  signal v_ref, v_dut, p_ref, p_dut : std_logic;
  signal d_ref, d_dut : std_logic_vector(31 downto 0);
  signal done : boolean := false;
begin
  clk <= not clk after 5 ns when not done;

  ref : entity work.golden_parity_mem_ref
    generic map (cols_per_row => cols_per_row_c, subgroups_per_group => SUBG_G, frames_per_mem => frames_per_mem_c)
    port map (clk => clk, reset => reset, word_write => word_write, new_frame_write => new_frame_write,
      group_wr_addr => group_wr_addr, subgroup_wr_addr => sub_wr, word_wr_data => wr_data,
      word_read => word_read, new_frame_read => new_frame_read, group_rd_addr => group_rd_addr,
      subgroup_rd_addr => sub_rd, word_rd_valid => v_ref, word_rd_data => d_ref, word_rd_perr => p_ref,
      sim_corrupt_pulse => cp, sim_corrupt_addr => ca, sim_corrupt_mask => cm);
  dut : entity work.golden_parity_mem
    generic map (cols_per_row => cols_per_row_c, subgroups_per_group => SUBG_G, frames_per_mem => frames_per_mem_c)
    port map (clk => clk, reset => reset, word_write => word_write, new_frame_write => new_frame_write,
      group_wr_addr => group_wr_addr, subgroup_wr_addr => sub_wr, word_wr_data => wr_data,
      word_read => word_read, new_frame_read => new_frame_read, group_rd_addr => group_rd_addr,
      subgroup_rd_addr => sub_rd, word_rd_valid => v_dut, word_rd_data => d_dut, word_rd_perr => p_dut,
      sim_corrupt_pulse => cp, sim_corrupt_addr => ca, sim_corrupt_mask => cm);

  stim : process
    variable s1, s2 : positive := 1;
    variable r : real;
    variable phase, left, nvalid, nperr, nmis, ncorr : integer := 0;
    variable first : boolean := false;
    impure function rnd(n : integer) return integer is
    begin uniform(s1, s2, r); return integer(floor(r * real(n))); end function;
    impure function rvec(n : integer) return std_logic_vector is
      variable v : std_logic_vector(n-1 downto 0);
    begin for i in 0 to n-1 loop if rnd(2) = 1 then v(i) := '1'; else v(i) := '0'; end if; end loop; return v; end function;
    impure function rfar return std_logic_vector is
      variable f : std_logic_vector(25 downto 0) := rvec(26);
    begin
      if rnd(4) /= 0 then f(12 downto 7) := std_logic_vector(to_unsigned(rnd(cols_per_row_c), 6)); end if;  -- mostly real columns
      return f;
    end function;
  begin
    s1 := SEED_G; s2 := 7 + SEED_G * 3;
    for i in 0 to 4 loop wait until rising_edge(clk); end loop;
    reset <= '0';
    for cyc in 0 to CYCLES_G-1 loop
      -- inputs change just after the edge
      wait for 1 ns;
      cp <= '0';
      if rnd(20000) = 0 then reset <= '1'; else reset <= '0'; end if;
      if rnd(500) = 0 then        -- storage upset at a random word of every bank (data and/or parity bits)
        cp <= '1'; ca <= rnd(512); cm <= (others => '0');
        if rnd(2) = 0 then cm(rnd(32)) <= '1'; else cm(32 + rnd(4)) <= '1'; end if;
        ncorr := ncorr + 1;
      end if;
      if left = 0 then phase := rnd(4); left := 101 + rnd(30); first := true; end if;
      left := left - 1;
      case phase is
        when 0 =>   -- frame write: new_frame on the first word, one slot
          if first then
            new_frame_write <= '1'; group_wr_addr <= rfar; sub_wr <= rvec(sub_wr'length);
          else new_frame_write <= '0'; end if;
          word_write <= '1'; wr_data <= rvec(32); word_read <= '0'; new_frame_read <= '0';
        when 1 =>   -- frame read
          if first then
            new_frame_read <= '1'; group_rd_addr <= rfar; sub_rd <= rvec(sub_rd'length);
          else new_frame_read <= '0'; end if;
          word_read <= '1'; word_write <= '0'; new_frame_write <= '0';
        when others =>   -- fully random
          word_write <= rvec(1)(0); new_frame_write <= rvec(1)(0); word_read <= rvec(1)(0); new_frame_read <= rvec(1)(0);
          if rnd(8) = 0 then group_wr_addr <= rfar; group_rd_addr <= rfar;
            sub_wr <= rvec(sub_wr'length); sub_rd <= rvec(sub_rd'length); end if;
          wr_data <= rvec(32);
      end case;
      first := false;
      wait until rising_edge(clk);
      if v_ref = '1' then nvalid := nvalid + 1; end if;
      if p_ref = '1' then nperr := nperr + 1; end if;
      if v_ref /= v_dut or d_ref /= d_dut or p_ref /= p_dut then
        nmis := nmis + 1;
        if nmis <= 10 then
          report "MISMATCH cycle " & integer'image(cyc) & " valid " & std_logic'image(v_ref) & "/" & std_logic'image(v_dut) &
                 " perr " & std_logic'image(p_ref) & "/" & std_logic'image(p_dut) &
                 " data " & to_hstring(d_ref) & "/" & to_hstring(d_dut) severity error;
        end if;
      end if;
    end loop;
    report "GPM EQUIV S" & integer'image(SUBG_G) & ": " & integer'image(CYCLES_G) & " cycles, " &
           integer'image(nvalid) & " valid reads, " & integer'image(nperr) & " perr reads, " &
           integer'image(ncorr) & " storage upsets, " & integer'image(nmis) & " mismatching cycles" severity note;
    if nmis = 0 and nvalid > 1000 and nperr > 10 then
      report "GPM EQUIV: IDENTICAL (ALL CHECKS PASSED)" severity note;
    else
      report "GPM EQUIV: FAILED" severity failure;
    end if;
    done <= true; wait;
  end process;
end architecture;
