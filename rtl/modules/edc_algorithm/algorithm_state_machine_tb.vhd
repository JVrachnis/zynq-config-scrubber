---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = algorithm_state_machine.vhd
-- 
-- Purpose      = 2D EDC Algorithm State Machine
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
use ieee.std_logic_arith.conv_std_logic_vector;
use work.log2_pkg.all;

entity algorithm_state_machine_tb is
end algorithm_state_machine_tb;

architecture test of algorithm_state_machine_tb is

component algorithm_state_machine
   generic
     (
     words_per_frame         : integer := 101;
     bits_per_word           : integer := 32;
     frame_addr_width        : integer := 26;
     subgroups_per_group     : integer := 2;
     max_frames_per_group    : integer := 64;
     err_corr_fifo_depth     : integer := 4
     );
   port
     (
     clk                     : in  std_logic;
     reset                   : in  std_logic;
     -- Syndromes Handler
     start_error_correction  : in  std_logic;
     err_group_address       : in  std_logic_vector(frame_addr_width-1 downto 0);
     err_frame_count         : in  std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     single_frame_in_subgr   : in  std_logic_vector(subgroups_per_group-1 downto 0);
     read_syndromes_mem      : out std_logic;
     syndromes_mem_offset    : out std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     err_frame_address       : in  std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     err_frame_synword       : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     err_frame_synbit        : in  std_logic_vector(log2(bits_per_word)-1 downto 0);
     odd_errors_in_frame     : in  std_logic;
     error_correction_done   : out std_logic;
     -- Calculated Parity Memory
     calc_word_write         : out std_logic;
     calc_word_wr_addr       : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     calc_subgroup_wr_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     calc_word_wr_data       : out std_logic_vector(bits_per_word - 1 downto 0);
     calc_word_read          : out std_logic;
     calc_word_rd_addr       : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     calc_subgroup_rd_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     calc_word_rd_data       : in  std_logic_vector(bits_per_word - 1 downto 0);
     calc_read_request       : out std_logic;
     calc_read_grant         : in  std_logic;
     -- Algorithm ICAP Interface
     err_corr_busy           : in  std_logic;
     err_corr_group_addr     : out std_logic_vector(frame_addr_width-1 downto 0);
     -- Error Correction FIFO
     err_corr_fifo_full      : in  std_logic;
     err_corr_fifo_afull     : in  std_logic;
     err_corr_fifo_dcount    : in  std_logic_vector(log2(err_corr_fifo_depth) downto 0);
     err_corr_fifo_write     : out std_logic;
     err_corr_single_frame   : out std_logic;
     err_corr_frame_address  : out std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     err_corr_frame_synword  : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     err_corr_frame_synbit   : out std_logic_vector(log2(bits_per_word)-1 downto 0)
     );
end component;


constant words_per_frame         : integer := 101;
constant bits_per_word           : integer := 32;
constant frame_addr_width        : integer := 26;
constant subgroups_per_group     : integer := 2;
constant max_frames_per_group    : integer := 64;
constant err_corr_fifo_depth     : integer := 4;

signal clk                       : std_logic := '1';
signal reset                     : std_logic;
-- Syndromes Handler
signal start_error_correction    : std_logic;
signal err_group_address         : std_logic_vector(frame_addr_width-1 downto 0);
signal err_frame_count           : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal single_frame_in_subgr     : std_logic_vector(subgroups_per_group-1 downto 0);
signal read_syndromes_mem        : std_logic;
signal syndromes_mem_offset      : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal err_frame_address         : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal err_frame_synword         : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal err_frame_synbit          : std_logic_vector(log2(bits_per_word)-1 downto 0);
signal odd_errors_in_frame       : std_logic;
signal error_correction_done     : std_logic;
-- Calculated Parity Memory
signal calc_word_write           : std_logic;
signal calc_word_wr_addr         : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal calc_subgroup_wr_addr     : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal calc_word_wr_data         : std_logic_vector(bits_per_word - 1 downto 0);
signal calc_word_read            : std_logic;
signal calc_word_rd_addr         : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal calc_subgroup_rd_addr     : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal calc_word_rd_data         : std_logic_vector(bits_per_word - 1 downto 0);
signal calc_read_request         : std_logic;
signal calc_read_grant           : std_logic;
-- Error Correction FIFO
signal err_corr_busy             : std_logic;
signal err_corr_group_addr       : std_logic_vector(frame_addr_width-1 downto 0);
signal err_corr_fifo_dcount      : std_logic_vector(log2(err_corr_fifo_depth) downto 0);
signal err_corr_fifo_full        : std_logic;
signal err_corr_fifo_afull       : std_logic;
signal err_corr_fifo_write       : std_logic;
signal err_corr_single_frame     : std_logic;
signal err_corr_frame_address    : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal err_corr_frame_synword    : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal err_corr_frame_synbit     : std_logic_vector(log2(bits_per_word)-1 downto 0);


