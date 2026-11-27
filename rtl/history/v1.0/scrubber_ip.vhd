---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = scrubber_ip.vhd
-- 
-- Purpose      = Scrubber IP Core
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
use work.scrubber_ip_pkg.all;
use work.log2_pkg.all;

entity scrubber_ip is
   generic
     (
     total_frames                 : integer := total_frames_c;
     words_per_frame              : integer := words_per_frame_c;
     bits_per_word                : integer := bits_per_word_c;
     dummy_frames                 : integer := dummy_frames_c;
     pipeline_words               : integer := pipeline_words_c;
     device_idcode                : std_logic_vector(31 downto 0) := device_idcode_c;
     sync_retries                 : integer := sync_retries_c;
     cols_per_row                 : integer := cols_per_row_c;
     top_rows                     : integer := top_rows_c;
     bot_rows                     : integer := bot_rows_c;
     cols_per_group               : integer := cols_per_group_c;
     frame_addr_width             : integer := frame_addr_width_c;
     max_frames_per_group         : integer := max_frames_per_group_c;
     subgroups_per_group          : integer := subgroups_per_group_c;
     syndromes_mem_entries        : integer := syndromes_mem_entries_c;
     scanned_groups_without_error : integer := scanned_groups_without_err_c;
     fault_injection              : boolean := fault_injection_c
     );
   port
     (
     clk                          : in  std_logic;
     reset                        : in  std_logic;
     -- Control Interface
     enable                       : in  std_logic;
     golden_pmem_init             : in  std_logic;
     start_frame_addr             : in  std_logic_vector(frame_addr_width-1 downto 0);
     end_frame_addr               : in  std_logic_vector(frame_addr_width-1 downto 0);
     -- Status Interface
     status_state                 : out std_logic_vector(2 downto 0);
     heartbeat                    : out std_logic;
     corr_frame_addr              : out std_logic_vector(frame_addr_width-1 downto 0);
     corr_frame_data              : out std_logic_vector(bits_per_word-1 downto 0);
     corr_frame_valid             : out std_logic;
     parity_frame_addr            : out std_logic_vector(frame_addr_width-1 downto 0);
     parity_frame_data            : out std_logic_vector(bits_per_word-1 downto 0);
     parity_frame_valid           : out std_logic;
     -- ICAP primitive Interface
     icap_csn                     : out std_logic;
     icap_rd_wrn                  : out std_logic;
     icap_wrdata                  : out std_logic_vector(bits_per_word-1 downto 0);
     icap_rddata                  : in  std_logic_vector(bits_per_word-1 downto 0);
     icap_ready                   : in  std_logic;
     icap_clk                     : out std_logic;
     -- FRAME ECC primitive Interface
     fecc_syndromevalid           : in  std_logic;
     fecc_eccerror                : in  std_logic;
     fecc_syndrome                : in  std_logic_vector(log2(words_per_frame)+log2(bits_per_word) downto 0);
     fecc_crcerror                : in  std_logic;
     fecc_far                     : in  std_logic_vector(frame_addr_width-1 downto 0);
     fecc_synword                 : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     fecc_synbit                  : in  std_logic_vector(log2(bits_per_word)-1 downto 0);
     fecc_eccerrorsingle          : in  std_logic;
     -- Fault Injection Interface
     inject_request               : in  std_logic;
     inject_grant                 : out std_logic;
     inject_start                 : in  std_logic;
     inject_stop                  : in  std_logic;
     inject_write_command         : in  std_logic;
     inject_register_access       : in  std_logic;
     inject_desync                : in  std_logic;
     inject_busy                  : out std_logic;
     inject_synced                : out std_logic;
     inject_data_in_fetch         : out std_logic;
     inject_data_out_valid        : out std_logic;
     inject_frame_addr            : in  std_logic_vector(frame_addr_width-1 downto 0);
     inject_num_of_frames         : in  std_logic_vector(log2(total_frames)-1 downto 0);
     inject_cur_frame_index       : out std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     inject_cur_word_index        : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     inject_word_in               : in  std_logic_vector(bits_per_word-1 downto 0);
     inject_word_out              : out std_logic_vector(bits_per_word-1 downto 0)
     );
