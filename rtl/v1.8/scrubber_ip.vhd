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
-- Author       = J. Vrachnis
--
-- Copyright    = University of Piraeus 2020
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.scrubber_ip_pkg.all;
use work.device_geometry_pkg.all;
use work.log2_pkg.all;

entity scrubber_ip is
   generic
     (
     words_per_frame              : integer := words_per_frame_c;
     bits_per_word                : integer := bits_per_word_c;
     dummy_frames                 : integer := dummy_frames_c;
     pipeline_words               : integer := pipeline_words_c;
     device_idcode                : std_logic_vector(31 downto 0) := device_idcode_c;
     sync_retries                 : integer := sync_retries_c;
     -- 2026 hardening: progress-watchdog timeout (cycles without a completed
     -- pass while enabled). Default ~84 ms @100 MHz - safely above the 15 ms
     -- init sweep, the longest legitimate silence. 0 disables the watchdog.
     -- 2026-09-01: ~2.7 s @100 MHz. The watchdog exists to recover from a
     -- PERMANENT hang, so a multi-second detection latency is free; a short
     -- timeout instead trips on legitimate long ICAP ownership by another
     -- client (the JTAG-paced fault injector), which is how it used to fire
     -- mid-injection. 0 disables.
     -- Rev. 1.17: default moved to the package (same value, 2**28).
     wd_timeout_cycles            : integer := wd_timeout_cycles_c;
     -- Rev. 1.18 (see scrubber_ip_pkg and the watchdog block below)
     wd_abs_factor                : integer := wd_abs_factor_c;
     wd_max_fires                 : integer := wd_max_fires_c;
     cols_per_row                 : integer := cols_per_row_c;
     golden_parity_check          : boolean := true;   -- 2026-09-03 hardness A/B
     tmr_enable                   : boolean := true;   -- 2026-09-03 hardness A/B
     top_rows                     : integer := top_rows_c;
     bot_rows                     : integer := bot_rows_c;
     cols_per_group               : integer := cols_per_group_c;
     frame_addr_width             : integer := frame_addr_width_c;
     max_frames_per_group         : integer := max_frames_per_group_c;
     subgroups_per_group          : integer := subgroups_per_group_c;
     syndromes_mem_entries        : integer := syndromes_mem_entries_c;
     scanned_groups_without_error : integer := scanned_groups_without_err_c;
     fault_injection              : boolean := fault_injection_c;
     -- Rev. 1.16 hit-storm self-check (see hit_storm_p). 0 disables it.
     hit_storm_limit              : integer := hit_storm_limit_c;
     -- Rev. 1.20: a LOWER limit used instead of hit_storm_limit while the
     -- input hs_test_sel is '1' (test builds only: the wrapper ties the select
     -- to '0' in production). 0 = no test limit. Exists so that the flag path
     -- (latency, pin, interrupt, inhibit, acknowledge) can be exercised on
     -- silicon with a staged burst: one burst costs at most one writing
     -- episode per group (~51 on the xc7z010), below the real limit by design.
     hit_storm_test_limit         : integer := 0;
     masked_frames                : masked_frames_arr_t := masked_frames_c;
     top_col_minors               : col_minors_arr_t := top_col_minors_c;
     bot_col_minors               : col_minors_arr_t := bot_col_minors_c;
     -- Rev. 1.17d: length of the golden (init) sweep as an ELABORATION constant
     -- (the wrapper passes sweep_frames() of its two address literals). 0 = it
     -- is computed from the address ports (benches). Computed from the ports,
     -- synthesis did not fold the 112-term sum: r117b/r117c carry ~970 LUTs
     -- of it (scrubber_ip's own logic 500 -> 1471 LUTs).
     init_sweep_frames            : natural := 0
     );
   port
     (
     clk                          : in  std_logic;
     reset                        : in  std_logic;
     -- Control Interface
     enable                       : in  std_logic;
     -- 2026-09 test mode: freeze the CORRECTOR (not merely the scan). While
     -- high, Frame-ECC error flags are withheld from the syndrome handler, so
     -- no episode starts and nothing is written back. Detection resumes on
     -- release and the accumulated upsets are then handled together, which is
     -- what makes concurrent multi-frame cases stageable on hardware.
     -- Scanning continues (the golden store is untouched), so releasing the
     -- freeze does not disturb the reference.
     -- 2026-09: free-running clock. `clk` may be gated (FREEZE_CLK) to stop the
     -- scrubber's decision logic exactly where it stands; the ICAP arbiter and
     -- controller run from clk_free so the configuration port stays usable
     -- while the core is frozen - otherwise the fault injector, which reaches
     -- ICAPE2 through them, would be frozen too and could not plant anything.
     -- Tie clk_free to the same source as clk when the feature is unused.
     clk_free                     : in  std_logic;
     -- high when the ICAP controller is idle: a safe point to freeze at, since
     -- freezing mid-transaction would strand a burst the frozen client cannot
     -- finish.
     icap_idle                    : out std_logic;
     hold_correction              : in  std_logic := '0';
     -- 2026-09 TEST FREEZE. hold_correction only withholds error flags; the
     -- parity calculator and the correction path keep requesting the ICAP, and
     -- with the 2026 continuous-scan loop running they hold it almost
     -- permanently. The fault injector therefore never wins a grant and its
     -- Start is silently dropped - which is why injections land only ~25% of
     -- the time from JTAG AND from the 2021 PS application, and why the same
     -- application worked in 2019-21 when the scrubber was still reactive.
     -- test_freeze withdraws every scrubber ICAP request, so the port falls to
     -- the injector deterministically. Scanning and correction resume, with the
     -- golden store untouched, when it is released.
     test_freeze                  : in  std_logic := '0';
     -- high when no scrubber client is requesting the port: the injector may
     -- safely take it. Software should poll this after asserting test_freeze.
     icap_free                    : out std_logic;
     -- 2026-09-03 review item 2: post-thaw recovery was uncharacterized because
     -- the watchdog and the golden re-init were invisible from software.
     --   (0) wd_fires(0)      parity of watchdog soft-resets: diff before/after
     --   (1..2) init_drops    2-bit count of parity_initialized 1->0 edges
     --   (3) handoff_timeout  sticky: test_freeze held >655 us without release
     --                        (controller stuck in SYNC/FAILED_SYNC); clears
     --                        when test_freeze drops
     --   (4) tf_release       live: scrubber requests withdrawn, port parked
     test_dbg                     : out std_logic_vector(4 downto 0);
     -- 2026-09-03: live core state, readable over AXI at ~10 ms - the tool for
     -- hangs on the seconds timescale where an ILA is the wrong instrument.
     --   [2:0] wd_fires mod 8  [3] skip_active (Rev. 1.13)  [4] sh_busy  [5]/[6] alg req/grant  [7]/[8] pcalc
     --   req/grant  [9] icap_busy  [10] init  [11] poisoned  [13:12] scan_state
     --   [24:14] arbiter: state, selected_channel, arbiter_register,
     --           grant_register, icap_granted   [25]/[26] injector req/grant
     --   [31:27] alg_dbg(4:0)  (Rev. 1.12 layout)
     core_live                    : out std_logic_vector(31 downto 0);
     -- Rev. 1.16 hit-storm self-check. self_fault is STICKY: it rises when
     -- hit_storm_limit correction episodes have written to the device without
     -- one clean scan pass in between (an upset the scrubber keeps "fixing"
     -- and never removes - the "loop" class of self-upsets, FINDINGS 19.1) and
     -- from then on no new correction episode is started. Cleared only by the
     -- raw reset or self_fault_ack, never by the watchdog soft reset and never
     -- by itself. Level, active high: suitable for a PS interrupt or an
     -- external supervisor.
     self_fault                   : out std_logic;
     self_fault_ack               : in  std_logic := '0';
     -- Rev. 1.20: '1' = count against hit_storm_test_limit (if non-zero)
     -- instead of hit_storm_limit. Wrapper: CTRL bit 18, test builds only.
     hs_test_sel                  : in  std_logic := '0';
     -- Rev. 1.18 watchdog escalation. STICKY: the watchdog has fired
     -- wd_max_fires times in a row without one completed scan sweep in between
     -- and has stopped issuing soft resets (they do not repair a flipped
     -- configuration bit). From then on no correction episode is started
     -- (same gate as self_fault); scanning, capture and status carry on if
     -- they still can. Cleared by the raw reset or self_fault_ack; the ack
     -- RE-ARMS the watchdog (consecutive count zero, timers from zero).
     -- Kept apart from self_fault so that CAPFLAGS bit 3 keeps its meaning;
     -- the wrapper ORs the two onto its SELF_FAULT pin.
     wd_unrecoverable             : out std_logic;
     -- Rev. 1.18 heartbeat for an external supervisor: completed scan sweeps
     -- (scan_wrap), mod 16. Bit 0 toggles once per sweep (3.3 ms on the
     -- xc7z010) and is the wrapper's HEARTBEAT pin. Raw reset only: a watchdog
     -- soft reset neither clears nor toggles it. Stops in any stall, and while
     -- the scan is parked by enable = '0' / test_freeze.
     pass_count                   : out std_logic_vector(3 downto 0);
     -- Rev. 1.18 watchdog observation (bench; open in the wrapper):
     --   (3:0) consecutive-fire count (voted)   (6:4) fire request of replica
     --   0/1/2   (7) soft reset active   (8) toggles on every completed PASS
     --   (rising edge of parity_calc_done - the watchdog's progress event)
     wd_dbg                       : out std_logic_vector(8 downto 0);
     -- Rev. 1.17 correction-guard status (AXI CAPFLAGS 0x14 bits 13:4):
     --   (0)    veto sticky      - a subgroup was refused by the syndrome-
     --                             consistency check (latched here from
     --                             edc_algorithm.veto_event)
     --   (4:1)  veto count       - vetoed subgroups, mod 16
     --   (8:5)  re-count aborts  - episodes dropped by the handler re-count, mod 16
     --   (9)    buffer abort     - sticky: a fetched frame was dropped by the
     --                             frame-buffer check (edc_algorithm.fbuf_abort)
     -- The two sticky bits are cleared only by the raw reset or self_fault_ack
     -- (CTRL bit 14), never by the watchdog soft reset. The two counters have
     -- no reset at all (they wrap; software takes differences).
     corr_guard_dbg               : out std_logic_vector(9 downto 0);
     -- Rev. 1.19 canary (CANARY_NOTES.md, rtl/modules/canary/scrubber_canary.vhd).
     -- Observation: the shared frame attribution (attr_r: the frame a
     -- FRAME_ECC pulse belongs to, held through the handler's sampling cycle)
     -- and the group mark-and-skip is skipping (valid while core_live(3) = 1).
     -- canary_relearn: a core reset WITHOUT preserve_init - the golden parity
     -- is learned again from the device. Raised by the canary only after it
     -- has taken its bit out of a device whose parity was (re)learned with
     -- the bit in. Leave open / '0' when there is no canary.
     attr_frame_o                 : out std_logic_vector(frame_addr_width-1 downto 0);
     skip_group_o                 : out std_logic_vector(10 downto 0);
     -- Rev. 1.19c: attr_r is a frame the scrubber IGNORES BY DESIGN (masked list,
     -- geometry validity) - the static part of masked_hit, WITHOUT the skip term.
     attr_static_o                : out std_logic;
     canary_relearn               : in  std_logic := '0';
     golden_pmem_init             : in  std_logic;
     start_frame_addr             : in  std_logic_vector(frame_addr_width-1 downto 0);
     end_frame_addr               : in  std_logic_vector(frame_addr_width-1 downto 0);
     -- Status Interface
     status_state                 : out std_logic_vector(2 downto 0);
     heartbeat                    : out std_logic;
     scrub_diag                   : out std_logic_vector(7 downto 0);
     -- 2026-09: single-cycle instrumentation pulses, taken at the source rather
     -- than inferred from the capture flag or the diag counters (both of which
     -- are acknowledge- and mode-dependent, and did not track).
     --   detect_pulse  : one per erroneous frame accepted by the handler
     --   correct_pulse : one per completed error correction
     detect_pulse                 : out std_logic;
     correct_pulse                : out std_logic;
     -- 2026-09 multi-hypothesis probe. Three retimings of the detect pulse
     -- have each counted zero while the same build corrects 28/28, so instead
     -- of a fourth guess, count FIVE candidate conditions simultaneously and
     -- let the silicon say which one is true:
     --   0 raw ECCERROR sampled at the SYNDROMEVALID rising edge
     --   1 raw ECCERROR sampled one cycle later (the handler's own point)
     --   2 FILTERED error at the rising edge
     --   3 FILTERED error one cycle later
     --   4 rising edge of error_correction_done
     -- raw vs filtered isolates the masked/validity gate; edge vs delayed
     -- isolates the sampling phase.
     diag_pulses                  : out std_logic_vector(4 downto 0);
     pcalc_dbg                    : out std_logic_vector(7 downto 0);
     -- simulation-only golden-store fault hook (defaults inert; unconnected
     -- in the AXI wrapper, trimmed in synthesis)
     sim_gm_corrupt_pulse         : in std_logic := '0';
     sim_gm_corrupt_addr          : in integer   := 0;
     sim_gm_corrupt_mask          : in std_logic_vector(bits_per_word+bits_per_word/8-1 downto 0) := (others => '0');
     -- simulation-only TMR fault hook (rising edge flips copy A of the TMR'd
     -- registers in pcalc and the handler)
     sim_tmr_flip                 : in std_logic := '0';
     -- simulation-only: starve the parity calculator's arbiter request to
     -- provoke a hang the watchdog must catch
     sim_hang                     : in std_logic := '0';
     -- simulation-only (Rev. 1.20b): the silicon 0x401820 / 0x40169C stall -
     -- the parity calculator HOLDS the ICAP grant (request forced) and its
     -- pass never advances (start_parity_calc withheld): frames flat, every
     -- other channel refused. Defaults '0': the gates fold away.
     sim_hang_grant               : in std_logic := '0';
     -- simulation-only (Rev. 1.17): a rising edge puts the watchdog counters
     -- sim_wd_margin_c (episode timer: twice that) short of their limits, so a bench can take the
     -- watchdog through its real compare/fire/recover path with the PRODUCTION
     -- timeout without simulating 2**28 cycles. Any hold-off still clears
     -- them. Inside translate_off: not in the netlist.
     sim_wd_near                  : in std_logic := '0';
     -- simulation-only (Rev. 1.20): a rising edge puts the injector hold-off
     -- timer (inj) sim_wd_margin_c short of its limit. Separate from
     -- sim_wd_near so that a bench can reach that bound on its own (the abs
     -- limit is then still 2**31 cycles away). Inside translate_off.
     sim_wd_inj_near              : in std_logic := '0';
     -- simulation-only (Rev. 1.18) watchdog fault hooks; tied to zero in the
     -- wrapper. Bits 2..7 act on replica (1:0) only, as LEVELS (one cycle = a
     -- transient flip, held = a stuck fault):
     --   (2) its fire request reads '1'      (3) its fire request reads '0'
     --   (4) its copy of the reset-hold counter reads 16
     --   (5) its copy of the consecutive-fire count reads 15
     --   (6) its copy of wd_unrecoverable reads '1'
     --   (7) its copy of the soft-reset flag reads '1'
     -- and two faults OUTSIDE the watchdog that used to silence it for ever:
     --   (8) parity_calc_done stuck high (seen by everyone)
     --   (9) the injector grant, as the watchdog sees it, stuck high
     sim_wd_fault                 : in std_logic_vector(9 downto 0) := (others => '0');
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
     inject_num_of_frames         : in  std_logic_vector(19 downto 0);
     inject_cur_frame_index       : out std_logic_vector(19 downto 0);
     inject_cur_word_index        : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     inject_data_in               : in  std_logic_vector(bits_per_word-1 downto 0);
     inject_data_out              : out std_logic_vector(bits_per_word-1 downto 0)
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
-- These two signals feed the parity_calculator and are driven by the scan
-- driver / syndrome-handler mux below (single driver).
signal group_frame_addr           : std_logic_vector(frame_addr_width-1 downto 0);
signal start_parity_calc          : std_logic;
signal parity_calc_done           : std_logic;
signal parity_initialized         : std_logic;
signal parity_poisoned            : std_logic;  -- 2026 hardening
signal pmem_word_rd_perr          : std_logic;  -- 2026 hardening
-- 2026 hardening: watchdog + self-reset
signal core_reset                 : std_logic;
signal preserve_init_i            : std_logic;      -- Rev. 1.19
signal wd_rst                     : std_logic;      -- Rev. 1.18: voted (combinational)
-- Rev. 1.18 watchdog: three replicas, see the block comment at wd_rep_g.
-- (Rev. 1.17, audit D9, for the record: the counter was `integer range 0 to
-- 16777215` against a timeout of 2**28 - the compare could never be true and
-- synthesis removed the register. The widths below FOLLOW the generic and the
-- assertions next to wd_rep_g keep it that way.)
function wd_bits(n : integer) return integer is      -- bits that hold n
  variable v, w : integer;
begin
  v := n; w := 0;
  while v > 0 loop
    v := v / 2; w := w + 1;
  end loop;
  if w = 0 then w := 1; end if;
  return w;
end function;
function wd_maj(a, b, c : std_logic) return std_logic is
begin
  return (a and b) or (a and c) or (b and c);
end function;
function wd_maj(a, b, c : unsigned) return unsigned is
begin
  return (a and b) or (a and c) or (b and c);
end function;
constant wd_w_c                   : integer := wd_bits(wd_timeout_cycles - 1);
constant wd_ep_factor_c           : integer := 4;    -- Rev. 1.17 (audit D10): episode limit, in timeouts
constant wd_hold_len_c            : integer := 16;   -- soft-reset pulse, cycles
-- Rev. 1.20: completed sweeps after the end of a soft reset before the
-- consecutive-fire count is forgiven (15 sweeps = ~50 ms of real scanning on
-- the xc7z010; was: the first completed sweep). 4-bit saturating count.
constant wd_recover_sweeps_c      : integer := 15;
subtype wd_hold_t                 is unsigned(4 downto 0);
subtype wd_nib_t                  is unsigned(3 downto 0);
type wd_hold_arr_t                is array (0 to 2) of wd_hold_t;
type wd_nib_arr_t                 is array (0 to 2) of wd_nib_t;
signal wd_hold_x                  : wd_hold_arr_t := (others => (others => '0'));
signal wd_consec_x                : wd_nib_arr_t  := (others => (others => '0'));
signal wd_swc_x                   : wd_nib_arr_t  := (others => (others => '0'));  -- Rev. 1.20: sweeps since the last soft reset (sat.)
signal wd_unrec_x                 : std_logic_vector(2 downto 0) := "000";
signal wd_rst_x                   : std_logic_vector(2 downto 0) := "000";
signal wd_fire_x                  : std_logic_vector(2 downto 0) := "000";
-- Rev. 1.19 (boot-time watchdog): ARMED once the host has started the scrubber
-- (icap_ready = CTRL b0 seen high after the raw reset); cleared by the raw reset only.
signal wd_armed_x                 : std_logic_vector(2 downto 0) := "000";
attribute DONT_TOUCH              : string;
attribute DONT_TOUCH of wd_hold_x, wd_consec_x, wd_swc_x, wd_unrec_x, wd_rst_x, wd_fire_x, wd_armed_x : signal is "true";
signal wd_unrec                   : std_logic;      -- voted
signal wd_rst_d                   : std_logic := '0';
signal wd_unrec_d                 : std_logic := '0';
signal wd_pcd_d                   : std_logic := '0';
signal wd_pass_tgl                : std_logic := '0';
signal wd_inj                     : std_logic;
signal wd_inj_g                   : std_logic;   -- Rev. 1.20b: injector granted (holds the port)
signal wd_epis                    : std_logic;
signal wd_fires                   : integer range 0 to 255 := 0;
signal pcd_raw                    : std_logic;
signal pass_cnt                   : unsigned(3 downto 0) := (others => '0');
signal wd_inhibit                 : std_logic := '0';
signal inj_revoke                 : std_logic := '0';
signal pcalc_icap_req_i           : std_logic;
signal alg_icap_req_i             : std_logic;
-- 2026-09: raw stop lines, so test_freeze can OR an abort onto them
signal pcalc_icap_stop_i          : std_logic;
signal alg_icap_stop_i            : std_logic;
signal tf_stop                    : std_logic := '0';
signal tf_release                 : std_logic := '0';
signal tf_wait_cnt                : unsigned(16 downto 0) := (others => '0');
signal handoff_timeout            : std_logic := '0';
signal init_drops                 : unsigned(1 downto 0) := (others => '0');
signal init_d                     : std_logic := '0';
-- Syndrome-handler outputs (were previously bound directly to the parity
-- calculator; now routed through the scan-driver mux)
signal sh_start_parity_calc       : std_logic;
signal sh_group_frame_addr        : std_logic_vector(frame_addr_width-1 downto 0);
signal sh_busy                    : std_logic;
signal alg_dbg                    : std_logic_vector(7 downto 0);
signal arb_dbg                    : std_logic_vector(10 downto 0);
-- 2026 masked-frames filter (see scrubber_ip_pkg.masked_frames_c)
-- attr_r registers attributed_frame(fecc_far); since the handler and filter
-- previously computed attributed_frame(fecc_far 1-cycle delayed)
-- combinationally, the registered value is identical - but the long
-- subtract/ROM chain now ends in a register (timing fix).
signal attr_r                     : std_logic_vector(frame_addr_width-1 downto 0) := (others=>'0');
-- 2026-09-03 mark-and-skip (FINDINGS 14.3): a group whose episodes keep ending
-- without a single correction write is beyond the code's capacity (two
-- even-multiplicity frames in one subgroup). Left alone, the handler re-enters
-- that episode on every pass and the rest of the device is scanned at ~10 %
-- duty. After 3 consecutive write-less episodes on the same group, its
-- Frame-ECC events are masked for 2^29 cycles (~5.4 s; the timer is 29 bits
-- of ones, an earlier comment said 2^28) and beyond_capacity is raised; then
-- it is retried, in case the pattern has changed.
-- Rev. 1.17 (audit D8): "write-less" became "changed nothing" - see
-- alg_fx_p / mark_skip_p. An episode whose write-backs put back exactly what
-- was read counts like one that issued no write.
signal sh_busy_d                  : std_logic := '0';
signal sh_busy_q                  : std_logic_vector(3 downto 0) := (others=>'0');
signal ep_had_write               : std_logic := '0';
signal ep_changed                 : std_logic := '0';
-- fetched-frame / written-frame signatures of the algorithm channel
signal fx_rd, fx_wr               : std_logic_vector(31 downto 0) := (others=>'0');
signal fx_dov_d                   : std_logic := '0';
signal fx_f                       : std_logic_vector(3 downto 1) := (others=>'0');
signal fx_n                       : integer range 0 to words_per_frame := 0;
-- Rev. 1.17 (audit D7): the scan range as the calculator and the handler need it
-- Rev. 1.17b: length of the golden (init) sweep in frames, from the geometry
-- table (see init_frames_p); a FAR value FRAME_ECCE2 never shows, for the
-- handler's disabled range-end compare.
signal init_frames                : std_logic_vector(19 downto 0);
constant far_never_c              : std_logic_vector(frame_addr_width-1 downto 0) := (others => '1');
signal far_never                  : std_logic_vector(frame_addr_width-1 downto 0);
signal far_zero                   : std_logic_vector(frame_addr_width-1 downto 0);
signal ep_group                   : std_logic_vector(10 downto 0) := (others=>'0');  -- half & column
signal fail_group                 : std_logic_vector(10 downto 0) := (others=>'0');
signal fail_cnt                   : unsigned(1 downto 0) := (others=>'0');
signal skip_group                 : std_logic_vector(10 downto 0) := (others=>'0');
signal skip_active                : std_logic := '0';
signal skip_timer                 : unsigned(28 downto 0) := (others=>'0');
signal beyond_capacity            : std_logic := '0';
signal fecc_eccerror_filt         : std_logic;
-- Rev. 1.16 hit-storm self-check
signal detect_pulse_i             : std_logic := '0';   -- shadow of the out port
signal scan_wrap                  : std_logic := '0';   -- one cycle per completed pass
signal pass_dirty                 : std_logic := '0';
signal storm_cnt                  : integer range 0 to hit_storm_limit := 0;
signal storm_fault                : std_logic := '0';
signal storm_lim                  : integer range 0 to hit_storm_limit;   -- Rev. 1.20
signal masked_hit                 : std_logic;
signal static_hit                 : std_logic;   -- Rev. 1.19c (canary quiet-sweep monitor), from attr_c
-- Rev. 1.19c (timing, r119_test first build WNS -0.213 on attr_r -> masked_hit -> handler): the canary's
-- copy of attr_r. Same D, same enable, same cycle (attr_c = attr_r at every clock); DONT_TOUCH so that
-- synthesis does not merge it back. The canary's compare and its static-mask cone hang on attr_c, not
-- on the core's masked_hit / handler path.
signal attr_c                     : std_logic_vector(frame_addr_width-1 downto 0) := (others=>'0');
attribute DONT_TOUCH of attr_c    : signal is "true";
-- Rev. 1.17 correction-guard status (see port corr_guard_dbg)
signal veto_event                 : std_logic;
signal veto_count                 : std_logic_vector(3 downto 0);
signal fbuf_abort                 : std_logic;
signal recount_abort_cnt          : std_logic_vector(3 downto 0);
signal veto_sticky                : std_logic := '0';
signal fbuf_sticky                : std_logic := '0';
-- 2026-09: waveform probe. Four build-and-measure cycles established that the
-- validity FILTER, not the sampling phase, gates the detect pulse - and that
-- ~12% of frames raise a raw ECC event. What remains unknown is the timing of
-- attr_r / masked_hit against the error flag, which is a waveform question.
attribute mark_debug : string;
attribute mark_debug of masked_hit, fecc_eccerror_filt, attr_r, detect_pulse : signal is "true";
-- 2026-11-23 (attributes only): the cern0 ILA hunt lost these to optimisation /
-- hierarchy renaming (FINDINGS 19.5); keep them as probe-able nets.
attribute mark_debug of sh_busy, alg_icap_req_i, alg_dbg, skip_active, ep_had_write, fail_cnt : signal is "true";
-- Continuous-scan driver
signal scan_start                 : std_logic := '0';
signal scan_accepted              : std_logic := '0';
signal pass_frames                : std_logic_vector(19 downto 0);
signal scan_group_addr            : std_logic_vector(frame_addr_width-1 downto 0);
type scan_state_t is (SCAN_WAIT_INIT, SCAN_ISSUE, SCAN_RUN, SCAN_ADVANCE);
signal scan_state                 : scan_state_t := SCAN_WAIT_INIT;
-- 2026 hardening: recover from SEU-induced illegal FSM states (Vivado synthesis attr).
attribute fsm_safe_state : string;
attribute fsm_safe_state of scan_state : signal is "reset_state";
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
signal err_frame_syndrome         : std_logic_vector(log2(words_per_frame)+log2(bits_per_word) downto 0);  -- Rev. 1.17 (D2 veto)
signal error_correction_done      : std_logic;
attribute mark_debug of start_error_correction, error_correction_done, read_syndromes_mem, syndromes_mem_offset, err_frame_synword, err_frame_synbit : signal is "true";  -- 2026-11-23, attributes only (cern0 ILA)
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
signal icap_num_of_frames         : std_logic_vector(19 downto 0);
signal icap_cur_frame_index       : std_logic_vector(19 downto 0);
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

-- Diagnostic status word (observation only; does not affect scan/correct/ICAP/injection)
signal diag                       : std_logic_vector(7 downto 0);
-- Parity-calculator FSM diagnostic word (observation only)
signal pcalc_dbg_i                : std_logic_vector(7 downto 0);



begin

syndr_handler: entity work.syndrome_handler
  generic map
    (
    tmr_en                        => tmr_enable,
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
    reset                         => core_reset,
    start_frame_addr              => start_frame_addr,
    -- Rev. 1.17b/c: the handler flushes a group when the bounded pass that
    -- read it COMPLETES (parity_calc_done) and on nothing else. Its FAR-based
    -- flush conditions are tied off: end_frame_addr and the FAR it compares
    -- (below) are constants that never match, and the constant FAR's group
    -- bits are never 0.
    --   * "FAR = end of range": 0x401BAA/B (Rev. 1.17) never appear on the
    --     device, 0x401BA9 appears one frame early.
    --   * "FAR at a group boundary": the FAR output leads the pulse by TWO
    --     frames (ILA X2_03), so that condition fired at the pulse of a
    --     column's NEXT-TO-LAST frame: an upset in the last frame was never
    --     part of the flushed group. Together with another upset in the
    --     column the Rev. 1.17 re-count then found one flagged frame too many
    --     in every compare pass and dropped every episode (silicon X3_01:
    --     0x401A84 + 0x401AA3 never corrected, 10 re-count aborts, skip).
    end_frame_addr                => far_zero,
    crc_only                      => crc_only,
    -- FRAME ECC primitive Interface
    cur_frame_in                  => attr_r,               -- 2026: shared frame attribution
    fecc_syndromevalid            => fecc_syndromevalid,
    fecc_eccerror                 => fecc_eccerror_filt,   -- 2026: masked-frames filtered
    fecc_syndrome                 => fecc_syndrome,
    fecc_crcerror                 => fecc_crcerror,
    fecc_far                      => far_never,            -- Rev. 1.17c: flush conditions only; the frame comes in on cur_frame_in
    fecc_synword                  => fecc_synword,
    fecc_synbit                   => fecc_synbit,
    fecc_eccerrorsingle           => fecc_eccerrorsingle,
    -- Parity Calculator Interface
    group_frame_address           => sh_group_frame_addr,
    start_parity_calc             => sh_start_parity_calc,
    parity_calc_done              => parity_calc_done,
    pcalc_req                     => icap_arb_request(par_calc_channel_c),
    parity_poisoned               => parity_poisoned,
    sim_flip_tmr                  => sim_tmr_flip,
    parity_initialized            => parity_initialized,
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
    err_frame_syndrome            => err_frame_syndrome,   -- Rev. 1.17
    recount_abort                 => open,
    recount_abort_cnt             => recount_abort_cnt,    -- Rev. 1.17 (AXI 0x14[12:9])
    error_correction_done         => error_correction_done,
    -- Scan Driver Interface
    busy                          => sh_busy
    );


par_calculator: entity work.parity_calculator
  generic map
    (
    tmr_en                        => tmr_enable,
    words_per_frame               => words_per_frame,
    bits_per_word                 => bits_per_word,
    max_frames_per_group          => max_frames_per_group,
    subgroups_per_group           => subgroups_per_group,
    frame_addr_width              => frame_addr_width
    )
  port map(
    pass_frames                   => pass_frames,
    -- Control Interface
    clk                           => clk,
    reset                         => core_reset,
    start_frame_addr              => start_frame_addr,
    end_frame_addr                => end_frame_addr,       -- last frame, inclusive (legacy unbounded read only)
    init_frames                   => init_frames,          -- Rev. 1.17b: the init sweep ends on this count
    -- FRAME ECC primitive Interface
    fecc_far                      => fecc_far,
    -- Syndromes Handler Interface
    group_frame_addr              => group_frame_addr,
    start_parity_calc             => start_parity_calc,
    parity_calc_done              => pcd_raw,
    parity_poisoned               => parity_poisoned,
    parity_initialized            => parity_initialized,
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
    pmem_word_rd_perr             => pmem_word_rd_perr,
    preserve_init                 => preserve_init_i,   -- Rev. 1.19: wd_rst and not canary_relearn
    sim_flip_tmr                  => sim_tmr_flip,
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
    icap_request                  => pcalc_icap_req_i,
    icap_grant                    => icap_arb_grant(par_calc_channel_c),
    icap_start                    => icap_arb_start(par_calc_channel_c),
    icap_stop                     => pcalc_icap_stop_i,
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
    icap_data_in                  => icap_arb_data_in(par_calc_channel_c),
    icap_data_out                 => icap_arb_data_out(par_calc_channel_c),
    -- Diagnostic Interface (observation only)
    pcalc_dbg                     => pcalc_dbg_i
  );


golden_par_mem: entity work.golden_parity_mem
   generic map
     (
     parity_check_en              => golden_parity_check,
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
     reset                        => core_reset,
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
     word_rd_data                 => pmem_word_rd_data,
     word_rd_perr                 => pmem_word_rd_perr,
     sim_corrupt_pulse            => sim_gm_corrupt_pulse,
     sim_corrupt_addr             => sim_gm_corrupt_addr,
     sim_corrupt_mask             => sim_gm_corrupt_mask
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
     reset                        => core_reset,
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
    words_per_frame               => words_per_frame,
    bits_per_word                 => bits_per_word,
    frame_addr_width              => frame_addr_width,
    subgroups_per_group           => subgroups_per_group,
    max_frames_per_group          => max_frames_per_group
    )
  port map
    (
    clk                           => clk,
    reset                         => core_reset,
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
    err_frame_syndrome            => err_frame_syndrome,   -- Rev. 1.17
    error_correction_done         => error_correction_done,
    alg_dbg                       => alg_dbg,
    veto_event                    => veto_event,           -- Rev. 1.17 (AXI 0x14[4])
    veto_count                    => veto_count,           -- Rev. 1.17 (AXI 0x14[8:5])
    fbuf_abort                    => fbuf_abort,           -- Rev. 1.17 (AXI 0x14[13])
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
    icap_request                  => alg_icap_req_i,
    icap_grant                    => icap_arb_grant(algorithm_channel_c),
    icap_start                    => icap_arb_start(algorithm_channel_c),
    icap_stop                     => alg_icap_stop_i,
    icap_write_command            => icap_arb_write_cmd(algorithm_channel_c),
    icap_register_access          => icap_arb_reg_access(algorithm_channel_c),
    icap_desync                   => icap_arb_desync(algorithm_channel_c),
    icap_busy                     => icap_arb_busy(algorithm_channel_c),
    icap_synced                   => icap_arb_synced(algorithm_channel_c),
    icap_data_in_fetch            => icap_arb_data_in_fetch(algorithm_channel_c),
    icap_data_out_valid           => icap_arb_data_out_valid(algorithm_channel_c),
    icap_frame_addr               => icap_arb_frame_addr(algorithm_channel_c),
    icap_num_of_frames            => icap_arb_num_of_frames(algorithm_channel_c),
    icap_current_frame_index      => icap_arb_cur_frame_index(algorithm_channel_c)(log2(max_frames_per_group)-1 downto 0),
    icap_current_word_index       => icap_arb_cur_word_index(algorithm_channel_c),
    icap_data_in                  => icap_arb_data_in(algorithm_channel_c),
    icap_data_out                 => icap_arb_data_out(algorithm_channel_c)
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
     sync_retries                 => sync_retries,
     config_reg_access            => config_reg_access_c,
     max_frames_per_group         => max_frames_per_group
     )
   port map
     (
     clk                          => clk_free,   -- 2026-09: not gated
     reset                        => core_reset,
     -- ICAP Primitive Interface
     icap_csn                     => icap_csn,
     icap_rd_wrn                  => icap_rd_wrn,
     icap_wrdata                  => icap_wrdata,
     icap_rddata                  => icap_rddata,
     icap_ready                   => icap_ready,
     icap_clk                     => icap_clk,
     -- ICAP Controller Interface
     start                        => icap_start,
     stop_command                 => icap_stop,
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
     data_out                     => icap_data_out
     );



icap_arb: entity work.icap_arbiter
   generic map
     (
     number_of_channels           => icap_arb_channels_c,
     bits_per_word                => bits_per_word,
     frame_addr_width             => frame_addr_width,
     words_per_frame              => words_per_frame,
     max_frames_per_group         => max_frames_per_group
     )
   port map
     (
     clk                          => clk_free,   -- 2026-09: not gated
     reset                        => core_reset,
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
     arb_dbg                      => arb_dbg,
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
  -- Rev. 1.18: a request that was standing when the watchdog fired is VOID
  -- until it is withdrawn (inj_revoke, see wd_obs_p)
  icap_arb_request(fault_injection_channel_c)       <= inject_request and not inj_revoke;
  icap_arb_start(fault_injection_channel_c)         <= inject_start;
  icap_arb_stop(fault_injection_channel_c)          <= inject_stop;
  icap_arb_write_cmd(fault_injection_channel_c)     <= inject_write_command;
  icap_arb_reg_access(fault_injection_channel_c)    <= inject_register_access;
  icap_arb_desync(fault_injection_channel_c)        <= inject_desync;
  icap_arb_frame_addr(fault_injection_channel_c)    <= inject_frame_addr;
  icap_arb_num_of_frames(fault_injection_channel_c) <= inject_num_of_frames;
  icap_arb_data_in(fault_injection_channel_c)       <= inject_data_in;

  inject_grant                                      <= icap_arb_grant(fault_injection_channel_c);
  inject_busy                                       <= icap_arb_busy(fault_injection_channel_c);
  inject_synced                                     <= icap_arb_synced(fault_injection_channel_c);
  inject_data_in_fetch                              <= icap_arb_data_in_fetch(fault_injection_channel_c);
  inject_data_out_valid                             <= icap_arb_data_out_valid(fault_injection_channel_c);
  inject_cur_frame_index                            <= icap_arb_cur_frame_index(fault_injection_channel_c);
  inject_cur_word_index                             <= icap_arb_cur_word_index(fault_injection_channel_c);
  inject_data_out                                   <= icap_arb_data_out(fault_injection_channel_c);
end generate fault_injection_g;

no_fault_injection_g: if fault_injection = false generate
  inject_grant                                      <= '0';
  inject_busy                                       <= '0';
  inject_synced                                     <= '0';
  inject_data_in_fetch                              <= '0';
  inject_data_out_valid                             <= '0';
  inject_cur_frame_index                            <= (others => '0');
  inject_cur_word_index                             <= (others => '0');
  inject_data_out                                   <= (others => '0');
end generate no_fault_injection_g;

-- ---------------------------------------------------------------------------
-- Diagnostic status word (OBSERVATION ONLY).
-- Purely reads existing internal signals; drives no scan/correct/ICAP/injection
-- logic. Sticky bits latch until 'reset'. diag(0)/diag(4) are registered copies
-- of live levels (one-cycle delayed).
--   diag(0) = parity_initialized                        (LIVE level)
--   diag(1) = sticky: start_parity_calc ever '1'
--   diag(2) = sticky: parity_calc_done ever '1'
--   diag(3) = sticky: start_error_correction ever '1'
--   diag(4) = icap_arb_request(par_calc_channel_c)      (LIVE level)
--   diag(5) = sticky: icap_arb_grant(par_calc_channel_c) ever '1'
--   diag(6) = sticky: icap_arb_request(algorithm_channel_c) ever '1'
--   diag(7) = sticky: icap_arb_grant(algorithm_channel_c) ever '1'
-- ---------------------------------------------------------------------------
diag_proc: process(clk)
begin
  if rising_edge(clk) then
    if core_reset = '1' then
      diag <= (others => '0');
    else
      -- live (registered) level copies
      diag(0) <= parity_initialized;
      diag(4) <= icap_arb_request(par_calc_channel_c);
      -- sticky latches
      if start_parity_calc = '1' then
        diag(1) <= '1';
      end if;
      if parity_calc_done = '1' then
        diag(2) <= '1';
      end if;
      if start_error_correction = '1' then
        diag(3) <= '1';
      end if;
      if icap_arb_grant(par_calc_channel_c) = '1' then
        diag(5) <= '1';
      end if;
      if icap_arb_request(algorithm_channel_c) = '1' then
        diag(6) <= '1';
      end if;
      if icap_arb_grant(algorithm_channel_c) = '1' then
        diag(7) <= '1';
      end if;
    end if;
  end if;
end process diag_proc;

-- Drive diagnostic outputs (previously undriven / floating)
-- correction-handshake event counters (2026 silicon diagnosis):
-- [3:1] start_error_correction pulse count (3-bit wrap)
-- [6:4] error_correction_done pulse count (3-bit wrap)
-- [7]   toggles on err_corr_busy falling edge (one EDC ICAP cycle completed)
-- ---------------------------------------------------------------------------
-- Masked-frames filter: suppress Frame-ECC error events for frames whose
-- content legitimately breaks the embedded ECC (dynamic frames). The frame a
-- pulse belongs to is (1-cycle-delayed FAR)-1; the identity also holds one
-- cycle after the pulse, so a combinational compare is stable across the
-- handler's sampling points. The AXI capture path stays unfiltered.
-- ---------------------------------------------------------------------------
mask_reg: process(clk)
begin
  if rising_edge(clk) then
    -- Rev. 1.17c: attr_r is HELD through the cycle after a pulse. The ILA
    -- (X2_03) shows the FAR output stepping IN the pulse cycle, so one cycle
    -- later attributed_frame already names the NEXT frame - the note above
    -- ("the identity also holds one cycle after the pulse") was not true on
    -- the device. The handler takes its idle -> store decision in that
    -- second cycle from the filtered flag: a flagged MASKED frame followed
    -- by an unmasked one was dropped by the store and accepted by the state
    -- machine - an entry-less episode per pass, then mark-and-skip of the
    -- column (bench with the measured FAR timing: skip on a clean device).
    if fecc_syndromevalid = '0' then
      attr_r <= attributed_frame(fecc_far, top_col_minors, bot_col_minors);
      attr_c <= attributed_frame(fecc_far, top_col_minors, bot_col_minors);   -- Rev. 1.19c
    end if;
    -- Rev. 1.17c: the last frame of a half-row needs no state here. The ILA
    -- (X2_02) shows the FAR output at the next row's first address one cycle
    -- before that frame's pulse: attributed_frame resolves 0x400000 and
    -- 0x800000 to the last minor of column 55 of the half just finished.
    -- (Rev. 1.17b's "FAR held for two pulses" rule was built on a capture one
    -- cycle later and never fired at a pulse; removed.)
  end if;
end process;
far_never <= far_never_c;
far_zero  <= (others => '0');
mask_cmp: process(attr_r, skip_active, skip_group)
  variable hit : std_logic;
  variable cur : std_logic_vector(frame_addr_width-1 downto 0);
begin
  hit := '0';
  cur := attr_r;
  -- explicit masked list (dynamic/LUTRAM frames of a future design)
  for i in masked_frames'range loop
    if cur = masked_frames(i) then
      hit := '1';
    end if;
  end loop;
  -- 2026 geometry validity filter: the 2026-08-29 census showed every
  -- background 0x0653 event decodes to an address outside the device's
  -- block-0 configuration space (column > cols_per_row-1, nonzero row or
  -- nonzero block type) - readback artifacts from the brief boundary overrun
  -- and the range-end region, not real frames. Ignore them generically.
  if cur(frame_addr_width-1 downto 23) /= "000" then hit := '1'; end if;      -- block type
  if cur(21 downto 17) /= "00000" then hit := '1'; end if;                     -- row
  if to_integer(unsigned(cur(16 downto 7))) > cols_per_row - 1 then
    hit := '1';                                                                -- column
  else
    -- 2026: minor-validity from the measured per-column geometry
    if cur(22) = '0' then
      if to_integer(unsigned(cur(6 downto 0))) >= top_col_minors(to_integer(unsigned(cur(16 downto 7)))) then hit := '1'; end if;
    else
      if to_integer(unsigned(cur(6 downto 0))) >= bot_col_minors(to_integer(unsigned(cur(16 downto 7)))) then hit := '1'; end if;
    end if;
  end if;
  if skip_active = '1' and (cur(22) & cur(16 downto 7)) = skip_group then hit := '1'; end if;
  masked_hit <= hit;
end process;
-- Rev. 1.19c: the static part of masked_hit (masked list, geometry validity), for the canary only
static_cmp: process(attr_c)
  variable hit : std_logic;
  variable cur : std_logic_vector(frame_addr_width-1 downto 0);
begin
  hit := '0';
  cur := attr_c;
  for i in masked_frames'range loop
    if cur = masked_frames(i) then hit := '1'; end if;
  end loop;
  if cur(frame_addr_width-1 downto 23) /= "000" then hit := '1'; end if;
  if cur(21 downto 17) /= "00000" then hit := '1'; end if;
  if to_integer(unsigned(cur(16 downto 7))) > cols_per_row - 1 then
    hit := '1';
  else
    if cur(22) = '0' then
      if to_integer(unsigned(cur(6 downto 0))) >= top_col_minors(to_integer(unsigned(cur(16 downto 7)))) then hit := '1'; end if;
    else
      if to_integer(unsigned(cur(6 downto 0))) >= bot_col_minors(to_integer(unsigned(cur(16 downto 7)))) then hit := '1'; end if;
    end if;
  end if;
  static_hit <= hit;
end process;
fecc_eccerror_filt <= fecc_eccerror and (not masked_hit) and (not hold_correction) and (not test_freeze)
                      and (not storm_fault)    -- Rev. 1.16: a storming scrubber starts no new episode
                      and (not wd_inhibit);    -- Rev. 1.18: nor does one whose watchdog has given up
                                               -- (wd_unrecoverable, one register later: same LUT)

-- ---------------------------------------------------------------------------
-- Rev. 1.16 hit-storm self-check.
-- What the "loop" self-upset of FINDINGS 19.1 (prod 0x401405 w66 b3) looks
-- like from inside is not errors everywhere: the unfiltered AXI capture sees
-- ONE frame address, on every poll, for as long as anyone watches, and the
-- correction-start/-done counters keep advancing - the scrubber corrects, the
-- upset is still there, it corrects again. Detections per pass are therefore
-- the wrong quantity (a legitimate 16-upset burst has more of them than the
-- storm). A scrubber that keeps WRITING into a device it never scans clean is
-- the dangerous case, so that is what is counted: correction episodes that
-- wrote (ep_had_write, as mark-and-skip defines it) since the last CLEAN scan
-- pass - a complete sweep without one detect pulse. hit_storm_limit of them
-- raise the sticky self_fault and withhold the error flag from the handler
-- (above), exactly as hold_correction does: scanning, the heartbeat and the
-- AXI capture carry on, nothing more is written.
--   * a burst of upsets costs a bounded number of writing episodes and is
--     followed by a clean pass, which clears the count;
--   * hold_correction / test_freeze / an active skip filter the error flag, so
--     held or skipped upsets start no episode and their passes are clean;
--   * write-less episodes (beyond capacity) are not counted - that class
--     belongs to mark-and-skip.
-- Deliberately tiny (one counter, two flags) and on the RAW reset: neither the
-- watchdog soft reset nor the flag itself clears the alarm.
-- ---------------------------------------------------------------------------
-- Rev. 1.20 (2026-11-27 silicon follow-up, step 2: a 3 x 80-frame staged burst
-- did not raise the flag). Counting rule REVIEWED and KEPT: the unit is a
-- writing correction EPISODE, the window is "since the last clean sweep".
--   * An episode corrects every flagged frame of its group at once, so a
--     burst costs at most one writing episode per group (~51 groups on the
--     xc7z010) and is followed by a clean sweep: no flag at 64, as intended.
--   * A writing livelock never scans clean, so the count accumulates ACROSS
--     sweeps: at one episode per sweep (the rate the silicon samples favour)
--     64 episodes take ~0.2 s; back to back, milliseconds. Silicon: flagged in
--     self-upset trials at 128 ms, 276 ms, 0.65-0.77 s, 2.24 s (FINDINGS 22).
--   * Rejected alternative "writes per sweep window": a livelock confined to
--     one group writes ~1x per sweep, so a per-sweep threshold would have to
--     be ~2 to see it - and every burst of > 2 upsets would raise a sticky,
--     correction-inhibiting false alarm. Counting single write-backs instead
--     of episodes changes nothing for the livelock (one frame per episode).
-- What was missing is testability: a deliberate trigger on silicon needs
-- repeated writes without a clean sweep, which JTAG-paced planting (one plant
-- per ~65 ms = ~20 clean sweeps) cannot produce. Hence hit_storm_test_limit /
-- hs_test_sel: a test build can lower the limit at run time so that a staged
-- burst (planted under HOLD_CORRECTION, released at once) exceeds it.
-- Bench: core_tb section 17 (one-episode-per-sweep livelock at both limits,
-- the test limit honoured, the per-sweep-window rule shown to miss it).
storm_lim <= hit_storm_test_limit when hs_test_sel = '1' and hit_storm_test_limit > 0
             else hit_storm_limit;
assert hit_storm_test_limit >= 0 and hit_storm_test_limit <= hit_storm_limit
  report "scrubber_ip: hit_storm_test_limit must be 0 (none) or 1..hit_storm_limit" severity failure;
hit_storm_p : process(clk)
begin
  if rising_edge(clk) then
    if reset = '1' or self_fault_ack = '1' or hit_storm_limit = 0 then
      pass_dirty  <= '0';
      storm_cnt   <= 0;
      storm_fault <= '0';
    else
      if detect_pulse_i = '1' then
        pass_dirty <= '1';
      end if;
      if scan_wrap = '1' then                -- a full pass has just completed
        pass_dirty <= detect_pulse_i;
      end if;
      if sh_busy = '0' and sh_busy_d = '1' and ep_had_write = '1' then
        if storm_cnt >= storm_lim - 1 then   -- Rev. 1.20: >= (the select may lower the limit mid-count)
          -- synthesis translate_off
          if storm_fault = '0' then
            report "IPDBG hit-storm: SELF-FAULT raised (" & integer'image(storm_lim)
                 & " writing episodes without a clean pass) - corrections inhibited";
          end if;
          -- synthesis translate_on
          storm_fault <= '1';
        else
          storm_cnt <= storm_cnt + 1;
        end if;
      elsif scan_wrap = '1' and pass_dirty = '0' then
        -- ... and it was clean: the scrubber is coping
        -- synthesis translate_off
        if storm_cnt /= 0 and storm_fault = '0' then
          report "IPDBG hit-storm: clean pass after " & integer'image(storm_cnt)
               & " writing episode(s)";
        end if;
        -- synthesis translate_on
        storm_cnt <= 0;
      end if;
    end if;
  end if;
end process;
self_fault <= storm_fault;

-- ---------------------------------------------------------------------------
-- Rev. 1.17 correction-guard status for software (port corr_guard_dbg).
-- Observation only: nothing here feeds back into the scrubber. Same reset
-- discipline as the hit-storm flag: raw reset or self_fault_ack, so a
-- watchdog soft reset does not erase the evidence.
-- ---------------------------------------------------------------------------
corr_guard_p : process(clk)
begin
  if rising_edge(clk) then
    if reset = '1' or self_fault_ack = '1' then
      veto_sticky <= '0';
      fbuf_sticky <= '0';
    else
      if veto_event = '1' then veto_sticky <= '1'; end if;
      if fbuf_abort = '1' then fbuf_sticky <= '1'; end if;
    end if;
  end if;
end process;
corr_guard_dbg <= fbuf_sticky & recount_abort_cnt & veto_count & veto_sticky;

-- ---------------------------------------------------------------------------
-- Rev. 1.17 (audit D8): did a correction write CHANGE the frame?
-- Mark-and-skip used to ask "did the episode issue a write". A livelock whose
-- write-backs change nothing (pair rule on a location outside the frame, a
-- parity merge with an all-zero difference after the golden store learned the
-- upset) issues writes for ever and was never caught: 11-44 write-backs per
-- ms in the audit, on silicon the cern0 sequence.
-- The algorithm reads the frame (FETCH), then writes it back corrected. Both
-- streams pass here on their way through the arbiter, so a CRC-32 of the 101
-- words read is compared with a CRC-32 of the 101 words written: equal means
-- the write-back was a no-op. (CRC rather than an XOR fold: every difference
-- of up to three bits, and every burst within one word, changes it.) The
-- sample points are the controller's own: data_out with data_out_valid;
-- data_in two cycles after data_in_fetch, the cycle it loads icap_wrdata.
-- The controller holds data_in_fetch for 102 cycles and uses 101 words (it
-- asks early and stops late), so the write side takes the first
-- words_per_frame samples only.
-- A wrong "changed" verdict (clock gated mid-burst, an aborted fetch) only
-- delays the skip; a wrong "unchanged" needs a CRC collision.
-- ---------------------------------------------------------------------------
alg_fx_p : process(clk)
  function crc_step(c, d : std_logic_vector(31 downto 0)) return std_logic_vector is
    variable v : std_logic_vector(31 downto 0) := c;
  begin
    for i in 0 to 31 loop                        -- c * x^32 mod P, then + d
      if v(31) = '1' then
        v := (v(30 downto 0) & '0') xor x"04C11DB7";
      else
        v := v(30 downto 0) & '0';
      end if;
    end loop;
    return v xor d;
  end function;
  variable rd_v, wr_v : std_logic;
begin
  if rising_edge(clk) then
    if core_reset = '1' then
      fx_rd <= (others=>'0'); fx_wr <= (others=>'0');
      fx_dov_d <= '0'; fx_f <= (others=>'0'); fx_n <= 0;
    else
      rd_v := icap_arb_grant(algorithm_channel_c) and (not icap_write_cmd) and icap_data_out_valid;
      wr_v := icap_arb_grant(algorithm_channel_c) and icap_write_cmd and icap_data_in_fetch;
      fx_dov_d <= rd_v;
      fx_f     <= fx_f(2 downto 1) & wr_v;
      if rd_v = '1' then
        if fx_dov_d = '0' then                   -- first word of a fetch
          fx_rd <= crc_step(x"00000000", icap_data_out(31 downto 0));
        else
          fx_rd <= crc_step(fx_rd, icap_data_out(31 downto 0));
        end if;
      end if;
      if fx_f(2) = '1' then
        if fx_f(3) = '0' then                    -- first word of a write-back
          fx_wr <= crc_step(x"00000000", icap_data_in(31 downto 0));
          fx_n  <= 1;
        elsif fx_n /= words_per_frame then
          fx_wr <= crc_step(fx_wr, icap_data_in(31 downto 0));
          fx_n  <= fx_n + 1;
        end if;
      end if;
    end if;
  end if;
end process;

-- Two detectors watch the episodes, and they are not the same question.
--   mark-and-skip (here): the scrubber is NOT CHANGING the device. Three
--     consecutive episodes on one group that changed nothing - no write, or
--     only no-op write-backs - mean the pattern is beyond the code (or beyond
--     its decoder): mask that group for 5.4 s, raise beyond_capacity, keep
--     scrubbing everything else. Local, temporary, not a fault of the scrubber.
--   hit-storm (above): the scrubber KEEPS CHANGING the device and it never
--     scans clean. hit_storm_limit writing episodes without one clean pass:
--     an upset that is back after every correction, or corrections computed
--     from garbage. That is the scrubber (or the device) being faulty: sticky
--     self_fault, every correction inhibited, software must acknowledge.
-- Neither covers the other. A no-op loop skipped here never reaches the storm
-- limit (its group is masked, the passes turn clean, the count clears) and
-- deserves no alarm; a storm changes the frame every time, so it never looks
-- like "no change" here and runs into the storm limit. Hit-storm still counts
-- episodes that wrote (ep_had_write), no-op or not: unchanged.
mark_skip_p : process(clk)
begin
  if rising_edge(clk) then
    if core_reset = '1' then
      sh_busy_d <= '0'; ep_had_write <= '0'; fail_cnt <= (others=>'0');
      sh_busy_q <= (others=>'0'); ep_changed <= '0';
      skip_active <= '0'; skip_timer <= (others=>'0'); beyond_capacity <= '0';
    else
      sh_busy_d <= sh_busy;
      sh_busy_q <= sh_busy_q(2 downto 0) & sh_busy;
      if sh_busy = '1' and sh_busy_d = '0' then          -- episode starts
        ep_had_write <= '0';
        ep_changed   <= '0';
        ep_group     <= attr_r(22) & attr_r(16 downto 7);
      end if;
      if alg_icap_req_i = '1' then ep_had_write <= '1'; end if;
      -- a write-back has just ended (last word sampled): did it differ from
      -- what was fetched for it?
      if fx_f(3) = '1' and fx_f(2) = '0' and fx_wr /= fx_rd then
        ep_changed <= '1';
      end if;
      -- episodes cut short by the test controls (hold/freeze abort the handler)
      -- are not evidence of anything: forget the streak.
      if hold_correction = '1' or test_freeze = '1' then
        fail_cnt <= (others=>'0');
      elsif sh_busy_q(3 downto 2) = "10" then            -- episode ended (seen 3
        -- cycles late, so the verdict on its last write-back is in)
        if ep_changed = '1' then
          fail_cnt <= (others=>'0');
        else
          if ep_group = fail_group and fail_cnt /= 3 then
            fail_cnt <= fail_cnt + 1;
          else
            fail_cnt <= to_unsigned(1, 2);
          end if;
          fail_group <= ep_group;
          if ep_group = fail_group and fail_cnt = 2 then   -- third episode without effect
            skip_active     <= '1';
            skip_group      <= ep_group;
            skip_timer      <= (others=>'1');
            beyond_capacity <= '1';
            fail_cnt        <= (others=>'0');
            -- synthesis translate_off
            report "IPDBG mark-and-skip: group skipped after 3 episodes without effect (last one "
                 & "had_write=" & std_logic'image(ep_had_write) & ")";
            -- synthesis translate_on
          end if;
        end if;
      end if;
      if skip_active = '1' then
        if skip_timer = 0 then skip_active <= '0'; else skip_timer <= skip_timer - 1; end if;
      end if;
    end if;
  end if;
end process;

scrub_diag(0) <= diag(0);
ec_counters: block
  signal cnt_start : unsigned(2 downto 0) := (others => '0');
  signal cnt_done  : unsigned(2 downto 0) := (others => '0');
  signal wr_tgl    : std_logic := '0';
  signal sec_d, ecd_d, busy_d2 : std_logic := '0';
begin
  process(clk)
  begin
    if rising_edge(clk) then
      sec_d  <= start_error_correction;
      ecd_d  <= error_correction_done;
      busy_d2<= alg_dbg(4);
      if start_error_correction = '1' and sec_d = '0' then cnt_start <= cnt_start + 1; end if;
      if error_correction_done  = '1' and ecd_d = '0' then cnt_done  <= cnt_done  + 1; end if;
      if alg_dbg(4) = '0' and busy_d2 = '1' then wr_tgl <= not wr_tgl; end if;
    end if;
  end process;
  scrub_diag(3 downto 1) <= std_logic_vector(cnt_start);
  scrub_diag(6 downto 4) <= std_logic_vector(cnt_done);
  scrub_diag(7)          <= wr_tgl;
end block;
-- live handshake visibility on the upper pcalc_dbg bits
pcalc_dbg(4 downto 0) <= pcalc_dbg_i(4 downto 0);
pcalc_dbg(5) <= start_error_correction;
pcalc_dbg(6) <= error_correction_done;
pcalc_dbg(7) <= sh_busy;
status_state <= diag(2 downto 0);
heartbeat    <= diag(4);

-- ---------------------------------------------------------------------------
-- Continuous-scan driver.
-- After golden-parity init completes (parity_initialized='1'), this FSM sweeps
-- the group frame addresses and repeatedly issues start_parity_calc so the
-- parity_calculator keeps reading groups via ICAP, producing a steady stream of
-- FRAME_ECC syndromes for the syndrome_handler. It only issues when the
-- syndrome_handler is idle (sh_busy='0'); while the handler is busy correcting,
-- the driver waits in SCAN_ISSUE and the handler drives the parity calculator
-- through the mux below.
-- ---------------------------------------------------------------------------
-- synthesis translate_off
ip_dbg: process(clk)
  variable lreq, lgr : std_logic_vector(icap_arb_channels_c-1 downto 0) := (others=>'0');
  variable lbusy, lstart : std_logic := '0';
begin
  if rising_edge(clk) then
    if icap_arb_request /= lreq or icap_arb_grant /= lgr then
      report "IPDBG req=" & integer'image(to_integer(unsigned(icap_arb_request)))
           & " grant=" & integer'image(to_integer(unsigned(icap_arb_grant)))
           & " sh_busy=" & std_logic'image(sh_busy);
      lreq := icap_arb_request; lgr := icap_arb_grant;
    end if;
    if scan_start='1' and lstart='0' then report "IPDBG scan_start pulse"; end if;
    lstart := scan_start;
    if sh_busy /= lbusy then
      report "IPDBG sh_busy -> " & std_logic'image(sh_busy); lbusy := sh_busy;
    end if;
  end if;
end process;
-- synthesis translate_on

-- 2026-09 instrumentation pulses ------------------------------------------
inst_pulse_p: process(clk)
  variable sv_d     : std_logic := '0';
  variable ecd_d    : std_logic := '0';
begin
  if rising_edge(clk) then
    -- A detection uses EXACTLY the handler's own sampling point: the error
    -- flag is valid one cycle after SYNDROMEVALID, which is why the handler
    -- tests (fecc_syndromevalid_d and fecc_eccerror). Sampling during the
    -- pulse itself - as two earlier attempts did - never sees the flag and
    -- counts nothing. SYNDROMEVALID is one cycle per frame, so sv_d is too,
    -- giving exactly one pulse per erroneous frame.
    if sv_d = '1' and fecc_eccerror_filt = '1' then
      detect_pulse_i <= '1';
    else
      detect_pulse_i <= '0';
    end if;
    -- five candidate conditions, counted in parallel
    if fecc_syndromevalid = '1' and sv_d = '0' and fecc_eccerror = '1' then
      diag_pulses(0) <= '1'; else diag_pulses(0) <= '0'; end if;
    if sv_d = '1' and fecc_eccerror = '1' then
      diag_pulses(1) <= '1'; else diag_pulses(1) <= '0'; end if;
    if fecc_syndromevalid = '1' and sv_d = '0' and fecc_eccerror_filt = '1' then
      diag_pulses(2) <= '1'; else diag_pulses(2) <= '0'; end if;
    if sv_d = '1' and fecc_eccerror_filt = '1' then
      diag_pulses(3) <= '1'; else diag_pulses(3) <= '0'; end if;
    if error_correction_done = '1' and ecd_d = '0' then
      diag_pulses(4) <= '1'; else diag_pulses(4) <= '0'; end if;
    sv_d := fecc_syndromevalid;
    -- a correction completes on the rising edge of error_correction_done
    if error_correction_done = '1' and ecd_d = '0' then
      correct_pulse <= '1';
    else
      correct_pulse <= '0';
    end if;
    ecd_d := error_correction_done;
  end if;
end process;

detect_pulse <= detect_pulse_i;

-- 2026 hardening: watchdog + self-reset ------------------------------------
core_reset <= reset or wd_rst or canary_relearn;   -- Rev. 1.19: + canary re-learn
preserve_init_i <= wd_rst and not canary_relearn;
attr_frame_o    <= attr_c;   -- Rev. 1.19c: the canary's copy (= attr_r)
attr_static_o   <= static_hit;   -- Rev. 1.19c
skip_group_o    <= skip_group;
-- 2026-09: ordered ICAP hand-off for test_freeze.
--
-- Withdrawing the requests on their own does not work: the arbiter re-selects
-- immediately, so the scrubber channel's stop line stops being muxed into the
-- controller and the controller is left mid-burst in READ_FRAMES_SEQUENCE_S.
-- It then runs forever on whatever frame address the new owner presents, and
-- the injector that was just granted hangs waiting for a port that never
-- returns to SYNCED_S.
--
-- The controller does have a clean abort: stop_command takes
-- READ_FRAMES_SEQUENCE_S -> STOP_SEQUENCE_S -> SYNCED_S. So the hand-off has
-- to happen in that order:
--   1. assert stop on the scrubber channels, keeping their requests up so the
--      stop actually reaches the controller
--   2. wait for the controller to go idle (busy = '0', i.e. parked in SYNCED_S)
--   3. only then drop the requests, letting the arbiter grant the injector a
--      port that is synced and quiet
-- This FSM lives on clk_free so it still sequences while the core clock is
-- gated for a mid-correction freeze.
freeze_handoff_p : process(clk_free)
begin
  if rising_edge(clk_free) then
    if reset = '1' then
      tf_stop         <= '0';
      tf_release      <= '0';
      tf_wait_cnt     <= (others => '0');
      handoff_timeout <= '0';
    elsif test_freeze = '1' then
      tf_stop <= '1';                       -- step 1: abort the burst
      if icap_busy = '0' then
        tf_release <= '1';                  -- step 2/3: port is parked, let go
      end if;
      -- stop_command only exits READ_FRAMES_SEQUENCE_S; a request that lands
      -- in SYNC_SEQUENCE_S / FAILED_SYNC_S never sees busy fall. Flag it
      -- instead of letting software inject into a port it does not own.
      if tf_release = '0' then
        if tf_wait_cnt(16) = '1' then
          handoff_timeout <= '1';
        else
          tf_wait_cnt <= tf_wait_cnt + 1;
        end if;
      end if;
    else
      tf_stop         <= '0';
      tf_release      <= '0';
      tf_wait_cnt     <= (others => '0');
      handoff_timeout <= '0';
    end if;
  end if;
end process;

-- review item 2: count golden re-inits. parity_initialized is a core-domain
-- signal; sampled on the core clock so a freeze cannot manufacture an edge.
init_drop_p : process(clk)
begin
  if rising_edge(clk) then
    if reset = '1' then
      init_d     <= '0';
      init_drops <= (others => '0');
    else
      init_d <= parity_initialized;
      if init_d = '1' and parity_initialized = '0' then
        init_drops <= init_drops + 1;
      end if;
    end if;
  end if;
end process;

test_dbg(0) <= '1' when (wd_fires mod 2) = 1 else '0';

core_live(2 downto 0)   <= std_logic_vector(to_unsigned(wd_fires mod 8, 3));
core_live(3)            <= skip_active;   -- Rev. 1.13: beyond-capacity skip in force
core_live(4)            <= sh_busy;
core_live(5)            <= alg_icap_req_i;
core_live(6)            <= icap_arb_grant(algorithm_channel_c);
core_live(7)            <= pcalc_icap_req_i;
core_live(8)            <= icap_arb_grant(par_calc_channel_c);
core_live(9)            <= icap_busy;
core_live(10)           <= parity_initialized;
core_live(11)           <= parity_poisoned;
core_live(13 downto 12) <= "00" when scan_state = SCAN_WAIT_INIT else
                           "01" when scan_state = SCAN_ISSUE else
                           "10" when scan_state = SCAN_RUN else "11";
core_live(24 downto 14) <= arb_dbg;
core_live(25)           <= icap_arb_request(fault_injection_channel_c);
core_live(26)           <= icap_arb_grant(fault_injection_channel_c);
core_live(31 downto 27) <= alg_dbg(4 downto 0);
test_dbg(2 downto 1) <= std_logic_vector(init_drops);
test_dbg(3) <= handoff_timeout;
test_dbg(4) <= tf_release;

-- sim_hang defaults '0' in synthesis: the gate folds away
icap_arb_request(par_calc_channel_c) <= ((pcalc_icap_req_i and not sim_hang) or sim_hang_grant)
                                        and not tf_release;
-- the correction path is gated too, otherwise an episode in flight keeps the port
icap_arb_request(algorithm_channel_c) <= alg_icap_req_i and not tf_release;
icap_arb_stop(par_calc_channel_c)    <= pcalc_icap_stop_i or tf_stop;
icap_arb_stop(algorithm_channel_c)   <= alg_icap_stop_i   or tf_stop;
-- ICAP_FREE now means "released AND parked", which is the condition the
-- injector actually needs, not merely "no request pending".
icap_free <= tf_release and not icap_busy;
icap_idle <= not icap_busy;

-- ---------------------------------------------------------------------------
-- Rev. 1.18 WATCHDOG. Design, coverage and the silicon history: WD_NOTES.md.
--
-- What Rev. 1.17 did and why it was weak on silicon (r117c/r117d): one process,
-- two counters, both HELD AT ZERO while any of enable = '0', test_freeze,
-- parity_calc_done = '1', injector request, injector grant was high. Each of
-- those is a LEVEL an upset can stick, and a stuck level silenced the watchdog
-- for ever. And when it did fire it fired for ever: a soft reset cannot repair
-- a flipped configuration bit.
--
-- PROGRESS is an EVENT now: a rising edge of parity_calc_done (a pass, scan or
-- compare, has just completed). A level proves nothing.
--
-- Three timers per replica; every one is cleared by progress and by a COMMANDED
-- pause (enable = '0'; test_freeze, which exists in TEST builds only - the
-- production wrapper ties it to '0', so there the ONLY unbounded hold-off is
-- enable = '0'):
--   scan  wd_timeout_cycles (2.68 s). Also held at zero while a correction
--         episode is in flight or the injector owns / asks for the port: the
--         scan-loop hang, nothing explains the silence.
--   ep    wd_ep_factor_c x timeout (10.7 s). NOT held by an episode (audit
--         D10: a hang that starts inside an episode keeps the handler busy).
--         Still held by the injector, so that a long injector session is
--         followed by a full allowance, not by an immediate fire.
--   abs   wd_abs_factor x timeout (21.5 s). Held by NOTHING but the commanded
--         pause. This is the bound on the injector hold-off and the absolute
--         limit in one: no completed pass for that long = fire.
-- Rev. 1.20 (silicon 2026-11-27, 0x40169C w78 b4 with the fabric canary on):
-- the canary's request, pending behind a hung par-calc grant, held scan and
-- ep; the arbiter handed the port over after ~16.8 s and the torn-down pass
-- ended with a pass-done edge, which cleared abs: first fire 38.3 s, and the
-- ~1.3 sweeps after each reset cleared the fire count, so it never escalated.
-- Now:
--   abs   cleared by a completed SWEEP (scan_wrap) only, no longer by a
--         pass-done edge (scan and ep still are);
--   inj   a fourth timer: one timeout (2.68 s) of CONTINUOUS injector
--         request/grant with no completed sweep = fire. Bounds the injector
--         hold-off itself (it was bounded by abs only, 21.5 s);
--   the consecutive-fire count is forgiven after wd_recover_sweeps_c (15)
--         completed sweeps since the end of the last soft reset (was: the
--         first sweep), in triplicated voted state like the count itself.
-- Rev. 1.20b (silicon 2026-11-28, r120_test, 0x401820 w82 b9 with the canary
-- on: first fire only at abs 21.3 s, no escalation in 60 s). The canary's
-- request, refused behind the hung par-calc grant, times out every 20 ms
-- (canary_op_timeout), drops for ~10 us and is raised again. Every drop
-- restarted the continuous inj timer, and every request cleared scan and ep.
-- Now:
--   inj   ACCUMULATES injector request/grant time; cleared only by a
--         completed sweep (and the soft reset / pause / disarm), not when the
--         request drops;
--   scan, ep  are PAUSED (not cleared) while the injector holds the port
--         (GRANT, wd_inj_g) and are not affected at all by a pending,
--         ungranted request: a request alone cannot stop a healthy scan for
--         more than one group hand-off, so the time is the scan's own stall.
--         First fire for the S5_04 stall: 2.68 s from the stall (scan timer),
--         independent of when the canary next asks (pausing on the request too
--         would give stall-to-request (<= 1 s) + 2.68 s).
-- No false fire: between two completed sweeps (3.4 ms) a healthy scan sees at
-- most one JTAG inject (~70 ms) or one canary operation (< 1 ms after its
-- grant): inj never comes near 2.68 s; scan and ep are cleared by the next
-- pass-done edge after the injector lets go.
-- Long limits are a base counter of one timeout plus a 4-bit count of
-- timeouts, so no product has to fit an integer (8 x 2**28 does not). Every
-- compare against a limit ends in a terminal-count REGISTER (timing).
--
-- The 2026-09-01 root cause stays fixed and must stay fixed: the watchdog once
-- fired while the JTAG-paced injector held the port (timeout 84 ms then), and
-- the golden re-init that followed RE-LEARNED THE INJECTED ERROR AS GOLDEN -
-- calc = golden XOR current = 0 for that subgroup for ever after (silicon:
-- ila_pass.csv; a build without the watchdog corrected 5/5 of the injections
-- that failed 5/5). Three things stand between this code and that defect:
-- the injector's grant still pauses scan and ep (Rev. 1.20b: pauses, no
-- longer clears); the bound on that hold-off is 2.68 s of accumulated
-- injector time per sweep (inj) against operations of tens of ms; and a soft reset no
-- longer re-initialises golden at all (preserve_init, below; bench section 1
-- "golden PRESERVED", section 9 (b)).
--
-- ESCALATION. Each fire is a 16-cycle soft reset (core_reset), golden kept.
-- wd_max_fires fires in a row with no completed SWEEP (scan_wrap) in between
-- - a pass or two after the reset is not a recovery, the hang may sit at one
-- column - and the next expiry issues no reset: it sets the sticky
-- wd_unrecoverable (wrapper pin SELF_FAULT, CAPFLAGS bit 14), corrections are
-- inhibited as for self_fault, the timers stop. Raw reset or self_fault_ack
-- clears it; the ack re-arms the watchdog from zero. While the ack is HELD
-- high the watchdog keeps firing without escalating (the Rev. 1.17 behaviour):
-- a stuck ack bit degrades, it does not silence.
--
-- SELF-PROTECTION (generic tmr_enable). The watchdog sits in the fabric it
-- guards; on r117c two of ten scan-stalling bits made it fire continuously.
-- Three complete replicas: own edge detector, own timers, own copy of the
-- small state (reset-hold counter, consecutive-fire count, unrecoverable and
-- reset flags) and own voters on what it takes from the other two. Only the
-- last voter of wd_rst / wd_unrecoverable and the raw inputs are single. The
-- timers are not voted bit by bit: all replicas clear on the same events, so a
-- flipped counter heals at the next completed pass (tens of us), and what is
-- voted is each replica's registered fire request.
-- NOT covered, by construction: an upset in the scan logic itself (reported,
-- not repaired - reprogramming is the PS supervisor's job), the final voters,
-- a stuck enable = '0' (scan_pause is a software register), and in TEST builds
-- a stuck test_freeze or a stopped core clock (FREEZE_CLK gates this process
-- too).
--
-- Rev. 1.19 BOOT ARMING. The scan only starts when the host sets CTRL b0
-- (icap_ready), but enable (= not scan_pause) is high from configuration, so
-- Rev. 1.18 counted from configuration: a host that took > 10.7 s to start the
-- scrubber found 3 fires and a latched wd_unrecoverable on a healthy device
-- (silicon, r118e: CTRL 0 for 12 s -> unrecoverable; 1 fire on 74/140 boots).
-- Now each replica holds ARMED, set by the first icap_ready = '1' after the raw
-- reset and cleared by the raw reset ONLY (not by the soft reset, not by the
-- ack, not by icap_ready falling). Until armed the timers are held at zero
-- exactly as in a commanded pause: disarmed time counts toward no fire and no
-- escalation. After arming nothing changes against Rev. 1.18:
--  * icap_ready (CTRL b0) falling or stuck low after arming does NOT disarm:
--    the scan stops, the timers run, the watchdog fires and escalates - such a
--    stall is caught exactly as before;
--  * enable = '0' (CTRL b5, scan_pause) stays a COMMANDED pause (timers held),
--    with the same NOT-covered note as above (a software register).
-- Upsets: ARMED is in the triplicated small state, each replica re-samples the
-- 2-of-3 vote every cycle (one flipped copy heals at the next clock) and ORs in
-- icap_ready, so even two copies flipped to 0 re-arm on the next cycle while
-- the scrubber is running: a single upset cannot disarm a running watchdog. An
-- upset 0 -> 1 before the first start is voted away; were it to win, the
-- result is the Rev. 1.18 boot behaviour (fail-safe: an alarm, not silence).
-- The only single point is the icap_ready input itself, which also starts the
-- scan: low = no scan to guard (before arming) or a caught stall (after).
-- ---------------------------------------------------------------------------
assert wd_timeout_cycles = 0 or wd_timeout_cycles >= 16
  report "scrubber_ip: wd_timeout_cycles must be 0 (watchdog off) or at least 16" severity failure;
-- Rev. 1.17 (audit D9), kept: a counter that cannot reach its limit is an
-- elaboration error, not a watchdog that silently cannot fire. Static.
assert wd_timeout_cycles = 0
       or (wd_w_c <= 31 and to_integer(to_unsigned(wd_timeout_cycles - 1, wd_w_c)) = wd_timeout_cycles - 1)
  report "scrubber_ip: the watchdog counters (" & integer'image(wd_w_c)
       & " bits) cannot reach wd_timeout_cycles = " & integer'image(wd_timeout_cycles)
       & " - the watchdog could never fire" severity failure;
assert wd_abs_factor >= 1 and wd_abs_factor <= 15 and wd_ep_factor_c <= 15
  report "scrubber_ip: wd_abs_factor must be 1..15 (4-bit count of timeouts)" severity failure;
assert wd_abs_factor >= wd_ep_factor_c
  report "scrubber_ip: wd_abs_factor < wd_ep_factor_c - the absolute limit comes before the episode limit"
  severity warning;
assert wd_max_fires >= 0 and wd_max_fires <= 14
  report "scrubber_ip: wd_max_fires must be 0..14 (4-bit consecutive-fire count)" severity failure;

-- sim_wd_fault(8)/(9) default '0' and are tied off in the wrapper: the gates fold away
parity_calc_done <= pcd_raw or sim_wd_fault(8);
wd_inj  <= '1' when icap_arb_request(fault_injection_channel_c) = '1'
                 or icap_arb_grant(fault_injection_channel_c)   = '1'
                 or sim_wd_fault(9) = '1' else '0';
-- Rev. 1.20b: the injector actually HOLDING the port (grant), as opposed to
-- merely asking for it. Only this pauses the scan and ep timers: a request
-- that is never granted does not stop a healthy scan (the arbiter hands the
-- port over at the next group boundary, microseconds), so time spent with a
-- pending request and no progress is the scan's own stall and counts.
wd_inj_g <= '1' when icap_arb_grant(fault_injection_channel_c) = '1'
                  or sim_wd_fault(9) = '1' else '0';
-- 2026-09-03: the algorithm hold-off is qualified with err_corr_busy
-- (alg_dbg(4)). A request or grant held while the algorithm is IDLE is not a
-- correction in progress - it is the hang the watchdog exists for.
wd_epis <= '1' when (icap_arb_request(algorithm_channel_c) = '1' and alg_dbg(4) = '1')
                 or (icap_arb_grant(algorithm_channel_c)   = '1' and alg_dbg(4) = '1')
                 or sh_busy = '1' else '0';

wd_rep_g : for r in 0 to 2 generate
  signal scan_cnt : unsigned(wd_w_c-1 downto 0) := (others => '0');
  signal ep_cnt   : unsigned(wd_w_c-1 downto 0) := (others => '0');
  signal abs_cnt  : unsigned(wd_w_c-1 downto 0) := (others => '0');
  signal ep_n     : wd_nib_t := (others => '0');
  signal abs_n    : wd_nib_t := (others => '0');
  signal scan_tc  : std_logic := '0';   -- terminal-count registers
  signal ep_btc   : std_logic := '0';
  signal abs_btc  : std_logic := '0';
  signal ep_tc    : std_logic := '0';
  signal abs_tc   : std_logic := '0';
  signal inj_cnt  : unsigned(wd_w_c-1 downto 0) := (others => '0');   -- Rev. 1.20
  signal inj_tc   : std_logic := '0';
  signal pcd_d    : std_logic := '0';
  -- this replica's own votes over the three copies
  signal v_hold   : wd_hold_t;
  signal v_consec : wd_nib_t;
  signal v_swc    : wd_nib_t;    -- Rev. 1.20
  signal v_unrec  : std_logic;
  signal v_rst    : std_logic;
  signal v_fire   : std_logic;
  signal v_armed  : std_logic;   -- Rev. 1.19
  attribute DONT_TOUCH of scan_cnt, ep_cnt, abs_cnt, ep_n, abs_n, scan_tc, ep_btc, abs_btc,
                          ep_tc, abs_tc, inj_cnt, inj_tc, pcd_d, v_hold, v_consec, v_swc,
                          v_unrec, v_rst, v_fire, v_armed : signal is "true";
begin
  wd_on_g : if r = 0 or tmr_enable generate
    v_hold   <= wd_maj(wd_hold_x(0),   wd_hold_x(1),   wd_hold_x(2));
    v_consec <= wd_maj(wd_consec_x(0), wd_consec_x(1), wd_consec_x(2));
    v_swc    <= wd_maj(wd_swc_x(0),    wd_swc_x(1),    wd_swc_x(2));
    v_unrec  <= wd_maj(wd_unrec_x(0),  wd_unrec_x(1),  wd_unrec_x(2));
    v_rst    <= wd_maj(wd_rst_x(0),    wd_rst_x(1),    wd_rst_x(2));
    v_fire   <= wd_maj(wd_fire_x(0),   wd_fire_x(1),   wd_fire_x(2));
    v_armed  <= wd_maj(wd_armed_x(0),  wd_armed_x(1),  wd_armed_x(2));

    wd_p : process(clk)   -- runs on the RAW reset, never on its own output
      variable prog     : std_logic;
      variable hold_n   : wd_hold_t;
      variable consec_n : wd_nib_t;
      variable swc_n    : wd_nib_t;    -- Rev. 1.20
      variable unrec_n  : std_logic;
      -- synthesis translate_off
      constant sim_wd_margin_c : integer := 20000;
      variable near_d : std_logic := '0';
      variable inj_near_d : std_logic := '0';
      -- synthesis translate_on
    begin
      if rising_edge(clk) then
        -- ---- timers --------------------------------------------------------
        pcd_d <= parity_calc_done;
        prog  := parity_calc_done and not pcd_d;      -- a pass has just completed
        -- (gated: a request is consumed by the reset or the escalation it
        -- caused, so an acknowledge arriving right behind wd_unrecoverable
        -- does not find it still standing - bench section 11 (e2))
        wd_fire_x(r) <= (scan_tc or ep_tc or abs_tc or inj_tc) and not v_unrec and not v_rst;
        if reset = '1' or wd_timeout_cycles = 0 or v_rst = '1' or v_unrec = '1'
           or enable = '0' or test_freeze = '1' or v_armed = '0' then
          -- raw reset / watchdog off / soft reset in progress / given up /
          -- commanded pause / Rev. 1.19: not yet started by the host
          -- (Rev. 1.20: PROGRESS is no longer a common clear - see each timer)
          scan_cnt <= (others => '0'); scan_tc <= '0';
          ep_cnt   <= (others => '0'); ep_btc  <= '0'; ep_n  <= (others => '0'); ep_tc  <= '0';
          abs_cnt  <= (others => '0'); abs_btc <= '0'; abs_n <= (others => '0'); abs_tc <= '0';
          inj_cnt  <= (others => '0'); inj_tc  <= '0';
        else
          -- abs: nothing holds it. Rev. 1.20: only a COMPLETED SWEEP clears it.
          -- A pass-done edge is no proof for it: tearing down a hung pass at an
          -- arbiter hand-off produces one (silicon 2026-11-27, 0x40169C w78 b4:
          -- fire at hand-off + 21.47 s = 38.3 s instead of 21.5 s).
          abs_btc <= '0';
          if scan_wrap = '1' then
            abs_cnt <= (others => '0'); abs_n <= (others => '0'); abs_tc <= '0';
          elsif abs_tc = '0' then
            if abs_btc = '1' then
              abs_cnt <= (others => '0');
              abs_n   <= abs_n + 1;
              if to_integer(abs_n) = wd_abs_factor - 1 then
                abs_tc <= '1';
              end if;
            else
              abs_cnt <= abs_cnt + 1;
              if to_integer(abs_cnt) = wd_timeout_cycles - 2 then
                abs_btc <= '1';
              end if;
            end if;
          end if;
          -- ep: progress clears it; an episode does not hold it. Rev. 1.20b:
          -- the injector holding the port PAUSES it (was: cleared by any
          -- request or grant - a request re-raised every 20 ms restarted it
          -- for ever, silicon 2026-11-28 S5_04); a pending, ungranted request
          -- neither clears nor pauses it.
          ep_btc <= '0';
          if prog = '1' then
            ep_cnt <= (others => '0'); ep_n <= (others => '0'); ep_tc <= '0';
          elsif wd_inj_g = '1' then
            ep_btc <= ep_btc;                        -- paused (keep a pending base terminal count)
          elsif ep_tc = '0' then
            if ep_btc = '1' then
              ep_cnt <= (others => '0');
              ep_n   <= ep_n + 1;
              if to_integer(ep_n) = wd_ep_factor_c - 1 then
                ep_tc <= '1';
              end if;
            else
              ep_cnt <= ep_cnt + 1;
              if to_integer(ep_cnt) = wd_timeout_cycles - 2 then
                ep_btc <= '1';
              end if;
            end if;
          end if;
          -- scan: progress clears it; an episode (bounded by ep) holds it.
          -- Rev. 1.20b: the injector holding the port (bounded by inj) PAUSES
          -- it instead of clearing it; a pending, ungranted request does
          -- neither (silicon 2026-11-28 S5_04: the canary's request, refused
          -- behind a hung par-calc grant and re-raised every 20 ms, cleared
          -- this timer for ever - first fire only at abs, 21.3 s).
          if wd_epis = '1' or prog = '1' then
            scan_cnt <= (others => '0'); scan_tc <= '0';
          elsif wd_inj_g = '1' then
            null;                                    -- paused
          elsif scan_tc = '0' then
            scan_cnt <= scan_cnt + 1;
            if to_integer(scan_cnt) = wd_timeout_cycles - 1 then
              scan_tc <= '1';
            end if;
          end if;
          -- inj (Rev. 1.20): the injector hold-off itself is bounded. One
          -- timeout (2.68 s) of injector request/grant with no completed sweep
          -- = fire. Not cleared by a pass-done edge (the hand-off of a hung
          -- pass). Silicon 2026-11-27: the fabric canary's request, pending
          -- behind a hung par-calc grant, held scan and ep for 16.8 s and the
          -- hung pass ended at the hand-off.
          -- Rev. 1.20b: ACCUMULATED, not continuous: cleared only by a
          -- completed sweep (and, above, by the soft reset / pause / disarm),
          -- NOT when the request drops. Silicon 2026-11-28 S5_04: the canary's
          -- refused request times out every 20 ms (canary_op_timeout), drops
          -- for ~10 us and is raised again; the continuous timer restarted each
          -- time and never fired. Legitimate sessions between two completed
          -- sweeps (3.4 ms): one JTAG inject (~70 ms) or one canary operation
          -- (< 1 ms after its grant, ~1/s) - far below 2.68 s.
          if scan_wrap = '1' then
            inj_cnt <= (others => '0'); inj_tc <= '0';
          elsif wd_inj = '1' and inj_tc = '0' then
            inj_cnt <= inj_cnt + 1;
            if to_integer(inj_cnt) = wd_timeout_cycles - 1 then
              inj_tc <= '1';
            end if;
          end if;
        end if;
        -- ---- this replica's copy of the small state --------------------------
        if reset = '1' or wd_timeout_cycles = 0 then
          wd_hold_x(r)   <= (others => '0');
          wd_consec_x(r) <= (others => '0');
          wd_swc_x(r)    <= (others => '0');         -- Rev. 1.20
          wd_unrec_x(r)  <= '0';
          wd_rst_x(r)    <= '0';
          wd_armed_x(r)  <= '0';                     -- Rev. 1.19: raw reset only
        else
          wd_armed_x(r)  <= v_armed or icap_ready;   -- Rev. 1.19: re-sampled vote, set by the first start
          -- re-sample the vote: a flipped copy heals
          hold_n := v_hold; consec_n := v_consec; unrec_n := v_unrec; swc_n := v_swc;
          -- Rev. 1.20: a recovery is SUSTAINED scanning - wd_recover_sweeps_c
          -- completed sweeps since the end of the last soft reset - not the
          -- first sweep (silicon 2026-11-27, 0x40169C: ~1.3 sweeps after every
          -- reset, then the same hang; the count went back to 0 after each fire
          -- and wd_unrecoverable could never be raised). Evaluated BEFORE the
          -- fire logic, so a fire after a long healthy run counts as the first.
          if to_integer(v_swc) >= wd_recover_sweeps_c then
            consec_n := (others => '0');
          end if;
          if v_hold /= 0 then
            hold_n := v_hold - 1;                    -- soft reset in progress
            swc_n  := (others => '0');               -- sweeps are counted from its end
          elsif v_fire = '1' and v_unrec = '0' then
            if wd_max_fires /= 0 and to_integer(consec_n) >= wd_max_fires then
              unrec_n := '1';                        -- resets do not help: stop, report
            else
              hold_n := to_unsigned(wd_hold_len_c, 5);
              swc_n  := (others => '0');
              if wd_max_fires /= 0 then
                consec_n := consec_n + 1;
              end if;
            end if;
          elsif scan_wrap = '1' and to_integer(v_swc) < wd_recover_sweeps_c then
            swc_n := v_swc + 1;                      -- one more completed sweep (saturating)
          end if;
          if self_fault_ack = '1' then
            consec_n := (others => '0');             -- acknowledged: re-armed from zero
            unrec_n  := '0';
          end if;
          wd_hold_x(r)   <= hold_n;
          wd_consec_x(r) <= consec_n;
          wd_swc_x(r)    <= swc_n;
          wd_unrec_x(r)  <= unrec_n;
          if hold_n /= 0 then wd_rst_x(r) <= '1'; else wd_rst_x(r) <= '0'; end if;
        end if;
        -- synthesis translate_off
        -- simulation-only shortcut to the far end of the timers (sim_wd_near):
        -- scan 20000 cycles short of its limit, ep twice, abs five times that
        -- (Rev. 1.20: was three times; abs is now cleared by a completed SWEEP
        -- only, and the bench needs room for one sweep plus a correction after
        -- an injector session that outlasts the scan and ep preloads), so that
        -- each hang is still caught by the timer that catches it in real
        -- time. Any hold-off clears them again on the next cycle. The inj
        -- timer is NOT preloaded here (sim_wd_inj_near does that).
        if sim_wd_near = '1' and near_d = '0' and reset = '0' and v_hold = 0
           and wd_timeout_cycles > 5 * sim_wd_margin_c then
          scan_cnt <= to_unsigned(wd_timeout_cycles - sim_wd_margin_c, wd_w_c);     scan_tc <= '0';
          ep_cnt   <= to_unsigned(wd_timeout_cycles - 2 * sim_wd_margin_c, wd_w_c); ep_btc  <= '0';
          ep_n     <= to_unsigned(wd_ep_factor_c - 1, 4);                           ep_tc   <= '0';
          abs_cnt  <= to_unsigned(wd_timeout_cycles - 5 * sim_wd_margin_c, wd_w_c); abs_btc <= '0';
          abs_n    <= to_unsigned(wd_abs_factor - 1, 4);                            abs_tc  <= '0';
          if r = 0 then
            report "IPDBG sim_wd_near: watchdog timers preloaded " & integer'image(sim_wd_margin_c)
                 & " (scan) / " & integer'image(2 * sim_wd_margin_c) & " (episode) / "
                 & integer'image(5 * sim_wd_margin_c) & " (absolute) cycles short of 1 / "
                 & integer'image(wd_ep_factor_c) & " / " & integer'image(wd_abs_factor)
                 & " x " & integer'image(wd_timeout_cycles);
          end if;
        end if;
        near_d := sim_wd_near;
        if sim_wd_inj_near = '1' and inj_near_d = '0' and reset = '0' and v_hold = 0
           and wd_timeout_cycles > 5 * sim_wd_margin_c then
          inj_cnt <= to_unsigned(wd_timeout_cycles - sim_wd_margin_c, wd_w_c); inj_tc <= '0';
          if r = 0 then
            report "IPDBG sim_wd_inj_near: injector hold-off timer preloaded " & integer'image(sim_wd_margin_c)
                 & " cycles short of " & integer'image(wd_timeout_cycles);
          end if;
        end if;
        inj_near_d := sim_wd_inj_near;
        -- fault hooks (sim_wd_fault): this replica only
        if to_integer(unsigned(sim_wd_fault(1 downto 0))) = r then
          if sim_wd_fault(2) = '1' then wd_fire_x(r)   <= '1'; end if;
          if sim_wd_fault(3) = '1' then wd_fire_x(r)   <= '0'; end if;
          if sim_wd_fault(4) = '1' then wd_hold_x(r)   <= to_unsigned(wd_hold_len_c, 5); end if;
          if sim_wd_fault(5) = '1' then wd_consec_x(r) <= (others => '1'); end if;
          if sim_wd_fault(6) = '1' then wd_unrec_x(r)  <= '1'; end if;
          if sim_wd_fault(7) = '1' then wd_rst_x(r)    <= '1'; end if;
        end if;
        -- synthesis translate_on
      end if;
    end process;
  end generate;
  -- tmr_enable = false (hardness A/B): one replica, the voters see three copies of it
  wd_off_g : if r /= 0 and not tmr_enable generate
    wd_hold_x(r)   <= wd_hold_x(0);
    wd_consec_x(r) <= wd_consec_x(0);
    wd_swc_x(r)    <= wd_swc_x(0);
    wd_unrec_x(r)  <= wd_unrec_x(0);
    wd_rst_x(r)    <= wd_rst_x(0);
    wd_fire_x(r)   <= wd_fire_x(0);
    wd_armed_x(r)  <= wd_armed_x(0);
  end generate;
end generate;

-- the two single voters
wd_rst   <= wd_maj(wd_rst_x(0),   wd_rst_x(1),   wd_rst_x(2));
wd_unrec <= wd_maj(wd_unrec_x(0), wd_unrec_x(1), wd_unrec_x(2));
wd_unrecoverable <= wd_unrec;
wd_dbg(3 downto 0) <= std_logic_vector(wd_maj(wd_consec_x(0), wd_consec_x(1), wd_consec_x(2)));
wd_dbg(6 downto 4) <= wd_fire_x;
wd_dbg(7)          <= wd_rst;
wd_dbg(8)          <= wd_pass_tgl;

-- observation: fire count (no reset at all, as before: software and the bench
-- take differences), the registered inhibit, the heartbeat
wd_obs_p : process(clk)
begin
  if rising_edge(clk) then
    wd_rst_d   <= wd_rst;
    wd_unrec_d <= wd_unrec;
    wd_inhibit <= wd_unrec;
    wd_pcd_d   <= parity_calc_done;
    if parity_calc_done = '1' and wd_pcd_d = '0' then
      wd_pass_tgl <= not wd_pass_tgl;      -- bench observation (wd_dbg(8)); open in the wrapper
    end if;
    if wd_rst = '1' and wd_rst_d = '0' then
      -- explicit wrap (Rev. 1.17: was a range error in simulation at the 256th fire)
      wd_fires <= (wd_fires + 1) mod 256;
      -- synthesis translate_off
      report "IPDBG WATCHDOG fired (scan/episode/absolute timer of replica 0,1,2: "
           & std_logic'image(wd_fire_x(0)) & std_logic'image(wd_fire_x(1)) & std_logic'image(wd_fire_x(2))
           & ") - soft reset";
      -- synthesis translate_on
    end if;
    -- synthesis translate_off
    if wd_unrec = '1' and wd_unrec_d = '0' then
      report "IPDBG WATCHDOG UNRECOVERABLE: " & integer'image(wd_max_fires)
           & " consecutive fires without a completed sweep - no further soft resets, corrections inhibited";
    end if;
    -- synthesis translate_on
    -- Rev. 1.18 reset scope: the injector's request is a software register in
    -- the AXI slave, which the soft reset does not (and must not) reach. A
    -- request left standing - host gone, bit flipped - wins the arbiter again
    -- after every soft reset and the scrubber never gets the port back. So a
    -- request that is up when the watchdog fires is revoked: masked at the
    -- arbiter until the injector withdraws it. Every legitimate use writes the
    -- request low before raising it (lib.tcl inject), so nothing changes for
    -- an injector that is alive; and no fire can come while a request is
    -- younger than the absolute limit unless the scrubber itself hangs.
    if reset = '1' or inject_request = '0' then
      inj_revoke <= '0';
    elsif wd_rst = '1' and wd_rst_d = '0' then
      inj_revoke <= '1';
    end if;
    if reset = '1' then
      pass_cnt <= (others => '0');
    elsif scan_wrap = '1' then
      pass_cnt <= pass_cnt + 1;            -- one completed sweep
    end if;
  end if;
end process;
pass_count <= std_logic_vector(pass_cnt);

scan_driver_proc: process(clk)
  variable nxt : unsigned(frame_addr_width-1 downto 0);
begin
  if rising_edge(clk) then
    scan_wrap <= '0';
    if core_reset = '1' then
      scan_state      <= SCAN_WAIT_INIT;
      scan_start      <= '0';
      scan_accepted   <= '0';
      scan_group_addr <= start_frame_addr;
    elsif test_freeze = '1' then
      scan_state      <= SCAN_WAIT_INIT;   -- 2026-09: park while frozen
      scan_start      <= '0';
      scan_accepted   <= '0';
    elsif parity_initialized = '0' and scan_state /= SCAN_WAIT_INIT then
      -- 2026 hardening: a golden-parity error mid-flight drops `initialized`
      -- (full golden re-init). Park the scan until the rebuild completes,
      -- exactly like the boot sequence.
      scan_state      <= SCAN_WAIT_INIT;
      scan_start      <= '0';
      scan_accepted   <= '0';
    else
      case scan_state is
        when SCAN_WAIT_INIT =>
          scan_start <= '0';
          if parity_initialized = '1' then
            scan_group_addr <= start_frame_addr;
            scan_state      <= SCAN_ISSUE;
          end if;
        when SCAN_ISSUE =>
          -- 2026 rework: wait for any straggling parity_calc_done pulse to
          -- clear (the calculator pulses done both at the pass-exit condition
          -- and again at desync), then request. scan_start is then HELD as a
          -- level through the whole pass - the handler's proven pattern -
          -- so the calculator cannot miss it while finishing a previous op.
          scan_start <= '0';
          if parity_calc_done = '0' and sh_busy = '0' and enable = '1' then
            scan_state <= SCAN_RUN;
          end if;
        when SCAN_RUN =>
          -- phase A: hold start until the calculator ACCEPTS the pass (its
          -- arbiter request rises); a straggling done pulse from the previous
          -- pass's desync is ignored here. Phase B: wait for OUR pass's done.
          if scan_accepted = '0' then
            scan_start <= '1';
            if icap_arb_request(par_calc_channel_c) = '1' then
              scan_accepted <= '1';
              scan_start    <= '0';
            end if;
            if sh_busy = '1' then           -- handler took over: yield
              scan_start <= '0';
              scan_state <= SCAN_ISSUE;
            end if;
          else
            scan_start <= '0';
            if parity_calc_done = '1' then
              scan_accepted <= '0';
              scan_state <= SCAN_ADVANCE;
            elsif sh_busy = '1' then
              scan_accepted <= '0';
              scan_state <= SCAN_ISSUE;
            end if;
          end if;
        when SCAN_ADVANCE =>
          -- advance to the next group, wrapping back to the start address.
          -- FAR-aware group step: the column (major) field is bits [16:7], so one
          -- group/column is a stride of 2^7 = 128; minor bits [6:0] stay 0.
          -- The wrap test is applied to the *stepped* address: testing the current
          -- address allowed one pass on an out-of-range group per sweep (2026 TB finding).
          --
          -- 2026-09-03: the step is now GEOMETRY-AWARE. A plain +128 walk from
          -- 0x000900 to 0x401BA9 passes through column indices 56..1023 and row
          -- indices 1..31 of the top half before it ever reaches 0x400000 -
          -- about 2.1 million addresses that do not exist on this part, each
          -- costing a 64-frame readback. Measured on silicon: a given frame was
          -- revisited every 2.127 s, while the 3251 real frames need 3.3 ms.
          -- Detection latency was therefore ~600x worse than designed, and the
          -- ICAP was busy reading nothing 99.8% of the time (the root of the
          -- injector starvation in FINDINGS section 8). When the column field
          -- overflows the device, jump straight to the other half.
          nxt := unsigned(scan_group_addr) + to_unsigned(128, frame_addr_width);
          if nxt > unsigned(end_frame_addr) then
            nxt := unsigned(start_frame_addr);
          elsif to_integer(nxt(16 downto 7)) > cols_per_row - 1 then
            if nxt(22) = '0' then
              nxt := (others => '0');
              nxt(22) := '1';                       -- bottom half, column 0
            else
              nxt := unsigned(start_frame_addr);    -- wrap
            end if;
          end if;
          scan_group_addr <= std_logic_vector(nxt);
          if nxt = unsigned(start_frame_addr) then
            scan_wrap <= '1';                       -- Rev. 1.16: pass boundary
          end if;
          scan_state <= SCAN_ISSUE;
        when others =>
          scan_state <= SCAN_WAIT_INIT;
      end case;
    end if;
  end if;
end process scan_driver_proc;

-- Mux feeding the parity_calculator: the syndrome_handler wins whenever it is
-- busy (correcting); otherwise the scan driver drives continuous scans.
start_parity_calc <= '0' when sim_hang_grant = '1' else   -- Rev. 1.20b sim hook (folds away)
                     sh_start_parity_calc when sh_busy = '1' else scan_start;
group_frame_addr  <= sh_group_frame_addr  when sh_busy = '1' else scan_group_addr;

-- Rev. 1.17 (audit D7) / Rev. 1.17b: where the scan range really ends.
-- end_frame_addr is 0x401BA9 on silicon, and that IS the last frame of the
-- range: bottom column 55 has 42 frames (minors 0..41). The pre-1.17
-- calculator ended every pass over that column - and the init sweep - when the
-- FAR output (which leads the streamed frame by one) showed end_frame_addr,
-- i.e. after frame 0x401BA8, so 0x401BA9 was never read (silicon, 2026-11-24:
-- an upset planted there on night_test is never detected). Rev. 1.17 took the
-- geometry table's 43 for a 43rd frame and waited for FAR 0x401BAA: the device
-- never shows it (after 0x401BA9 come two pad frames and FAR 0x800000) and the
-- init sweep never ended.
-- Rev. 1.17b: nothing is terminated by a FAR value any more.
--   * scan and compare passes: pass_frames = the REAL frames of the column
--     (table corrected to 42), read ends on operation completion;
--   * init (golden) sweep: init_frames = every frame streamed from
--     start_frame_addr to end_frame_addr inclusive, row pad frames included
--     (3250 on the device), same exit;
--   * handler: flushes on the pass's completion (its FAR compare is tied off);
--   * golden sweep, bounded pass, calculator and handler therefore all cover
--     exactly the frames of the table - the same set.
-- end_frame_addr keeps its other use, the scan driver's wrap test.
g_init_ports: if init_sweep_frames = 0 generate
init_frames_p: process(start_frame_addr, end_frame_addr)
  variable n : natural;
begin
  n := sweep_frames(start_frame_addr, end_frame_addr, top_col_minors, bot_col_minors);
  init_frames <= std_logic_vector(to_unsigned(n, 20));
  -- synthesis translate_off
  report "IPDBG scan range: " & integer'image(to_integer(unsigned(start_frame_addr))) & " .. "
       & integer'image(to_integer(unsigned(end_frame_addr))) & " (last frame, inclusive): init sweep of "
       & integer'image(n) & " frames incl. row pad frames";
  -- synthesis translate_on
end process;
end generate;
g_init_const: if init_sweep_frames /= 0 generate
  init_frames <= std_logic_vector(to_unsigned(init_sweep_frames, 20));
  -- synthesis translate_off
  chk_p: process(start_frame_addr, end_frame_addr)
  begin
    assert init_sweep_frames = sweep_frames(start_frame_addr, end_frame_addr, top_col_minors, bot_col_minors)
      report "scrubber_ip: init_sweep_frames (" & integer'image(init_sweep_frames)
           & ") is not sweep_frames(start_frame_addr, end_frame_addr)" severity failure;
    report "IPDBG scan range: " & integer'image(to_integer(unsigned(start_frame_addr))) & " .. "
         & integer'image(to_integer(unsigned(end_frame_addr))) & " (last frame, inclusive): init sweep of "
         & integer'image(init_sweep_frames) & " frames incl. row pad frames (elaboration constant)";
  end process;
  -- synthesis translate_on
end generate;

-- 2026: bounded passes - exact frame count for the addressed column from the
-- measured geometry (0 would mean legacy unbounded; every in-range column has
-- a nonzero count, out-of-range resolves to 0 and the driver never goes there).
pass_frames_p: process(group_frame_addr)
  variable c : integer;
  variable m : natural;
begin
  c := to_integer(unsigned(group_frame_addr(16 downto 7)));
  if c > 55 then
    m := 0;
  elsif group_frame_addr(22) = '0' then
    m := top_col_minors(c);
  else
    m := bot_col_minors(c);
  end if;
  pass_frames <= std_logic_vector(to_unsigned(m, 20));
end process;

end top;
