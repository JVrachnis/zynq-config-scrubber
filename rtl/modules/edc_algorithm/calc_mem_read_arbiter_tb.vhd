---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = calc_mem_read_arbiter_tb.vhd
-- 
-- Purpose      = Calculated Memory Arbiter for the read path
-- 
-- Library      = work
-- 
-- Dependencies = None
-- 
-- Author       = V. Vlagkoulis
--
-- Copyright    = University of Piraeus 2020
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use work.log2_pkg.all;

entity calc_mem_read_arbiter_tb is
end calc_mem_read_arbiter_tb;

architecture test of calc_mem_read_arbiter_tb is


component calc_mem_read_arbiter
   generic
     (
     words_per_frame         : integer := 101;
     bits_per_word           : integer := 32;
     subgroups_per_group     : integer := 2
     );
   port
     (
     clk                     : in  std_logic;
     reset                   : in  std_logic;
     -- Calculated Parity Memory
     calc_word_read          : out std_logic;
     calc_word_rd_addr       : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     calc_subgroup_rd_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     calc_word_rd_data       : in  std_logic_vector(bits_per_word - 1 downto 0);
     -- Algorithm ICAP Interface
     icap_calc_word_read     : in  std_logic;
     icap_calc_word_rd_addr  : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     icap_calc_subg_rd_addr  : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     icap_calc_word_rd_data  : out std_logic_vector(bits_per_word - 1 downto 0);
     icap_calc_read_request  : in  std_logic;
     icap_calc_read_grant    : out std_logic;
     -- Algorithm State Machine
     sm_calc_word_read       : in  std_logic;
     sm_calc_word_rd_addr    : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     sm_calc_subg_rd_addr    : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     sm_calc_word_rd_data    : out std_logic_vector(bits_per_word - 1 downto 0);
     sm_calc_read_request    : in  std_logic;
     sm_calc_read_grant      : out std_logic
     );
end component;

constant words_per_frame       : integer := 101;
constant bits_per_word         : integer := 32;
constant subgroups_per_group   : integer := 2;

signal clk                     : std_logic := '1';
signal reset                   : std_logic;
-- Calculated Parity Memory
signal calc_word_read          : std_logic;
signal calc_word_rd_addr       : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal calc_subgroup_rd_addr   : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal calc_word_rd_data       : std_logic_vector(bits_per_word - 1 downto 0);
-- Algorithm ICAP Interface
signal icap_calc_word_read     : std_logic;
signal icap_calc_word_rd_addr  : std_logic_vector(log2(words_per_frame)-1 downto 0) := (others => '1');
signal icap_calc_subg_rd_addr  : std_logic_vector(log2(subgroups_per_group)-1 downto 0) := (others => '0');
signal icap_calc_word_rd_data  : std_logic_vector(bits_per_word - 1 downto 0);
signal icap_calc_read_request  : std_logic;
signal icap_calc_read_grant    : std_logic;
-- Algorithm State Machine
signal sm_calc_word_read       : std_logic;
signal sm_calc_word_rd_addr    : std_logic_vector(log2(words_per_frame)-1 downto 0) := (others => '0');
signal sm_calc_subg_rd_addr    : std_logic_vector(log2(subgroups_per_group)-1 downto 0) := (others => '1');
signal sm_calc_word_rd_data    : std_logic_vector(bits_per_word - 1 downto 0);
signal sm_calc_read_request    : std_logic;
signal sm_calc_read_grant      : std_logic;


begin


clk <= not clk after 5 ns;
reset <= '1', '0' after 41 ns;
calc_word_rd_data <= x"AAAAAAAA";
icap_calc_read_request <= '0', '0' after 101 ns;
icap_calc_word_read <= '0', '1' after 101 ns;
sm_calc_read_request <= '0', '1' after 101 ns, '0' after 131 ns;
sm_calc_word_read <= '0', '1' after 101 ns;


calc_mem_read_arb: calc_mem_read_arbiter
   generic map
     (
     words_per_frame         => 101,
     bits_per_word           => 32,
     subgroups_per_group     => 2
     )
   port map
     (
     clk                     => clk,
     reset                   => reset,
     -- Calculated Parity Memory
     calc_word_read          => calc_word_read,
     calc_word_rd_addr       => calc_word_rd_addr,
     calc_subgroup_rd_addr   => calc_subgroup_rd_addr,
     calc_word_rd_data       => calc_word_rd_data,
     -- Algorithm ICAP Interface
     icap_calc_word_read     => icap_calc_word_read,
     icap_calc_word_rd_addr  => icap_calc_word_rd_addr,
     icap_calc_subg_rd_addr  => icap_calc_subg_rd_addr,
     icap_calc_word_rd_data  => icap_calc_word_rd_data,
     icap_calc_read_request  => icap_calc_read_request,
     icap_calc_read_grant    => icap_calc_read_grant,
     -- Algorithm State Machine
     sm_calc_word_read       => sm_calc_word_read,
     sm_calc_word_rd_addr    => sm_calc_word_rd_addr,
     sm_calc_subg_rd_addr    => sm_calc_subg_rd_addr,
     sm_calc_word_rd_data    => sm_calc_word_rd_data,
     sm_calc_read_request    => sm_calc_read_request,
     sm_calc_read_grant      => sm_calc_read_grant
     );


end test;