end scrubber_ip;

architecture top of scrubber_ip is


-- Control Interface
signal crc_only                   : std_logic;
-- Golden Parity Memory
signal pmem_word_write            : std_logic;
signal pmem_new_frame_write       : std_logic;
signal pmem_group_wr_addr         : std_logic_vector(frame_addr_width-1 downto 0);
signal pmem_word_wr_data          : std_logic_vector(bits_per_word-1 downto 0);
signal pmem_word_read             : std_logic;
signal pmem_new_frame_read        : std_logic;
signal pmem_group_rd_addr         : std_logic_vector(frame_addr_width-1 downto 0);
signal pmem_word_rd_data          : std_logic_vector(bits_per_word-1 downto 0);
signal pmem_word_rd_valid         : std_logic;
signal pmem_subgroup_wr_addr      : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal pmem_subgroup_rd_addr      : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
-- Calculated Parity Memory Interface
signal calc_word_read             : std_logic;
signal calc_word_rd_addr          : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal calc_subgroup_rd_addr      : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal calc_word_rd_data          : std_logic_vector(bits_per_word-1 downto 0);
signal calc_word_write            : std_logic;
signal calc_word_wr_addr          : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal calc_subgroup_wr_addr      : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal calc_word_wr_data          : std_logic_vector(bits_per_word-1 downto 0);
signal alg_word_read              : std_logic;
signal alg_word_rd_addr           : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal alg_subgroup_rd_addr       : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal alg_word_rd_data           : std_logic_vector(bits_per_word-1 downto 0);
signal alg_word_write             : std_logic;
signal alg_word_wr_addr           : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal alg_subgroup_wr_addr       : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal alg_word_wr_data           : std_logic_vector(bits_per_word-1 downto 0);
-- Syndromes Handler / Parity Calculator Interface
signal group_frame_addr           : std_logic_vector(frame_addr_width-1 downto 0);
signal start_parity_calc          : std_logic;
signal parity_calc_done           : std_logic;
-- Syndromes Handler / Algorithm Interface
signal start_error_correction     : std_logic;
signal err_group_address          : std_logic_vector(frame_addr_width-1 downto 0);
signal err_frame_count            : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal single_frame_in_subgr      : std_logic_vector(subgroups_per_group-1 downto 0);
signal read_syndromes_mem         : std_logic;
signal syndromes_mem_offset       : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal err_frame_address          : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal err_frame_synword          : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal err_frame_synbit           : std_logic_vector(log2(bits_per_word)-1 downto 0);
signal odd_errors_in_frame        : std_logic;
signal error_correction_done      : std_logic;
-- ICAP Controller Interface
signal icap_start                 : std_logic;
signal icap_stop                  : std_logic;
signal icap_write_cmd             : std_logic;
signal icap_reg_access            : std_logic;
signal icap_desync                : std_logic;
signal icap_busy                  : std_logic;
signal icap_synced                : std_logic;
signal icap_data_in_fetch         : std_logic;
signal icap_data_out_valid        : std_logic;
signal icap_frame_addr            : std_logic_vector(frame_addr_width-1 downto 0);
signal icap_num_of_frames         : std_logic_vector(log2(total_frames)-1 downto 0);
signal icap_cur_frame_index       : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal icap_cur_word_index        : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal icap_data_in               : std_logic_vector(bits_per_word-1 downto 0);
signal icap_data_out              : std_logic_vector(bits_per_word-1 downto 0);
-- ICAP Arbiter Interface
signal icap_arb_request           : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_grant             : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_start             : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_stop              : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_write_cmd         : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_reg_access        : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_desync            : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_busy              : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_synced            : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_data_in_fetch     : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_data_out_valid    : std_logic_vector(icap_arb_channels_c-1 downto 0);
signal icap_arb_frame_addr        : arb_frame_addr_t(icap_arb_channels_c-1 downto 0); 
signal icap_arb_num_of_frames     : arb_num_of_frames_t(icap_arb_channels_c-1 downto 0);
signal icap_arb_cur_frame_index   : arb_current_frame_index_t(icap_arb_channels_c-1 downto 0);
signal icap_arb_cur_word_index    : arb_current_word_index_t(icap_arb_channels_c-1 downto 0);
signal icap_arb_data_in           : arb_data_t(icap_arb_channels_c-1 downto 0);
signal icap_arb_data_out          : arb_data_t(icap_arb_channels_c-1 downto 0);





