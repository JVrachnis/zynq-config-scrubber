-- synmap_tb: dumps the syndrome -> (word, bit, odd) decode of syndrome_handler
-- for all 8192 syndromes. The three concurrent assignments are copied VERBATIM
-- from rtl/modules/syndrome_handler/syndrome_handler.vhd (lines 211-214, 225-226).
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.conv_std_logic_vector;
use std.textio.all;

entity synmap_tb is end synmap_tb;

architecture tb of synmap_tb is
  signal mem_rd_data         : std_logic_vector(31 downto 0) := (others => '0');
  signal err_frame_synword   : std_logic_vector(6 downto 0);
  signal err_frame_synbit    : std_logic_vector(4 downto 0);
  signal odd_errors_in_frame : std_logic;
begin
  -- ---- verbatim from syndrome_handler.vhd --------------------------------
  err_frame_synword     <= mem_rd_data(11 downto 5) - 25 when  mem_rd_data(11 downto 5) <  32
                      else mem_rd_data(11 downto 5) - 26 when  mem_rd_data(11 downto 5) <  64
                      else mem_rd_data(11 downto 5) - 27 when  mem_rd_data(11 downto 5) <= 127
                      else conv_std_logic_vector(102,err_frame_synword'length);
  err_frame_synbit      <= mem_rd_data(4 downto 0);
  odd_errors_in_frame   <= mem_rd_data(12) when conv_integer(mem_rd_data(11 downto 0))/= 0 else '0';
  -- -------------------------------------------------------------------------
  process
    variable l : line;
    variable o : integer;
  begin
    for s in 0 to 8191 loop
      mem_rd_data <= conv_std_logic_vector(s, 32);
      wait for 1 ns;
      if odd_errors_in_frame = '1' then o := 1; else o := 0; end if;
      write(l, string'("SYN "));
      write(l, s); write(l, string'(" "));
      write(l, conv_integer(err_frame_synword)); write(l, string'(" "));
      write(l, conv_integer(err_frame_synbit));  write(l, string'(" "));
      write(l, o);
      writeline(output, l);
    end loop;
    wait;
  end process;
end tb;
