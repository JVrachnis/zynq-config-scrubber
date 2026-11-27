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
constant sync_retries_c                : integer := 0;
constant cols_per_row_c                : integer := 56;
constant top_rows_c                    : integer := 1;
constant bot_rows_c                    : integer := 1;
constant cols_per_group_c              : integer := 1;
constant frame_addr_width_c            : integer := 26;
constant max_frames_per_group_c        : integer := 64;

-- 2026: frames whose runtime content legitimately breaks the embedded frame ECC
-- (dynamic content: LUTRAM/SRL, or device regions with persistent inconsistency).
-- Frame-ECC events for these FARs are filtered before the syndromes handler;
-- the AXI capture path stays unfiltered for observability. Populate from the
-- background census (campaign/2026-08-28_silicon/FINDINGS.md).
-- 2026 (param branch): the subgroup index is computed both as (f mod S) and as
-- the frame's low log2(S) bits in different modules - equivalent only for
-- power-of-two S. Keep S a power of two.
constant masked_frames_count_c         : integer := 2;
type masked_frames_arr_t is array (0 to masked_frames_count_c-1)
  of std_logic_vector(frame_addr_width_c-1 downto 0);
constant masked_frames_c               : masked_frames_arr_t := (
  0 => "00" & x"001C02",
  1 => "00" & x"01EB9A"
);
constant subgroups_per_group_c         : integer := 2;
constant syndromes_mem_entries_c       : integer := 2*max_frames_per_group_c;  -- 2026-09-03: was a fixed 128; G=128 then hung the handler from the first entry (matrix S4G128). The bench always used 2*G.
constant scanned_groups_without_err_c  : integer := 128;
constant fault_injection_c             : boolean := true;
-- Rev. 1.16 hit-storm self-check: number of correction episodes that may
-- WRITE to the device without one clean scan pass in between before the
-- scrubber declares itself faulty (sticky self_fault, corrections inhibited).
-- Derivation in HITSTORM_NOTES.md. 0 disables the check.
constant hit_storm_limit_c             : integer := 64;
-- Rev. 1.17 (audit D9): progress-watchdog timeout in clock cycles, ~2.7 s at
-- 100 MHz (history in scrubber_ip.vhd). It lives here so that the bench can
-- run the core with the PRODUCTION value instead of a private override; the
-- counter in scrubber_ip takes its range from the generic, never from a
-- literal. 0 disables the watchdog.
constant wd_timeout_cycles_c           : integer := 268435456;
-- Rev. 1.18 watchdog hardening (design and rationale: WD_NOTES.md).
--   wd_abs_factor_c  absolute limit, in timeouts: after this many timeouts
--                    without a completed pass the watchdog fires whatever
--                    anybody claims. It is also the bound on the fault
--                    injector's hold-off (request/grant used to silence the
--                    watchdog for as long as they were high). 8 x 2.68 s =
--                    21.5 s; legitimate injector ownership is tens of ms.
--                    Range 1..15.
--   wd_max_fires_c   consecutive fires (no completed scan sweep in between)
--                    after which the watchdog stops resetting and raises the
--                    sticky wd_unrecoverable instead. 0 = never escalate
--                    (the Rev. 1.17 behaviour). Range 0..15.
constant wd_abs_factor_c               : integer := 8;
constant wd_max_fires_c                : integer := 3;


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
type arb_num_of_frames_t               is array (natural range <>) of std_logic_vector(19 downto 0);
type arb_current_frame_index_t         is array (natural range <>) of std_logic_vector(19 downto 0);
type arb_current_word_index_t          is array (natural range <>) of std_logic_vector(log2(words_per_frame_c)-1 downto 0);
type arb_data_t                        is array (natural range <>) of std_logic_vector(bits_per_word_c-1 downto 0);

-------------------------------------------------------------------------------
------ ICAP CONSTANTS
-------------------------------------------------------------------------------
constant DUMMY_WORD                    : std_logic_vector(31 downto 0) := x"FFFFFFFF";
constant BUS_WIDTH_SYNC                : std_logic_vector(31 downto 0) := x"000000BB";
constant BUS_WIDTH_DETECT              : std_logic_vector(31 downto 0) := x"11220044";
constant SYNC_WORD                     : std_logic_vector(31 downto 0) := x"AA995566";
constant NOOP_WORD                     : std_logic_vector(31 downto 0) := x"20000000";

-- Configuration Packets fields
constant CFG_PKT_TYPE1                 : std_logic_vector(2 downto 0) := "001";
constant CFG_PKT_TYPE2                 : std_logic_vector(2 downto 0) := "010";
constant READ_OPCODE                   : std_logic_vector(1 downto 0) := "01";
constant WRITE_OPCODE                  : std_logic_vector(1 downto 0) := "10";

-- Configuration Registers
constant FAR_REGISTER                  : std_logic_vector(4 downto 0) := "00001";
constant FDRI_REGISTER                 : std_logic_vector(4 downto 0) := "00010";
constant FDRO_REGISTER                 : std_logic_vector(4 downto 0) := "00011";
constant CMD_REGISTER                  : std_logic_vector(4 downto 0) := "00100";
constant STAT_REGISTER                 : std_logic_vector(4 downto 0) := "00111";
constant IDCODE_REGISTER               : std_logic_vector(4 downto 0) := "01100";

-- Command Register Codes
constant WCFG_COMMAND                  : std_logic_vector(31 downto 0) := x"00000001";
constant RCFG_COMMAND                  : std_logic_vector(31 downto 0) := x"00000004";
constant DESYNC_COMMAND                : std_logic_vector(31 downto 0) := x"0000000D";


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