begin

syndr_handler: entity work.syndrome_handler
  generic map
    (
    scanned_groups_without_error  => scanned_groups_without_error,
    syndromes_mem_entries         => syndromes_mem_entries,
    words_per_frame               => words_per_frame,
    bits_per_word                 => bits_per_word,
    max_frames_per_group          => max_frames_per_group,
    subgroups_per_group           => subgroups_per_group,
    frame_addr_width              => frame_addr_width
    )
  port map
    (
    -- Control Interface
    clk                           => clk,
    reset                         => reset,
    start_frame_addr              => start_frame_addr,
    end_frame_addr                => end_frame_addr,
    crc_only                      => crc_only,
    -- FRAME ECC primitive Interface
    fecc_syndromevalid            => fecc_syndromevalid,
    fecc_eccerror                 => fecc_eccerror,
    fecc_syndrome                 => fecc_syndrome,
    fecc_crcerror                 => fecc_crcerror,
    fecc_far                      => fecc_far,
    fecc_synword                  => fecc_synword,
    fecc_synbit                   => fecc_synbit,
    fecc_eccerrorsingle           => fecc_eccerrorsingle,
    -- Parity Calculator Interface
    group_frame_address           => group_frame_addr,
    start_parity_calc             => start_parity_calc,
    parity_calc_done              => parity_calc_done,
    -- 2D EDC Algorithm Interface
    start_error_correction        => start_error_correction,
    err_group_address             => err_group_address,
    err_frame_count               => err_frame_count,
    single_frame_in_subgr         => single_frame_in_subgr,
    read_syndromes_mem            => read_syndromes_mem,
    syndromes_mem_offset          => syndromes_mem_offset,
    err_frame_address             => err_frame_address,
    err_frame_synword             => err_frame_synword,
    err_frame_synbit              => err_frame_synbit,
    odd_errors_in_frame           => odd_errors_in_frame,
    error_correction_done         => error_correction_done
    );


par_calculator: entity work.parity_calculator
  generic map
    (
    total_frames                  => total_frames,
    words_per_frame               => words_per_frame,
    bits_per_word                 => bits_per_word,
    max_frames_per_group          => max_frames_per_group,
    subgroups_per_group           => subgroups_per_group,
    frame_addr_width              => frame_addr_width
    )
  port map(
    -- Control Interface
    clk                           => clk,
    reset                         => reset,
    start_frame_addr              => start_frame_addr,
    end_frame_addr                => end_frame_addr,
    -- FRAME ECC primitive Interface
    fecc_far                      => fecc_far,
    -- Syndromes Handler Interface
    group_frame_addr              => group_frame_addr,
    start_parity_calc             => start_parity_calc,
    parity_calc_done              => parity_calc_done,
    -- Golden Parity Memory Interface
    pmem_word_write               => pmem_word_write,
    pmem_new_frame_write          => pmem_new_frame_write,
    pmem_group_wr_addr            => pmem_group_wr_addr,
    pmem_subgroup_wr_addr         => pmem_subgroup_wr_addr,
    pmem_word_wr_data             => pmem_word_wr_data,
    pmem_word_read                => pmem_word_read,
    pmem_new_frame_read           => pmem_new_frame_read,
    pmem_group_rd_addr            => pmem_group_rd_addr,
    pmem_subgroup_rd_addr         => pmem_subgroup_rd_addr,
    pmem_word_rd_valid            => pmem_word_rd_valid,
    pmem_word_rd_data             => pmem_word_rd_data,
    -- Calculated Parity Memory Interface
    calc_word_read                => calc_word_read,
    calc_word_rd_addr             => calc_word_rd_addr,
    calc_subgroup_rd_addr         => calc_subgroup_rd_addr,
    calc_word_rd_data             => calc_word_rd_data,
    calc_word_write               => calc_word_write,
    calc_word_wr_addr             => calc_word_wr_addr,
    calc_subgroup_wr_addr         => calc_subgroup_wr_addr,
    calc_word_wr_data             => calc_word_wr_data,
    -- ICAP Arbiter Interface
    icap_request                  => icap_arb_request(par_calc_channel_c),
    icap_grant                    => icap_arb_grant(par_calc_channel_c),
    icap_start                    => icap_arb_start(par_calc_channel_c),
    icap_stop                     => icap_arb_stop(par_calc_channel_c),
    icap_write_command            => icap_arb_write_cmd(par_calc_channel_c),
    icap_register_access          => icap_arb_reg_access(par_calc_channel_c),
    icap_desync                   => icap_arb_desync(par_calc_channel_c),
    icap_busy                     => icap_arb_busy(par_calc_channel_c),
    icap_synced                   => icap_arb_synced(par_calc_channel_c),
    icap_data_in_fetch            => icap_arb_data_in_fetch(par_calc_channel_c),
    icap_data_out_valid           => icap_arb_data_out_valid(par_calc_channel_c),
    icap_frame_addr               => icap_arb_frame_addr(par_calc_channel_c),
    icap_num_of_frames            => icap_arb_num_of_frames(par_calc_channel_c),
    icap_current_frame_index      => icap_arb_cur_frame_index(par_calc_channel_c),
    icap_current_word_index       => icap_arb_cur_word_index(par_calc_channel_c),
    icap_word_in                  => icap_arb_data_in(par_calc_channel_c),
    icap_word_out                 => icap_arb_data_out(par_calc_channel_c)
  );


