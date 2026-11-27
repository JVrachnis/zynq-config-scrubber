---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = golden_parity_mem_tb.vhd
-- 
-- Purpose      = Golden Parity Memory Testbench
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
use ieee.std_logic_unsigned.all;
use work.log2_pkg.all;


entity golden_parity_mem_tb is
end golden_parity_mem_tb;

architecture rtl of golden_parity_mem_tb is

component golden_parity_mem
   generic
     (
     bits_per_word           : integer := 32;
     words_per_frame         : integer := 101;
     frame_addr_width        : integer := 26;
     cols_per_row            : integer := 74;
     top_rows                : integer := 1;
     bot_rows                : integer := 2;
     cols_per_group          : integer := 2;
     subgroups_per_group     : integer := 2;
     frames_per_mem          : integer := 5
     );
   port
     (
     clk                     : in  std_logic;
     reset                   : in  std_logic;
     word_write              : in  std_logic;
     new_frame_write         : in  std_logic;
     group_wr_addr           : in  std_logic_vector(frame_addr_width-1 downto 0);
     subgroup_wr_addr        : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     word_wr_data            : in  std_logic_vector(bits_per_word - 1 downto 0);
     word_read               : in  std_logic;
     new_frame_read          : in  std_logic;
     group_rd_addr           : in  std_logic_vector(frame_addr_width-1 downto 0);
     subgroup_rd_addr        : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     word_rd_valid           : out std_logic;
     word_rd_data            : out std_logic_vector(bits_per_word - 1 downto 0) := (others => '0')
     );
end component;



signal clk                     : std_logic := '1';
signal reset                   : std_logic := '0';
signal word_write              : std_logic := '0';
signal new_frame_write         : std_logic := '0';
signal group_wr_addr           : std_logic_vector(25 downto 0) := (others => '0');
signal word_wr_data            : std_logic_vector(31 downto 0) := (others => '0');
signal word_read               : std_logic := '0';
signal new_frame_read          : std_logic := '0';
signal group_rd_addr           : std_logic_vector(25 downto 0) := (others => '0');
signal word_rd_data            : std_logic_vector(31 downto 0) := (others => '0');
signal word_rd_valid           : std_logic;
constant subgroups_per_group   : integer := 2;
signal subgroup_wr_addr        : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal subgroup_rd_addr        : std_logic_vector(log2(subgroups_per_group)-1 downto 0);


begin

clk <= not clk after 5 ns;
reset <= '1', '0' after 101 ns;

word_write         <= '0', '1' after 1001 ns;
new_frame_write    <= '0', '1' after 1001 ns, '0' after 1011 ns;
word_wr_data       <= x"00000000", x"00000001" after 1001 ns, x"00000002" after 1011 ns, x"00000003" after 1021 ns, x"00000004" after 1031 ns, x"00000005" after 1041 ns, x"00000006" after 1051 ns, x"00000007" after 1061 ns;
group_wr_addr      <= "00" & x"000000", "00" & x"000280" after 1001 ns;
subgroup_wr_addr   <= "1";

word_read          <= '0', '1' after 2001 ns, '1' after 2011 ns, '1' after 2031 ns, '1' after 2041 ns, '1' after 2051 ns;
new_frame_read     <= '0', '1' after 2001 ns, '0' after 2011 ns, '1' after 2051 ns, '0' after 2061 ns;
group_rd_addr      <= "00" & x"000000", "00" & x"000280" after 2001 ns, "00" & x"000080" after 2051 ns;
subgroup_rd_addr   <= "1";
  


golden_parity: golden_parity_mem
   generic map
     (
     bits_per_word           => 32,
     words_per_frame         => 101,
     frame_addr_width        => 26,
     cols_per_row            => 74,
     top_rows                => 1,
     bot_rows                => 2,
     cols_per_group          => 2,
     subgroups_per_group     => 2,
     frames_per_mem          => 5
     )
   port map
     (
     clk                     => clk,
     reset                   => reset,
     word_write              => word_write,
     new_frame_write         => new_frame_write,
     group_wr_addr           => group_wr_addr,
     subgroup_wr_addr        => subgroup_wr_addr,
     word_wr_data            => word_wr_data,
     word_read               => word_read,
     new_frame_read          => new_frame_read,
     group_rd_addr           => group_rd_addr,
     subgroup_rd_addr        => subgroup_rd_addr,
     word_rd_valid           => word_rd_valid,
     word_rd_data            => word_rd_data
     );


end rtl;
