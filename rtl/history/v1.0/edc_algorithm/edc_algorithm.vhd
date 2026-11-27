---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = edc_algorithm.vhd
-- 
-- Purpose      = 2D EDC Algorithm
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

entity edc_algorithm is
   generic
     (
     total_frames            : integer := 5153;
     words_per_frame         : integer := 101;
     bits_per_word           : integer := 32;
     frame_addr_width        : integer := 26;
     subgroups_per_group     : integer := 2;
     max_frames_per_group    : integer := 64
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
     -- ICAP Controller Interface
     icap_request            : out std_logic;
     icap_grant              : in  std_logic;
     icap_start              : out std_logic;
     icap_stop               : out std_logic;
     icap_write_command      : out std_logic;
     icap_register_access    : out std_logic;
     icap_desync             : out std_logic;
     icap_busy               : in  std_logic;
     icap_synced             : in  std_logic;
     icap_data_in_fetch      : in  std_logic;
     icap_data_out_valid     : in  std_logic;
     icap_frame_addr         : out std_logic_vector(frame_addr_width-1 downto 0);
     icap_num_of_frames      : out std_logic_vector(log2(total_frames)-1 downto 0);
     icap_current_frame_index: in  std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     icap_current_word_index : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     icap_word_in            : out std_logic_vector(bits_per_word-1 downto 0);
     icap_word_out           : in  std_logic_vector(bits_per_word-1 downto 0)
     );
end edc_algorithm;

architecture top of edc_algorithm is


constant err_corr_fifo_depth : integer := 4; -- ????
constant err_corr_fifo_width : integer := 1 + log2(max_frames_per_group)+
                                              log2(words_per_frame)+
                                              log2(bits_per_word);
-- Error Correction FIFO
signal err_corr_busy         : std_logic;
signal err_corr_group_addr   : std_logic_vector(frame_addr_width-1 downto 0);
-- Error Correction FIFO
signal err_corr_fifo_empty   : std_logic;
signal err_corr_fifo_full    : std_logic;
signal err_corr_fifo_afull   : std_logic;
signal err_corr_fifo_write   : std_logic;
signal err_corr_fifo_wrdata  : std_logic_vector(err_corr_fifo_width-1 downto 0);
signal err_corr_fifo_read    : std_logic;
signal err_corr_fifo_rddata  : std_logic_vector(err_corr_fifo_width-1 downto 0);
signal err_corr_fifo_dcount  : std_logic_vector(log2(err_corr_fifo_depth) downto 0);
signal err_corr_wr_single    : std_logic;
signal err_corr_wr_faddr     : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal err_corr_wr_synword   : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal err_corr_wr_synbit    : std_logic_vector(log2(bits_per_word)-1 downto 0);
signal err_corr_rd_single    : std_logic;
signal err_corr_rd_faddr     : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal err_corr_rd_synword   : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal err_corr_rd_synbit    : std_logic_vector(log2(bits_per_word)-1 downto 0);
-- Algorithm ICAP Interface
signal icap_calc_word_read   : std_logic;
signal icap_calc_word_rd_addr: std_logic_vector(log2(words_per_frame)-1 downto 0) := (others => '1');
signal icap_calc_subg_rd_addr: std_logic_vector(log2(subgroups_per_group)-1 downto 0) := (others => '0');
signal icap_calc_word_rd_data: std_logic_vector(bits_per_word - 1 downto 0);
signal icap_calc_read_request: std_logic;
signal icap_calc_read_grant  : std_logic;
-- Algorithm State Machine
signal sm_calc_word_read     : std_logic;
signal sm_calc_word_rd_addr  : std_logic_vector(log2(words_per_frame)-1 downto 0) := (others => '0');
signal sm_calc_subg_rd_addr  : std_logic_vector(log2(subgroups_per_group)-1 downto 0) := (others => '1');
signal sm_calc_word_rd_data  : std_logic_vector(bits_per_word - 1 downto 0);
signal sm_calc_read_request  : std_logic;
signal sm_calc_read_grant    : std_logic;


begin


err_corr_fifo_wrdata         <= err_corr_wr_synbit & err_corr_wr_synword &
                                err_corr_wr_faddr & err_corr_wr_single;

err_corr_rd_single           <= err_corr_fifo_rddata(0);
err_corr_rd_faddr            <= err_corr_fifo_rddata(log2(max_frames_per_group) downto 1);
err_corr_rd_synword          <= err_corr_fifo_rddata(log2(max_frames_per_group)+log2(words_per_frame) downto log2(max_frames_per_group)+1);
err_corr_rd_synbit           <= err_corr_fifo_rddata(err_corr_fifo_width-1 downto log2(max_frames_per_group)+log2(words_per_frame)+1);