golden_par_mem: entity work.golden_parity_mem
   generic map
     (
     bits_per_word                => bits_per_word,
     words_per_frame              => words_per_frame,
     frame_addr_width             => frame_addr_width,
     cols_per_row                 => cols_per_row,
     top_rows                     => top_rows,
     bot_rows                     => bot_rows,
     cols_per_group               => cols_per_group,
     subgroups_per_group          => subgroups_per_group,
     frames_per_mem               => frames_per_mem_c
     )
   port map
     (
     clk                          => clk,
     reset                        => reset,
     word_write                   => pmem_word_write,
     new_frame_write              => pmem_new_frame_write,
     group_wr_addr                => pmem_group_wr_addr,
     subgroup_wr_addr             => pmem_subgroup_wr_addr,
     word_wr_data                 => pmem_word_wr_data,
     word_read                    => pmem_word_read,
     new_frame_read               => pmem_new_frame_read,
     group_rd_addr                => pmem_group_rd_addr,
     subgroup_rd_addr             => pmem_subgroup_rd_addr,
     word_rd_valid                => pmem_word_rd_valid,
     word_rd_data                 => pmem_word_rd_data
     );


calc_par_mem : entity work.calc_parity_mem
  generic map
    (
     bits_per_word                => bits_per_word,
     words_per_frame              => words_per_frame,
     subgroups_per_group          => subgroups_per_group
    )
   port map
     (
     clk                          => clk,
     reset                        => reset,
     -- Parity Calculator Interface
     calc_word_write              => calc_word_write,
     calc_word_wr_addr            => calc_word_wr_addr,
     calc_subgroup_wr_addr        => calc_subgroup_wr_addr,
     calc_word_wr_data            => calc_word_wr_data,
     calc_word_read               => calc_word_read,
     calc_word_rd_addr            => calc_word_rd_addr,
     calc_subgroup_rd_addr        => calc_subgroup_rd_addr,
     calc_word_rd_data            => calc_word_rd_data,
     -- Algorithm Calculator Interface
     alg_word_write               => alg_word_write,
     alg_word_wr_addr             => alg_word_wr_addr,
     alg_subgroup_wr_addr         => alg_subgroup_wr_addr,
     alg_word_wr_data             => alg_word_wr_data,
     alg_word_read                => alg_word_read,
     alg_word_rd_addr             => alg_word_rd_addr,
     alg_subgroup_rd_addr         => alg_subgroup_rd_addr,
     alg_word_rd_data             => alg_word_rd_data
     );


