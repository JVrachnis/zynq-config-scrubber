---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = icap_arbiter_tb.vhd
-- 
-- Purpose      = ICAP Arbiter Testbench
-- 
-- Library      = work
-- 
-- Dependencies = icap_pkg, log2_pkg
-- 
-- Author       = V. Vlagkoulis
--
-- Copyright    = University of Piraeus 2020
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.conv_std_logic_vector;
use work.scrubber_ip_pkg.all;
use work.log2_pkg.all;


entity icap_arbiter_tb is
end icap_arbiter_tb;
architecture test of icap_arbiter_tb is

component icap_arbiter
   generic
     (
     number_of_channels      : integer := 3;
     bits_per_word           : integer := 32;
     frame_addr_width        : integer := 26;
     words_per_frame         : integer := 101;
     max_frames_per_group    : integer := 64;
     total_frames            : integer := 5153
     );
   port
     (
     clk                     : in  std_logic;
     reset                   : in  std_logic;
     -- ICAP Controller Interface
     start                   : out std_logic;
     stop                    : out std_logic;
     write_command           : out std_logic;
     register_access         : out std_logic;
     desync                  : out std_logic;
     busy                    : in  std_logic;
     synced                  : in  std_logic;
     data_in_fetch           : in  std_logic;
     data_out_valid          : in  std_logic;
     frame_addr              : out std_logic_vector(frame_addr_width-1 downto 0);
     num_of_frames           : out std_logic_vector(log2(total_frames)-1 downto 0);
     current_frame_index     : in  std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     current_word_index      : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     data_in                 : out std_logic_vector(bits_per_word-1 downto 0);
     data_out                : in  std_logic_vector(bits_per_word-1 downto 0);
     -- ICAP Arbiter Interface
     arb_request             : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_grant               : out std_logic_vector(number_of_channels-1 downto 0);
     arb_start               : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_stop                : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_write_command       : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_register_access     : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_desync              : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_busy                : out std_logic_vector(number_of_channels-1 downto 0);
     arb_synced              : out std_logic_vector(number_of_channels-1 downto 0);
     arb_data_in_fetch       : out std_logic_vector(number_of_channels-1 downto 0);
     arb_data_out_valid      : out std_logic_vector(number_of_channels-1 downto 0);
     arb_frame_addr          : in  arb_frame_addr_t(number_of_channels-1 downto 0); 
     arb_num_of_frames       : in  arb_num_of_frames_t(number_of_channels-1 downto 0);
     arb_current_frame_index : out arb_current_frame_index_t(number_of_channels-1 downto 0);
     arb_current_word_index  : out arb_current_word_index_t(number_of_channels-1 downto 0);
     arb_data_in             : in  arb_data_t(number_of_channels-1 downto 0);
     arb_data_out            : out arb_data_t(number_of_channels-1 downto 0)
     );
end component;

constant number_of_channels    : integer := 3;
signal clk                     : std_logic := '1';
signal reset                   : std_logic;
-- ICAP Controller Interface
signal start                   : std_logic;
signal stop                    : std_logic;
signal write_command           : std_logic;
signal register_access         : std_logic;
signal desync                  : std_logic;
signal busy                    : std_logic;
signal synced                  : std_logic;
signal data_in_fetch           : std_logic;
signal data_out_valid          : std_logic;
signal frame_addr              : std_logic_vector(frame_addr_width_c-1 downto 0);
signal num_of_frames           : std_logic_vector(log2(total_frames_c)-1 downto 0);
signal current_frame_index     : std_logic_vector(log2(max_frames_per_group_c)-1 downto 0);
signal current_word_index      : std_logic_vector(log2(words_per_frame_c)-1 downto 0);
signal data_in                 : std_logic_vector(bits_per_word_c-1 downto 0);
signal data_out                : std_logic_vector(bits_per_word_c-1 downto 0);
-- ICAP Arbiter Interface
signal arb_request             : std_logic_vector(number_of_channels-1 downto 0);
signal arb_grant               : std_logic_vector(number_of_channels-1 downto 0);
signal arb_start               : std_logic_vector(number_of_channels-1 downto 0);
signal arb_stop                : std_logic_vector(number_of_channels-1 downto 0);
signal arb_write_command       : std_logic_vector(number_of_channels-1 downto 0);
signal arb_register_access     : std_logic_vector(number_of_channels-1 downto 0);
signal arb_desync              : std_logic_vector(number_of_channels-1 downto 0);
signal arb_busy                : std_logic_vector(number_of_channels-1 downto 0);
signal arb_synced              : std_logic_vector(number_of_channels-1 downto 0);
signal arb_data_in_fetch       : std_logic_vector(number_of_channels-1 downto 0);
signal arb_data_out_valid      : std_logic_vector(number_of_channels-1 downto 0);
signal arb_frame_addr          : arb_frame_addr_t(number_of_channels-1 downto 0); 
signal arb_num_of_frames       : arb_num_of_frames_t(number_of_channels-1 downto 0);
signal arb_current_frame_index : arb_current_frame_index_t(number_of_channels-1 downto 0);
signal arb_current_word_index  : arb_current_word_index_t(number_of_channels-1 downto 0);
signal arb_data_in             : arb_data_t(number_of_channels-1 downto 0);
signal arb_data_out            : arb_data_t(number_of_channels-1 downto 0);

begin

clk <= not clk after 5 ns;
reset <= '1', '0' after 101 ns;
arb_request <= "000", "001" after 201 ns, "100" after 301 ns;
arb_start <= "111";
busy <= '0', '1' after 211 ns;



arb: icap_arbiter
   generic map
     (
     number_of_channels      => 3,
     bits_per_word           => 32,
     frame_addr_width        => 26,
     words_per_frame         => 101,
     max_frames_per_group    => 64,
     total_frames            => 5153
     )
   port map
     (
     clk                     => clk,
     reset                   => reset,
     -- ICAP Controller Interface
     start                   => start,
     stop                    => stop,
     write_command           => write_command,
     register_access         => register_access,
     desync                  => desync,
     busy                    => busy,
     synced                  => synced,
     data_in_fetch           => data_in_fetch,
     data_out_valid          => data_out_valid,
     frame_addr              => frame_addr,
     num_of_frames           => num_of_frames,
     current_frame_index     => current_frame_index,
     current_word_index      => current_word_index,
     data_in                 => data_in,
     data_out                => data_out,
     -- ICAP Arbiter Interface
     arb_request             => arb_request,
     arb_grant               => arb_grant,
     arb_start               => arb_start,
     arb_stop                => arb_stop,
     arb_write_command       => arb_write_command,
     arb_register_access     => arb_register_access,
     arb_desync              => arb_desync,
     arb_busy                => arb_busy,
     arb_synced              => arb_synced,
     arb_data_in_fetch       => arb_data_in_fetch,
     arb_data_out_valid      => arb_data_out_valid,
     arb_frame_addr          => arb_frame_addr,
     arb_num_of_frames       => arb_num_of_frames,
     arb_current_frame_index => arb_current_frame_index,
     arb_current_word_index  => arb_current_word_index,
     arb_data_in             => arb_data_in,
     arb_data_out            => arb_data_out
     );


  
end test;
