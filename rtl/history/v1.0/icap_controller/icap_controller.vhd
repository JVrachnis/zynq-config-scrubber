---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = icap_controller.vhd
-- 
-- Purpose      = ICAP Controller
-- 
-- Library      = work
-- 
-- Dependencies = None
-- 
-- Author       = J. Vrachnis
--
-- Copyright    = University of Piraeus 2020
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use work.log2_pkg.all;

entity icap_controller is
   generic
     (
     total_frames                 : integer := 5153;
     words_per_frame              : integer := 101;
     bits_per_word                : integer := 32;
     dummy_frames                 : integer := 1;
     pipeline_words               : integer := 0;
     device_idcode                : std_logic_vector(31 downto 0) := x"13722093";
     frame_addr_width             : integer := 26;
     max_frames_per_group         : integer := 64;
     sync_retries                 : integer := 2;
     config_reg_access            : boolean := false
     );
   port
     (
     clk                          : in  std_logic;
     reset                        : in  std_logic;
     -- ICAP primitive Interface
     icap_csn                     : out std_logic;
     icap_rd_wrn                  : out std_logic;
     icap_wrdata                  : out std_logic_vector(bits_per_word-1 downto 0);
     icap_rddata                  : in  std_logic_vector(bits_per_word-1 downto 0);
     icap_ready                   : in  std_logic;
     icap_clk                     : out std_logic;
     -- ICAP Controller Interface
     start                        : in  std_logic;
     stop                         : in  std_logic;
     write_command                : in  std_logic;
     register_access              : in  std_logic;
     desync                       : in  std_logic;
     busy                         : out std_logic;
     synced                       : out std_logic;
     data_in_fetch                : out std_logic;
     data_out_valid               : out std_logic;
     frame_addr                   : in  std_logic_vector(frame_addr_width-1 downto 0);
     num_of_frames                : in  std_logic_vector(log2(total_frames)-1 downto 0);
     current_frame_index          : out std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     current_word_index           : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     word_in                      : in  std_logic_vector(bits_per_word-1 downto 0);
     word_out                     : out std_logic_vector(bits_per_word-1 downto 0)
     );
end icap_controller;

architecture rtl of icap_controller is



begin

end rtl;