algorithm: entity work.edc_algorithm
  generic map
    (
    total_frames                  => total_frames,
    words_per_frame               => words_per_frame,
    bits_per_word                 => bits_per_word,
    frame_addr_width              => frame_addr_width,
    subgroups_per_group           => subgroups_per_group,
    max_frames_per_group          => max_frames_per_group
    )
  port map
    (
    clk                           => clk,
    reset                         => reset,
    -- Syndromes Handler
    start_error_correction        => start_error_correction,
    err_group_address             => err_group_address,
    err_frame_count               => err_frame_count,
    single_frame_in_subgr         => single_frame_in_subgr,
    read_syndromes_mem            => read_syndromes_mem,
    syndromes_mem_offset          => syndromes_mem_offset,
    err_frame_address             => err_frame_address,
    err_frame_synword             => err_frame_synword,
    err_frame_synbit              => err_frame_synbit,
    odd_errors_in_frame           => odd_errors_in_frame,
    error_correction_done         => error_correction_done,
    -- Calculated Parity Memory
    calc_word_write               => alg_word_write,
    calc_word_wr_addr             => alg_word_wr_addr,
    calc_subgroup_wr_addr         => alg_subgroup_wr_addr,
    calc_word_wr_data             => alg_word_wr_data,
    calc_word_read                => alg_word_read,
    calc_word_rd_addr             => alg_word_rd_addr,
    calc_subgroup_rd_addr         => alg_subgroup_rd_addr,
    calc_word_rd_data             => alg_word_rd_data,
    -- ICAP Controller Interface
    icap_request                  => icap_arb_request(algorithm_channel_c),
    icap_grant                    => icap_arb_grant(algorithm_channel_c),
    icap_start                    => icap_arb_start(algorithm_channel_c),
    icap_stop                     => icap_arb_stop(algorithm_channel_c),
    icap_write_command            => icap_arb_write_cmd(algorithm_channel_c),
    icap_register_access          => icap_arb_reg_access(algorithm_channel_c),
    icap_desync                   => icap_arb_desync(algorithm_channel_c),
    icap_busy                     => icap_arb_busy(algorithm_channel_c),
    icap_synced                   => icap_arb_synced(algorithm_channel_c),
    icap_data_in_fetch            => icap_arb_data_in_fetch(algorithm_channel_c),
    icap_data_out_valid           => icap_arb_data_out_valid(algorithm_channel_c),
    icap_frame_addr               => icap_arb_frame_addr(algorithm_channel_c),
    icap_num_of_frames            => icap_arb_num_of_frames(algorithm_channel_c),
    icap_current_frame_index      => icap_arb_cur_frame_index(algorithm_channel_c),
    icap_current_word_index       => icap_arb_cur_word_index(algorithm_channel_c),
    icap_word_in                  => icap_arb_data_in(algorithm_channel_c),
    icap_word_out                 => icap_arb_data_out(algorithm_channel_c)
    );


icap_ctrl: entity work.icap_controller
   generic map
     (
     words_per_frame              => words_per_frame,
     bits_per_word                => bits_per_word,
     dummy_frames                 => dummy_frames,
     pipeline_words               => pipeline_words,
     device_idcode                => device_idcode,
     frame_addr_width             => frame_addr_width,
     total_frames                 => total_frames,
     sync_retries                 => sync_retries,
     config_reg_access            => config_reg_access_c,
     max_frames_per_group         => max_frames_per_group
     )
   port map
     (
     clk                          => clk,
     reset                        => reset,
     -- ICAP Primitive Interface
     icap_csn                     => icap_csn,
     icap_rd_wrn                  => icap_rd_wrn,
     icap_wrdata                  => icap_wrdata,
     icap_rddata                  => icap_rddata,
     icap_ready                   => icap_ready,
     icap_clk                     => icap_clk,
     -- ICAP Controller Interface
     start                        => icap_start,
     stop                         => icap_stop,
     write_command                => icap_write_cmd,
     register_access              => icap_reg_access,
     desync                       => icap_desync,
     busy                         => icap_busy,
     synced                       => icap_synced,
     data_in_fetch                => icap_data_in_fetch,
     data_out_valid               => icap_data_out_valid,
     frame_addr                   => icap_frame_addr,
     num_of_frames                => icap_num_of_frames,
     current_frame_index          => icap_cur_frame_index,
     current_word_index           => icap_cur_word_index,
     word_in                      => icap_data_in,
     word_out                     => icap_data_out
     );