signal wr_en        : std_logic;
signal wr_addr      : std_logic_vector(3 downto 0);
signal data_in      : std_logic_vector(18 downto 0);



begin

clk <= not clk after 5 ns;
reset <= '1', '0' after 21 ns;

start_error_correction <= '0', '1' after 101 ns, '0' after 111 ns;
err_group_address <= "00" & x"FFF000";
err_frame_count <= conv_std_logic_vector(1, 6);
single_frame_in_subgr <= "00";
--err_frame_address <= "00" & x"5", "00" & x"7" after 151 ns;
--err_frame_synword <= "000" & x"1";
--err_frame_synbit <= "0" & x"3";
--odd_errors_in_frame <= '1', '1' after 151 ns, '1' after 221 ns;
calc_word_rd_data <= x"00000000", x"00000000" after 411 ns;
calc_read_grant <= '1';
err_corr_fifo_full <= '0';
err_corr_fifo_afull <= '0';
err_corr_fifo_dcount <= (others => '0');
err_corr_busy <= '0';


wr_en <= '0', 
         '1' after 11 ns, '0' after 61 ns;
--         '1' after 11 ns, '0' after 41 ns;
wr_addr <= "0000", 
           "0001" after 21 ns, 
           "0010" after 31 ns, 
           "0011" after 41 ns,
           "0100" after 51 ns;
-- Odd MBU
data_in(0) <= '1'; 
-- Frame Address Column
data_in(6 downto 1) <= "00" & x"4", 
                       "00" & x"7" after 21 ns, 
                       "00" & x"9" after 31 ns, 
                       "00" & x"b" after 41 ns,
                       "00" & x"d" after 51 ns;
-- Word Position
data_in(13 downto 7) <= "000" & x"1", 
                        "000" & x"2" after 21 ns, 
                        "000" & x"2" after 31 ns, 
                        "000" & x"3" after 41 ns,
                        "000" & x"2" after 51 ns;
-- Bit Position
data_in(18 downto 14) <= "00000";



syndromes_mem: entity work.dualportmem
   generic map
     (
     addr_width  => 4,
     data_width  => 19
     )
   port map
     (
     clk         => clk,
     wr_en       => wr_en,
     wr_addr     => wr_addr,
     data_in     => data_in,
     rd_en       => read_syndromes_mem,
     rd_addr     => syndromes_mem_offset(3 downto 0),
     data_out(0) => odd_errors_in_frame,
     data_out(6 downto 1) => err_frame_address,
     data_out(13 downto 7) => err_frame_synword,
     data_out(18 downto 14) => err_frame_synbit
     );



algorithm: algorithm_state_machine
   generic map
     (
     words_per_frame         => words_per_frame,
     bits_per_word           => bits_per_word,
     frame_addr_width        => frame_addr_width,
     subgroups_per_group     => subgroups_per_group,
     max_frames_per_group    => max_frames_per_group
     )
   port map
     (
     clk                     => clk,
     reset                   => reset,
     -- Syndromes Handler
     start_error_correction  => start_error_correction,
     err_group_address       => err_group_address,
     err_frame_count         => err_frame_count,
     single_frame_in_subgr   => single_frame_in_subgr,
     read_syndromes_mem      => read_syndromes_mem,
     syndromes_mem_offset    => syndromes_mem_offset,
     err_frame_address       => err_frame_address,
     err_frame_synword       => err_frame_synword,
     err_frame_synbit        => err_frame_synbit,
     odd_errors_in_frame     => odd_errors_in_frame,
     error_correction_done   => error_correction_done,
     -- Calculated Parity Memory
     calc_word_write         => calc_word_write,
     calc_word_wr_addr       => calc_word_wr_addr,
     calc_subgroup_wr_addr   => calc_subgroup_wr_addr,
     calc_word_wr_data       => calc_word_wr_data,
     calc_word_read          => calc_word_read,
     calc_word_rd_addr       => calc_word_rd_addr,
     calc_subgroup_rd_addr   => calc_subgroup_rd_addr,
     calc_word_rd_data       => calc_word_rd_data,
     calc_read_request       => calc_read_request,
     calc_read_grant         => calc_read_grant,
     -- Error Correction FIFO
     err_corr_busy           => err_corr_busy,
     err_corr_group_addr     => err_corr_group_addr,
     err_corr_fifo_full      => err_corr_fifo_full,
     err_corr_fifo_afull     => err_corr_fifo_afull,
     err_corr_fifo_dcount    => err_corr_fifo_dcount,
     err_corr_fifo_write     => err_corr_fifo_write,
     err_corr_single_frame   => err_corr_single_frame,
     err_corr_frame_address  => err_corr_frame_address,
     err_corr_frame_synword  => err_corr_frame_synword,
     err_corr_frame_synbit   => err_corr_frame_synbit
     );



end test;