algorithm: entity work.algorithm_state_machine
   generic map
     (
     words_per_frame         => words_per_frame,
     bits_per_word           => bits_per_word,
     frame_addr_width        => frame_addr_width,
     subgroups_per_group     => subgroups_per_group,
     max_frames_per_group    => max_frames_per_group,
     err_corr_fifo_depth     => err_corr_fifo_depth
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
     calc_word_read          => sm_calc_word_read,
     calc_word_rd_addr       => sm_calc_word_rd_addr,
     calc_subgroup_rd_addr   => sm_calc_subg_rd_addr,
     calc_word_rd_data       => sm_calc_word_rd_data,
     calc_read_request       => sm_calc_read_request,
     calc_read_grant         => sm_calc_read_grant,
     -- Error Correction FIFO
     err_corr_busy           => err_corr_busy,
     err_corr_group_addr     => err_corr_group_addr,
     err_corr_fifo_full      => err_corr_fifo_full,
     err_corr_fifo_afull     => err_corr_fifo_afull,
     err_corr_fifo_dcount    => err_corr_fifo_dcount,
     err_corr_fifo_write     => err_corr_fifo_write,
     err_corr_single_frame   => err_corr_wr_single,
     err_corr_frame_address  => err_corr_wr_faddr,
     err_corr_frame_synword  => err_corr_wr_synword,
     err_corr_frame_synbit   => err_corr_wr_synbit
     );



err_corr_fifo: entity work.fwft_fifo
  generic map
    (
    async_reset              => false,
    sync_reset               => true,
    width                    => err_corr_fifo_width,
    depth                    => err_corr_fifo_depth,
    progfull_threshold       => err_corr_fifo_depth-1,
    progfull_threshold2      => err_corr_fifo_depth-1,
    progempty_threshold      => 1
    )
  port map
    (
    clk                      => clk,
    areset_n                 => '1',
    sreset                   => reset,
    write_mem                => err_corr_fifo_write,
    read_mem                 => err_corr_fifo_read,
    data_in                  => err_corr_fifo_wrdata,
    data_out                 => err_corr_fifo_rddata,
    data_count               => err_corr_fifo_dcount,
    empty                    => err_corr_fifo_empty,
    full                     => err_corr_fifo_full,
    progempty                => open,
    progfull                 => err_corr_fifo_afull,
    progfull2                => open
    );


calc_mem_read_arb: entity work.calc_mem_read_arbiter
   generic map
     (
     words_per_frame         => words_per_frame,
     bits_per_word           => bits_per_word,
     subgroups_per_group     => subgroups_per_group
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



icap_if: entity work.algorithm_icap_if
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
     -- ICAP Controller Interface
     icap_request            => icap_request,
     icap_grant              => icap_grant,
     icap_start              => icap_start,
     icap_stop               => icap_stop,
     icap_write_command      => icap_write_command,
     icap_register_access    => icap_register_access,
     icap_desync             => icap_desync,
     icap_busy               => icap_busy,
     icap_synced             => icap_synced,
     icap_data_in_fetch      => icap_data_in_fetch,
     icap_data_out_valid     => icap_data_out_valid,
     icap_frame_addr         => icap_frame_addr,
     icap_num_of_frames      => icap_num_of_frames,
     icap_current_frame_index=> icap_current_frame_index,
     icap_current_word_index => icap_current_word_index,
     icap_word_in            => icap_word_in,
     icap_word_out           => icap_word_out,
     -- Calculated Parity Memory
     calc_word_read          => icap_calc_word_read,
     calc_word_rd_addr       => icap_calc_word_rd_addr,
     calc_subgroup_rd_addr   => icap_calc_subg_rd_addr,
     calc_word_rd_data       => icap_calc_word_rd_data,
     calc_read_request       => icap_calc_read_request,
     calc_read_grant         => icap_calc_read_grant,
     -- Algorithm ICAP Interface
     err_corr_busy           => err_corr_busy,
     err_corr_group_addr     => err_corr_group_addr,
     -- Error Correction FIFO
     err_corr_fifo_empty     => err_corr_fifo_empty,
     err_corr_fifo_read      => err_corr_fifo_read,
     err_corr_single_frame   => err_corr_rd_single,
     err_corr_frame_address  => err_corr_rd_faddr,
     err_corr_frame_synword  => err_corr_rd_synword,
     err_corr_frame_synbit   => err_corr_rd_synbit
     );

  
end top;