icap_arb: entity work.icap_arbiter
   generic map
     (
     number_of_channels           => icap_arb_channels_c,
     bits_per_word                => bits_per_word,
     frame_addr_width             => frame_addr_width,
     words_per_frame              => words_per_frame,
     max_frames_per_group         => max_frames_per_group,
     total_frames                 => total_frames
     )
   port map
     (
     clk                          => clk,
     reset                        => reset,
     -- ICAP Controller Interface
     start                        => icap_start,
     stop                         => icap_stop,
     write_command                => icap_write_cmd,
     register_access              => icap_reg_access,
     desync                       => icap_desync,
     busy                         => icap_busy,
     synced                       => icap_synced,
     data_in_fetch                => icap_data_in_fetch,
     data_out_valid               => icap_data_out_valid,
     frame_addr                   => icap_frame_addr,
     num_of_frames                => icap_num_of_frames,
     current_frame_index          => icap_cur_frame_index,
     current_word_index           => icap_cur_word_index,
     data_in                      => icap_data_in,
     data_out                     => icap_data_out,
     -- ICAP Arbiter Interface
     arb_request                  => icap_arb_request,
     arb_grant                    => icap_arb_grant,
     arb_start                    => icap_arb_start,
     arb_stop                     => icap_arb_stop,
     arb_write_command            => icap_arb_write_cmd,
     arb_register_access          => icap_arb_reg_access,
     arb_desync                   => icap_arb_desync,
     arb_busy                     => icap_arb_busy,
     arb_synced                   => icap_arb_synced,
     arb_data_in_fetch            => icap_arb_data_in_fetch,
     arb_data_out_valid           => icap_arb_data_out_valid,
     arb_frame_addr               => icap_arb_frame_addr,
     arb_num_of_frames            => icap_arb_num_of_frames,
     arb_current_frame_index      => icap_arb_cur_frame_index,
     arb_current_word_index       => icap_arb_cur_word_index,
     arb_data_in                  => icap_arb_data_in,
     arb_data_out                 => icap_arb_data_out
     );


-- Fault Injection Interface
fault_injection_g: if fault_injection = true generate
  icap_arb_request(fault_injection_channel_c)       <= inject_request;
  icap_arb_start(fault_injection_channel_c)         <= inject_start;
  icap_arb_stop(fault_injection_channel_c)          <= inject_stop;
  icap_arb_write_cmd(fault_injection_channel_c)     <= inject_write_command;
  icap_arb_reg_access(fault_injection_channel_c)    <= inject_register_access;
  icap_arb_desync(fault_injection_channel_c)        <= inject_desync;
  icap_arb_frame_addr(fault_injection_channel_c)    <= inject_frame_addr;
  icap_arb_num_of_frames(fault_injection_channel_c) <= inject_num_of_frames;
  icap_arb_data_in(fault_injection_channel_c)       <= inject_word_in;

  inject_grant                                      <= icap_arb_grant(fault_injection_channel_c);
  inject_busy                                       <= icap_arb_busy(fault_injection_channel_c);
  inject_synced                                     <= icap_arb_synced(fault_injection_channel_c);
  inject_data_in_fetch                              <= icap_arb_data_in_fetch(fault_injection_channel_c);
  inject_data_out_valid                             <= icap_arb_data_out_valid(fault_injection_channel_c);
  inject_cur_frame_index                            <= icap_arb_cur_frame_index(fault_injection_channel_c);
  inject_cur_word_index                             <= icap_arb_cur_word_index(fault_injection_channel_c);
  inject_word_out                                   <= icap_arb_data_out(fault_injection_channel_c);
end generate fault_injection_g;

no_fault_injection_g: if fault_injection = false generate
  inject_grant                                      <= '0';
  inject_busy                                       <= '0';
  inject_synced                                     <= '0';
  inject_data_in_fetch                              <= '0';
  inject_data_out_valid                             <= '0';
  inject_cur_frame_index                            <= (others => '0');
  inject_cur_word_index                             <= (others => '0');
  inject_word_out                                   <= (others => '0');
end generate no_fault_injection_g;
  
end top;
