-- ============================================================================
-- dec_tb: dumps the syndrome -> (word, bit, odd) decode of the REAL
-- syndrome_handler entity for all 8192 syndromes (Rev. 1.17 regression, D3).
-- Each syndrome is stored through the handler's own store path (a flagged
-- SYNDROMEVALID pulse in idle writes entry 0) and read back through its
-- algorithm read port; the decode outputs are then printed as
--   SYN <syndrome> <word> <bit> <odd>
-- and judged by fecc_ref.py against the reference Frame-ECC encoder.
-- Only ports that exist in every revision are connected, so the same bench
-- produces the "before" result on the unfixed RTL.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.conv_std_logic_vector;
use std.textio.all;

entity dec_tb is end dec_tb;

architecture tb of dec_tb is
  signal clk    : std_logic := '0';
  signal reset  : std_logic := '1';
  signal sv, ec, rd : std_logic := '0';
  signal syn    : std_logic_vector(12 downto 0) := (others => '0');
  signal zfar   : std_logic_vector(25 downto 0) := (others => '0');
  signal efar   : std_logic_vector(25 downto 0) := (others => '1');
  signal far1   : std_logic_vector(25 downto 0) := conv_std_logic_vector(5, 26);
  signal zoff   : std_logic_vector(5 downto 0) := (others => '0');
  signal z7     : std_logic_vector(6 downto 0) := (others => '0');
  signal z5     : std_logic_vector(4 downto 0) := (others => '0');
  signal w      : std_logic_vector(6 downto 0);
  signal b      : std_logic_vector(4 downto 0);
  signal odd    : std_logic;
  signal done   : boolean := false;
begin
  clk <= not clk after 5 ns when not done else '0';

  dut: entity work.syndrome_handler
    port map (
      clk => clk, reset => reset,
      cur_frame_in => zfar, start_frame_addr => zfar, end_frame_addr => efar,
      crc_only => open,
      fecc_syndromevalid => sv, fecc_eccerror => ec, fecc_syndrome => syn,
      fecc_crcerror => '0', fecc_far => far1, fecc_synword => z7, fecc_synbit => z5,
      fecc_eccerrorsingle => '0',
      group_frame_address => open, start_parity_calc => open, parity_calc_done => '0',
      parity_initialized => '1',
      start_error_correction => open, err_group_address => open, err_frame_count => open,
      single_frame_in_subgr => open,
      read_syndromes_mem => rd, syndromes_mem_offset => zoff,
      err_frame_address => open, err_frame_synword => w, err_frame_synbit => b,
      odd_errors_in_frame => odd, error_correction_done => '0', busy => open);

  process
    variable l : line;
    variable o : integer;
  begin
    for s in 0 to 8191 loop
      reset <= '1';
      wait until rising_edge(clk);
      reset <= '0';
      wait until rising_edge(clk);
      syn <= conv_std_logic_vector(s, 13); sv <= '1'; ec <= '1';
      wait until rising_edge(clk);            -- idle: entry 0 := (frame 0, s)
      sv <= '0'; ec <= '0';
      wait until rising_edge(clk);
      wait until rising_edge(clk);            -- memory written
      rd <= '1';
      wait until rising_edge(clk);            -- synchronous read of entry 0
      rd <= '0';
      wait for 1 ns;
      if odd = '1' then o := 1; else o := 0; end if;
      write(l, string'("SYN "));
      write(l, s); write(l, string'(" "));
      write(l, conv_integer(w)); write(l, string'(" "));
      write(l, conv_integer(b)); write(l, string'(" "));
      write(l, o);
      writeline(output, l);
    end loop;
    done <= true;
    wait;
  end process;
end tb;
