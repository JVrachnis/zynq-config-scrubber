---------------------------------- VHDL Code ----------------------------------
-- package      = scrubber_ip_pkg
-- 
-- File         = scrubber_ip_pkg.vhd
-- 
-- Purpose      = provides VHDL constants and signal types used in the IP Core
-- 
-- Library      = work
-- 
-- Dependencies = log2_pkg
-- 
-- Author       = V. Vlagkoulis
--
-- Copyright    = University of Piraeus 2020
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use work.log2_pkg.all;

package scrubber_ip_pkg is

-------------------------------------------------------------------------------
-- CONSTANTS
-------------------------------------------------------------------------------
constant total_frames_c                : integer := 5153;
constant words_per_frame_c             : integer := 101;
constant bits_per_word_c               : integer := 32;
constant dummy_frames_c                : integer := 1;
constant pipeline_words_c              : integer := 0;
constant device_idcode_c               : std_logic_vector(31 downto 0) := x"13722093";
constant sync_retries_c                : integer := 2;
constant cols_per_row_c                : integer := 56;
constant top_rows_c                    : integer := 1;
constant bot_rows_c                    : integer := 1;
constant cols_per_group_c              : integer := 1;
constant frame_addr_width_c            : integer := 26;
constant max_frames_per_group_c        : integer := 64;
constant subgroups_per_group_c         : integer := 2;
constant syndromes_mem_entries_c       : integer := 128;
constant scanned_groups_without_err_c  : integer := 128;
constant fault_injection_c             : boolean := false;


constant icap_arb_channels_c           : integer;
constant par_calc_channel_c            : integer := 0;
constant algorithm_channel_c           : integer := 1;
constant fault_injection_channel_c     : integer := 2;

constant frames_per_mem_c              : integer := 5;
constant config_reg_access_c           : boolean := false;

-------------------------------------------------------------------------------
-- ICAP ARBITER TYPES
-------------------------------------------------------------------------------
type arb_frame_addr_t                  is array (natural range <>) of std_logic_vector(frame_addr_width_c-1 downto 0);
type arb_num_of_frames_t               is array (natural range <>) of std_logic_vector(log2(total_frames_c)-1 downto 0);
type arb_current_frame_index_t         is array (natural range <>) of std_logic_vector(log2(max_frames_per_group_c)-1 downto 0);
type arb_current_word_index_t          is array (natural range <>) of std_logic_vector(log2(words_per_frame_c)-1 downto 0);
type arb_data_t                        is array (natural range <>) of std_logic_vector(bits_per_word_c-1 downto 0);


end scrubber_ip_pkg;



package body scrubber_ip_pkg is 

function icap_arb_chans(fault_inj : boolean) return integer is
  begin
    if fault_inj = false then
      return 2;
    else
      return 3;
    end if;
end icap_arb_chans;

constant icap_arb_channels_c           : integer := icap_arb_chans(fault_injection_c);

end scrubber_ip_pkg;
