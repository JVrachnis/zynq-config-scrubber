-- ============================================================================
-- syncalc_tb: the streaming Frame-ECC syndrome calculator and the veto
-- decision of the REAL algorithm_state_machine (Rev. 1.17 regression, D2).
--
-- For every vector of fecc_ref.py ("<nbits> <syndrome> <word> <bit> ...": all
-- 3232 single-bit error patterns, then random 2..7-bit patterns with check
-- bits) the bench presents the pattern as the subgroup parity difference
-- calc[0] and a one-entry group whose stored syndrome is
--   (A) the reference syndrome of the pattern  -> must NOT be vetoed and the
--       entry must reach the Error Correction FIFO (single-frame parity write)
--   (B) that syndrome with one bit flipped     -> must be vetoed, nothing
--       may be written to the Error Correction FIFO
-- The calc-memory read side is modelled as in the design: read grant two
-- cycles after the request (calc_mem_read_arbiter), synchronous RAM read of
-- the registered address (calc_parity_mem).
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.conv_std_logic_vector;
use std.textio.all;

entity syncalc_tb is
  generic (VEC : string := "vectors.txt");
end syncalc_tb;

architecture tb of syncalc_tb is
  constant WPF : integer := 101;
  signal clk    : std_logic := '0';
  signal reset  : std_logic := '1';
  signal done   : boolean := false;
  signal start, ecd : std_logic := '0';
  signal go     : std_logic := '0';
  signal syn    : std_logic_vector(12 downto 0) := (others => '0');
  signal z26    : std_logic_vector(25 downto 0) := (others => '0');
  signal cnt1   : std_logic_vector(5 downto 0) := "000001";
  signal sflag  : std_logic_vector(1 downto 0) := "01";
  signal z6     : std_logic_vector(5 downto 0) := (others => '0');
  signal z7     : std_logic_vector(6 downto 0) := (others => '0');
  signal z5     : std_logic_vector(4 downto 0) := (others => '0');
  signal z3     : std_logic_vector(2 downto 0) := (others => '0');
  signal rd_addr : std_logic_vector(6 downto 0);
  signal rd_sg   : std_logic_vector(0 downto 0);
  signal rd_data : std_logic_vector(31 downto 0) := (others => '0');
  signal req, grant : std_logic := '0';
  signal arb_tr : std_logic := '0';
  signal fifo_wr, fifo_single, veto : std_logic;
  signal n_wr, n_veto : integer := 0;
  type mem_t is array (0 to 127) of std_logic_vector(31 downto 0);
  signal mem : mem_t := (others => (others => '0'));
begin
  clk <= not clk after 5 ns when not done else '0';

  dut: entity work.algorithm_state_machine
    port map (
      clk => clk, reset => reset,
      start_error_correction => start, err_group_address => z26,
      err_frame_count => cnt1, single_frame_in_subgr => sflag,
      read_syndromes_mem => open, syndromes_mem_offset => open,
      err_frame_address => z6, err_frame_synword => z7, err_frame_synbit => z5,
      odd_errors_in_frame => '0', err_frame_syndrome => syn,
      error_correction_done => ecd, sm_dbg => open,
      veto_pulse => veto, veto_count => open, veto_sticky => open,
      calc_word_write => open, calc_word_wr_addr => open, calc_subgroup_wr_addr => open,
      calc_word_wr_data => open, calc_word_read => open,
      calc_word_rd_addr => rd_addr, calc_subgroup_rd_addr => rd_sg,
      calc_word_rd_data => rd_data, calc_read_request => req, calc_read_grant => grant,
      err_corr_busy => '0', err_corr_group_addr => open,
      err_corr_fifo_full => '0', err_corr_fifo_afull => '0', err_corr_fifo_dcount => z3,
      err_corr_fifo_write => fifo_wr, err_corr_single_frame => fifo_single,
      err_corr_frame_address => open, err_corr_frame_synword => open,
      err_corr_frame_synbit => open);

  -- calc memory + read arbiter model, handler start/done handshake, counters
  model: process(clk)
  begin
    if rising_edge(clk) then
      if conv_integer(rd_sg) = 0 then
        rd_data <= mem(conv_integer(rd_addr));
      else
        rd_data <= (others => '1');
      end if;
      if arb_tr = '0' then
        grant <= '0';
        if req = '1' then arb_tr <= '1'; end if;
      else
        grant <= req;
        if req = '0' then arb_tr <= '0'; end if;
      end if;
      if go = '1' then start <= '1'; end if;
      if ecd = '1' then start <= '0'; end if;
      if go = '1' then
        n_wr <= 0; n_veto <= 0;
      else
        if fifo_wr = '1' and fifo_single = '1' then n_wr <= n_wr + 1; end if;
        if veto = '1' then n_veto <= n_veto + 1; end if;
      end if;
    end if;
  end process;

  stim: process
    file f      : text;
    variable l, lo : line;
    variable nb, s, w, b : integer;
    variable sv : std_logic_vector(12 downto 0);
    variable nvec, bad_a, bad_b : integer := 0;
    procedure run_one is
    begin
      go <= '1'; wait until rising_edge(clk); go <= '0';
      wait until rising_edge(clk) and ecd = '1' for 20 us;
      assert ecd = '1' report "episode did not complete" severity failure;
      wait until rising_edge(clk); wait until rising_edge(clk);
    end procedure;
  begin
    wait for 30 ns; wait until rising_edge(clk); reset <= '0';
    wait until rising_edge(clk);
    file_open(f, VEC, read_mode);
    while not endfile(f) loop
      readline(f, l);
      read(l, nb); read(l, s);
      for i in 0 to 127 loop mem(i) <= (others => '0'); end loop;
      wait until rising_edge(clk);
      for i in 1 to nb loop
        read(l, w); read(l, b);
        mem(w)(b) <= '1';
        wait for 0 ns;
      end loop;
      sv := conv_std_logic_vector(s, 13);
      -- (A) consistent
      syn <= sv;
      run_one;
      if n_veto /= 0 or n_wr /= 1 then
        bad_a := bad_a + 1;
        if bad_a <= 10 then
          report "SYNCALC FAIL (A) vector " & integer'image(nvec) & " syndrome " & integer'image(s)
               & " vetoes=" & integer'image(n_veto) & " writes=" & integer'image(n_wr);
        end if;
      end if;
      -- (B) one syndrome bit wrong
      sv(nvec mod 13) := not sv(nvec mod 13);
      syn <= sv;
      run_one;
      if n_veto /= 1 or n_wr /= 0 then
        bad_b := bad_b + 1;
        if bad_b <= 10 then
          report "SYNCALC FAIL (B) vector " & integer'image(nvec) & " syndrome " & integer'image(s)
               & " vetoes=" & integer'image(n_veto) & " writes=" & integer'image(n_wr);
        end if;
      end if;
      nvec := nvec + 1;
    end loop;
    file_close(f);
    write(lo, string'("SYNCALC vectors=")); write(lo, nvec);
    write(lo, string'(" consistent_refused=")); write(lo, bad_a);
    write(lo, string'(" inconsistent_accepted=")); write(lo, bad_b);
    writeline(output, lo);
    done <= true;
    wait;
  end process;
end tb;
