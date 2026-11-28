----------------------------------------------------------------------------------
-- Company:
-- Engineer: J. Vrachnis
--
-- Create Date: 03/08/2021 02:12:14 PM
-- Design Name:
-- Module Name: scrubber_wrapper - Behavioral
-- Project Name:
-- Target Devices:
-- Tool Versions:
-- Description:
--
-- Dependencies:
--
-- Revision:
-- Revision 0.01 - File Created
-- Rev. 1.17 (2026-11-24, integration): watchdog range fix (D9/D10), parity
--   calculator start/end-frame fixes (D1/D7), no-progress mark-and-skip (D8),
--   handler re-count + syndrome-consistency veto + check-bit decode + frame-
--   buffer flush (D2-D4), hit-storm self-fault (Rev. 1.16). New here: the
--   correction-guard status word (corr_guard_dbg -> AXI 0x14 bits 13:4) and
--   sim_wd_near tied to '0'.
-- Rev. 1.18 (watchdog hardening, WD_NOTES.md): SELF_FAULT is now the OR of the
--   hit-storm self-fault and the watchdog's wd_unrecoverable (each keeps its
--   own CAPFLAGS bit: 3 and 14); new pin HEARTBEAT (toggles once per completed
--   scan sweep) for a PS-side supervisor; CAPFLAGS 18:15 = sweep count mod 16.
--   sim_wd_fault tied to zero.
-- Rev. 1.20 (campaign/2026-11-27_rev120): watchdog blind-spot fix inside
--   scrubber_ip (abs cleared by a completed sweep only, injector hold-off
--   bounded to one timeout, fire count forgiven after 15 sweeps); new generic
--   HIT_STORM_TEST_LIMIT_G (default 16) selected by CTRL bit 18 in TEST builds
--   only. No new pins. sim_wd_inj_near left at its default ('0').
-- Additional Comments:
--
----------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use work.scrubber_ip_pkg.all;
use work.device_geometry_pkg.all;   -- Rev. 1.17d: sweep_frames
use work.log2_pkg.all;
Library UNISIM;
use UNISIM.vcomponents.all;

-- Rev. 1.19 (canary, CANARY_NOTES.md): SELF_FAULT is also raised by the
--   in-fabric canary (scrubber_canary inside the AXI slave: a known bit is
--   planted through the injector, the scrubber must correct it, the result
--   is read back). New generics CANARY_*; status on the canary pages at 0x1C
--   (CTRL bit 17), enable CTRL bit 15, target load CTRL bit 16.
entity scrubber_wrapper is
  generic (
  -- Width of S_AXI data bus
		C_S_AXI_DATA_WIDTH	: integer	:= 32;
		-- Width of S_AXI address bus
		C_S_AXI_ADDR_WIDTH	: integer	:= 5;
		-- 2026-09-03: test instrumentation (HOLD_CORRECTION, TEST_FREEZE, the
		-- BUFGCE-gated core clock). false = production build: one clock domain,
		-- no BUFGCE, the three control bits tied off so synthesis prunes them.
		TEST_MODE_G		: boolean	:= true;
		-- 2026-09-03 hardness A/B: false disables the golden-store byte-parity check
		GOLDEN_PARITY_G		: boolean	:= true;
		-- Rev. 1.16 hit-storm self-check: writing correction episodes without a
		-- clean scan pass before SELF_FAULT (see scrubber_ip.hit_storm_p).
		-- 0 disables the check.
		HIT_STORM_LIMIT_G	: integer	:= hit_storm_limit_c;
		-- Rev. 1.20: lower hit-storm limit selected at run time by CTRL bit 18,
		-- TEST builds only (TEST_MODE_G false ties the select to '0': production
		-- always counts to HIT_STORM_LIMIT_G). 0 = no test limit.
		HIT_STORM_TEST_LIMIT_G	: integer	:= 16;
		-- Rev. 1.19 canary (CANARY_NOTES.md): a known configuration bit is
		-- flipped once per CANARY_PERIOD_G cycles and must be detected and
		-- corrected; CANARY_MAX_MISS_G consecutive misses, or no verdict for
		-- CANARY_DEAD_G cycles, raise SELF_FAULT. CANARY_PERIOD_G = 0: absent.
		-- The target is build-specific (vivado/canary_pick.py on the build's
		-- .ebd/.msk/.ll): leave CANARY_ENABLE_G false and program target and
		-- enable over AXI, or set the three target generics and the enable
		-- for a build whose placement is fixed.
		CANARY_PERIOD_G		: natural	:= 100000000;
		CANARY_TIMEOUT_G	: natural	:= 10000000;
		CANARY_MAX_MISS_G	: natural	:= 2;
		CANARY_DEAD_G		: natural	:= 800000000;
		CANARY_ENABLE_G		: boolean	:= false;
		CANARY_FAR_G		: std_logic_vector(25 downto 0) := (others => '0');
		CANARY_WORD_G		: natural	:= 0;
		CANARY_BIT_G		: natural	:= 0
	);
  Port (
		-- Rev. 1.16: sticky scrubber self-fault (hit storm), level, active high.
		-- For a PS interrupt (IRQ_F2P) or an external supervisor; also readable
		-- at 0x14 bit 3 and acknowledged with CTRL bit 14.
		SELF_FAULT	: out std_logic;
		-- Rev. 1.18: SELF_FAULT also rises when the watchdog gives up
		-- (wd_unrecoverable, 0x14 bit 14). HEARTBEAT toggles once per completed
		-- scan sweep (3.3 ms on this device, so ~150 Hz while healthy) and
		-- stands still in any stall and while the scan is paused. It is a plain
		-- register output on the core clock: a supervisor should check the
		-- RATE (edges per window, both too few and too many), not a level.
		HEARTBEAT	: out std_logic;
        -- Global Clock Signal
		S_AXI_ACLK	: in std_logic;
		-- Global Reset Signal. This Signal is Active LOW
		S_AXI_ARESETN	: in std_logic;
		-- Write address (issued by master, acceped by Slave)
		S_AXI_AWADDR	: in std_logic_vector(C_S_AXI_ADDR_WIDTH-1 downto 0);
		-- Write channel Protection type. This signal indicates the
    		-- privilege and security level of the transaction, and whether
    		-- the transaction is a data access or an instruction access.
		S_AXI_AWPROT	: in std_logic_vector(2 downto 0);
		-- Write address valid. This signal indicates that the master signaling
    		-- valid write address and control information.
		S_AXI_AWVALID	: in std_logic;
		-- Write address ready. This signal indicates that the slave is ready
    		-- to accept an address and associated control signals.
		S_AXI_AWREADY	: out std_logic;
		-- Write data (issued by master, acceped by Slave)
		S_AXI_WDATA	    : in std_logic_vector(C_S_AXI_DATA_WIDTH-1 downto 0);
		-- Write strobes. This signal indicates which byte lanes hold
    		-- valid data. There is one write strobe bit for each eight
    		-- bits of the write data bus.
		S_AXI_WSTRB	    : in std_logic_vector((C_S_AXI_DATA_WIDTH/8)-1 downto 0);
		-- Write valid. This signal indicates that valid write
    		-- data and strobes are available.
		S_AXI_WVALID	: in std_logic;
		-- Write ready. This signal indicates that the slave
    		-- can accept the write data.
		S_AXI_WREADY	: out std_logic;
		-- Write response. This signal indicates the status
    		-- of the write transaction.
		S_AXI_BRESP	    : out std_logic_vector(1 downto 0);
		-- Write response valid. This signal indicates that the channel
    		-- is signaling a valid write response.
		S_AXI_BVALID	: out std_logic;
		-- Response ready. This signal indicates that the master
    		-- can accept a write response.
		S_AXI_BREADY	: in std_logic;
		-- Read address (issued by master, acceped by Slave)
		S_AXI_ARADDR	: in std_logic_vector(C_S_AXI_ADDR_WIDTH-1 downto 0);
		-- Protection type. This signal indicates the privilege
    		-- and security level of the transaction, and whether the
    		-- transaction is a data access or an instruction access.
		S_AXI_ARPROT	: in std_logic_vector(2 downto 0);
		-- Read address valid. This signal indicates that the channel
    		-- is signaling valid read address and control information.
		S_AXI_ARVALID	: in std_logic;
		-- Read address ready. This signal indicates that the slave is
    		-- ready to accept an address and associated control signals.
		S_AXI_ARREADY	: out std_logic;
		-- Read data (issued by slave)
		S_AXI_RDATA	: out std_logic_vector(C_S_AXI_DATA_WIDTH-1 downto 0);
		-- Read response. This signal indicates the status of the
    		-- read transfer.
		S_AXI_RRESP	: out std_logic_vector(1 downto 0);
		-- Read valid. This signal indicates that the channel is
    		-- signaling the required read data.
		S_AXI_RVALID	: out std_logic;
		-- Read ready. This signal indicates that the master can
    		-- accept the read data and response information.
		S_AXI_RREADY	: in std_logic
	);
end scrubber_wrapper;

architecture Behavioral of scrubber_wrapper is
signal reset                       : std_logic;
-- Reset-paradox diagnostic word (observation only)
signal rst_dbg                     : std_logic_vector(4 downto 0);
-- ICAP primitive Interface
signal icap_csn                     : std_logic;
signal icap_rd_wrn                  : std_logic;
signal icap_wrdata                  : std_logic_vector(bits_per_word_c-1 downto 0);
signal icap_rddata                  : std_logic_vector(bits_per_word_c-1 downto 0);
signal icap_ready                   : std_logic;
signal icap_clk                     : std_logic;
     -- FRAME ECC primitive Interface
signal fecc_syndromevalid           : std_logic;
signal fecc_eccerror                : std_logic;
signal fecc_syndrome                : std_logic_vector(log2(words_per_frame_c)+log2(bits_per_word_c) downto 0);
signal fecc_crcerror                : std_logic;
signal fecc_far                     : std_logic_vector(frame_addr_width_c-1 downto 0);
signal fecc_synword                 : std_logic_vector(log2(words_per_frame_c)-1 downto 0);
signal fecc_synbit                  : std_logic_vector(log2(bits_per_word_c)-1 downto 0);
signal fecc_eccerrorsingle          : std_logic;
-- Fault Injection Interface
signal inject_request               :   std_logic;
signal     inject_grant                 :  std_logic;
signal     inject_start                 :   std_logic;
signal     inject_stop                  :   std_logic;
signal     inject_write_command         :   std_logic;
signal     inject_register_access       :   std_logic;
signal     inject_desync                :   std_logic;
signal     inject_busy                  :  std_logic;
signal     inject_synced                :  std_logic;
signal     inject_data_in_fetch         :  std_logic;
signal     inject_data_out_valid        :  std_logic;
signal     inject_frame_addr            :   std_logic_vector(frame_addr_width_c-1 downto 0);
signal     inject_num_of_frames         :   std_logic_vector(19 downto 0);
signal     inject_cur_frame_index       :  std_logic_vector(19 downto 0);
signal     inject_cur_word_index        :  std_logic_vector(log2(words_per_frame_c)-1 downto 0);
signal     inject_data_in               :   std_logic_vector(bits_per_word_c-1 downto 0);
signal     inject_data_out              :  std_logic_vector(bits_per_word_c-1 downto 0);
-- Scrubber diagnostic status word (observation only)
signal     scrub_diag                    :  std_logic_vector(7 downto 0);
-- Parity-calculator FSM diagnostic word (observation only)
signal     scrub_pcalc_dbg               :  std_logic_vector(7 downto 0);
-- Runtime scan pause from AXI slv_reg3(5): 1 = pause continuous scan (test isolation)
signal     scan_pause                    :  std_logic;
signal     hold_corr                     :  std_logic;   -- 2026-09 test freeze (slv_reg3(6))
signal     hold_corr_g                   :  std_logic;   -- gated by TEST_MODE_G
signal     test_freeze_g                 :  std_logic;
signal     hs_test_sel                   :  std_logic;   -- Rev. 1.20: CTRL bit 18
signal     hs_test_sel_g                 :  std_logic;   -- gated by TEST_MODE_G
signal     detect_pulse                  :  std_logic;   -- 2026-09 instrumentation
signal     correct_pulse                 :  std_logic;
signal     diag_pulses                   :  std_logic_vector(4 downto 0);
signal     test_freeze                   :  std_logic;
signal     icap_free                     :  std_logic;
-- 2026-09 clock freeze: scrubber_ip runs on a gated version of the AXI clock so
-- its state can be stopped exactly where it stands. The AXI interface itself
-- stays on the ungated clock and remains accessible while the core is frozen.
signal     freeze_clk                    :  std_logic;
signal     scrub_clk                     :  std_logic;
signal     icap_idle                     :  std_logic;
signal     test_dbg                      :  std_logic_vector(4 downto 0);
signal     core_live                     :  std_logic_vector(31 downto 0);
signal     self_fault_i                  :  std_logic;   -- Rev. 1.16 hit-storm self-check
signal     self_fault_ack                :  std_logic;
signal     wd_unrec_i                    :  std_logic;   -- Rev. 1.18 watchdog escalation
signal     canary_fail_i                 :  std_logic;   -- Rev. 1.19 canary
signal     canary_quiet                  :  std_logic;
signal     canary_relearn                :  std_logic;
signal     canary_attr                   :  std_logic_vector(frame_addr_width_c-1 downto 0);
signal     canary_skip_group             :  std_logic_vector(10 downto 0);
signal     canary_static                 :  std_logic;   -- Rev. 1.19c
signal     pass_count_i                  :  std_logic_vector(3 downto 0);   -- Rev. 1.18 completed sweeps mod 16
signal     wd_status                     :  std_logic_vector(4 downto 0);
signal     corr_guard_dbg                :  std_logic_vector(9 downto 0);   -- Rev. 1.17: veto / re-count / buffer-abort status -> 0x14[13:4]
attribute mark_debug                                                                                                                                                                                                                 : string;
  attribute mark_debug of fecc_crcerror,fecc_eccerror,fecc_eccerrorsingle,fecc_far,fecc_synbit,fecc_syndrome,fecc_syndromevalid,fecc_synword: signal is "true";
begin
reset <= not S_AXI_ARESETN;
-- 0x14 bits[23:19] (injector RST_DBG). Until 2026-09-03 this carried the
-- reset-paradox diagnostic (resolved; all five bits read constant). Now the
-- recovery/hand-off word from scrubber_ip.test_dbg:
--   bit19 wd_fires parity   bit20..21 init_drops   bit22 handoff_timeout
--   bit23 tf_release
rst_dbg <= test_dbg;
SELF_FAULT <= self_fault_i or wd_unrec_i or canary_fail_i;   -- Rev. 1.18: hit storm OR watchdog unrecoverable; Rev. 1.19: OR canary
HEARTBEAT  <= pass_count_i(0);
wd_status  <= pass_count_i & wd_unrec_i;    -- 0x14 bits 18:14
-- FRAME_ECCE2: Configuration Frame Error Correction
-- 7 Series
-- Xilinx HDL Libraries Guide, version 13.1
FRAME_ECCE2_inst : FRAME_ECCE2
generic map (
FARSRC => "FAR", -- Determines if the output of FAR[25:0] configuration register points
-- to the FAR or EFAR. Sets configuration option register bit CTL0[7].
FRAME_RBT_IN_FILENAME => "NONE" -- This file is output by the ICAP_E2 model and it contains Frame Data
-- information for the Raw Bitstream (RBT) file. The FRAME_ECCE2 model
-- will parse this file, calculate ECC and output any error conditions.
)
port map (
CRCERROR => fecc_crcerror, -- 1-bit output: Output indicating a CRC error.
ECCERROR => fecc_eccerror, -- 1-bit output: Output indicating an ECC error.
ECCERRORSINGLE => fecc_eccerrorsingle, -- 1-bit output: Output Indicating single-bit Frame ECC error detected.
FAR => fecc_far, -- 26-bit output: Frame Address Register Value output.
SYNBIT => fecc_synbit, -- 5-bit output: Output bit address of error.
SYNDROME => fecc_syndrome, -- 13-bit output: Output location of erroneous bit.
SYNDROMEVALID => fecc_syndromevalid, -- 1-bit output: Frame ECC output indicating the SYNDROME output is
-- valid.
SYNWORD => fecc_synword -- 7-bit output: Word output in the frame where an ECC error has been
-- detected.
);
-- End of FRAME_ECCE2_inst instantiation



-- ICAPE2: Internal Configuration Access Port
-- 7 Series
-- Xilinx HDL Libraries Guide, version 13.1
-- 2026-09: glitchless gate on the scrubber core clock (test instrumentation).
-- CE is driven from an AXI register bit; BUFGCE handles the clean stop/start.
g_test_clk : if TEST_MODE_G generate
  BUFGCE_scrub : BUFGCE
    port map (O => scrub_clk, CE => not freeze_clk, I => S_AXI_ACLK);
end generate;
g_prod_clk : if not TEST_MODE_G generate
  scrub_clk <= S_AXI_ACLK;          -- single clock domain in production
end generate;
-- Rev. 1.19: hold_corr (registered in the AXI slave) = CTRL bit 6 OR the
-- canary's own injector reads; a production build keeps only the latter.
hold_corr_g   <= hold_corr   when TEST_MODE_G else canary_quiet;
test_freeze_g <= test_freeze when TEST_MODE_G else '0';
hs_test_sel_g <= hs_test_sel when TEST_MODE_G else '0';   -- Rev. 1.20

ICAPE2_inst : ICAPE2
generic map (
DEVICE_ID => x"13722093", -- Specifies the pre-programmed Device ID value
ICAP_WIDTH => "X32", -- Specifies the input and output data width to be used with the ICAPE2.
-- Possible values: (X18,X16 or X32).
SIM_CFG_FILE_NAME => "NONE" -- Specifies the Raw Bitstream (RBT) file to be parsed by the simulation
-- model
)
port map (
O => icap_rddata, -- 32-bit output: Configuration data output bus
CLK => icap_clk, -- 1-bit input: Clock Input
CSIB => icap_csn, -- 1-bit input: Active-Low ICAP Enable
I => icap_wrdata, -- 32-bit input: Configuration data input bus
RDWRB => icap_rd_wrn -- 1-bit input: Read/Write Select input
);
-- End of ICAPE2_inst instantiation



scrubber: entity work.scrubber_ip
  generic map ( golden_parity_check => GOLDEN_PARITY_G,
                hit_storm_limit     => HIT_STORM_LIMIT_G,
                hit_storm_test_limit => HIT_STORM_TEST_LIMIT_G,   -- Rev. 1.20
                -- Rev. 1.17d: the init sweep length as a constant (the same
                -- two literals as the address ports below; scrubber_ip checks
                -- the agreement in simulation). 3250 frames on this device.
                init_sweep_frames   => sweep_frames("00" & x"000900", "00" & X"401ba9",
                                                    top_col_minors_c, bot_col_minors_c) )
  port map
    (
    clk                           => scrub_clk,
    clk_free                      => S_AXI_ACLK,
    icap_idle                     => icap_idle,
    test_dbg                      => test_dbg,
    core_live                     => core_live,
    self_fault                    => self_fault_i,
    self_fault_ack                => self_fault_ack,
    hs_test_sel                   => hs_test_sel_g,       -- Rev. 1.20
    wd_unrecoverable              => wd_unrec_i,
    pass_count                    => pass_count_i,
    wd_dbg                        => open,
    sim_wd_fault                  => (others => '0'),   -- Rev. 1.18: simulation-only fault hooks, tied off in hardware
    corr_guard_dbg                => corr_guard_dbg,
    attr_frame_o                  => canary_attr,          -- Rev. 1.19 canary
    skip_group_o                  => canary_skip_group,
    attr_static_o                 => canary_static,        -- Rev. 1.19c
    canary_relearn                => canary_relearn,
    sim_wd_near                   => '0',   -- Rev. 1.17: simulation-only watchdog shortcut, tied off in hardware
    reset                         => reset,
    -- Control Interface
    enable                        => not scan_pause,
    hold_correction               => hold_corr_g,
    test_freeze                   => test_freeze_g,
    icap_free                     => icap_free,
    detect_pulse                  => detect_pulse,
    correct_pulse                 => correct_pulse,
    diag_pulses                   => diag_pulses,
    golden_pmem_init              => '1',
    start_frame_addr              => "00" & x"000900",
    end_frame_addr                => "00" & X"401ba9",
    -- Status Interface
    status_state                  => open,
    heartbeat                     => open,
    scrub_diag                    => scrub_diag,
    pcalc_dbg                     => scrub_pcalc_dbg,
    -- ICAP primitive Interface
    icap_csn                      => icap_csn,
    icap_rd_wrn                   => icap_rd_wrn,
    icap_wrdata                   => icap_wrdata,
    icap_rddata                   => icap_rddata,
    icap_ready                    => icap_ready,
    icap_clk                      => icap_clk,
    -- FRAME ECC primitive Interface
    fecc_syndromevalid            => fecc_syndromevalid,
    fecc_eccerror                 => fecc_eccerror,
    fecc_syndrome                 => fecc_syndrome,
    fecc_crcerror                 => fecc_crcerror,
    fecc_far                      => fecc_far,
    fecc_synword                  => fecc_synword,
    fecc_synbit                   => fecc_synbit,
    fecc_eccerrorsingle           => fecc_eccerrorsingle,
    -- Fault Injection Interface
    inject_request               => inject_request,
    inject_grant                 => inject_grant,
    inject_start                 => inject_start,
    inject_stop                  => inject_stop,
    inject_write_command         => inject_write_command,
    inject_register_access       => inject_register_access,
    inject_desync                => inject_desync,
    inject_busy                  => inject_busy,
    inject_synced                => inject_synced,
    inject_data_in_fetch         => inject_data_in_fetch,
    inject_data_out_valid        => inject_data_out_valid,
    inject_frame_addr            => inject_frame_addr,
    inject_num_of_frames         => inject_num_of_frames,
    inject_cur_frame_index       => inject_cur_frame_index,
    inject_cur_word_index        => inject_cur_word_index,
    inject_data_in               => inject_data_in,
    inject_data_out              => inject_data_out
    );
injector: entity work.Fault_Injection_v1_0_S00_AXI
generic map (
  TEST_MODE_G       => TEST_MODE_G,          -- Rev. 1.19 canary
  CANARY_PERIOD_G   => CANARY_PERIOD_G,
  CANARY_TIMEOUT_G  => CANARY_TIMEOUT_G,
  CANARY_MAX_MISS_G => CANARY_MAX_MISS_G,
  CANARY_DEAD_G     => CANARY_DEAD_G,
  CANARY_ENABLE_G   => CANARY_ENABLE_G,
  CANARY_FAR_G      => CANARY_FAR_G,
  CANARY_WORD_G     => CANARY_WORD_G,
  CANARY_BIT_G      => CANARY_BIT_G )
port map(
----ICAP Arbiter Interface----
  icap_request        => inject_request,
  icap_grant          => inject_grant,
  icap_ready          => icap_ready,
  icap_start          => inject_start,
  icap_stop           => inject_stop,
  icap_write_command  => inject_write_command,
  icap_register_access=> inject_register_access,
  icap_desync         => inject_desync,
  icap_busy           => inject_busy,
  icap_synced         => inject_synced,
  icap_data_in_fetch  => inject_data_in_fetch,
  icap_data_out_valid => inject_data_out_valid,
  icap_frame_addr     => inject_frame_addr,
  icap_num_of_frames  => inject_num_of_frames,
  icap_current_frame_index=> inject_cur_frame_index,
  icap_current_word_index=> inject_cur_word_index,
  icap_data_in           => inject_data_in,
  icap_data_out=> inject_data_out,
----FRAME_ECC monitoring inputs (read-only status capture)----
  CRCERROR       => fecc_crcerror,
  ECCERROR       => fecc_eccerror,
  ECCERRORSINGLE => fecc_eccerrorsingle,
  FAR            => fecc_far,
  SYNBIT         => fecc_synbit,
  SYNDROME       => fecc_syndrome,
  SYNDROMEVALID  => fecc_syndromevalid,
  SYNWORD        => fecc_synword,
----Scrubber diagnostic status word (observation only)----
  DETECT_PULSE   => detect_pulse,
  CORRECT_PULSE  => correct_pulse,
  DIAG_PULSES    => diag_pulses,
  SCRUB_DIAG     => scrub_diag,
----Parity-calculator FSM diagnostic word (observation only)----
  PCALC_DBG      => scrub_pcalc_dbg,
----Reset-paradox diagnostic word (observation only)----
  RST_DBG        => rst_dbg,
  CORE_LIVE      => core_live,
  SELF_FAULT     => self_fault_i,
  SELF_FAULT_ACK => self_fault_ack,
  HS_TEST_SEL    => hs_test_sel,     -- Rev. 1.20
  CORR_GUARD_DBG => corr_guard_dbg,
  WD_STATUS      => wd_status,
  CANARY_ATTR    => canary_attr,
  CANARY_SKIP_GROUP => canary_skip_group,
  CANARY_STATIC  => canary_static,
  CANARY_FAIL    => canary_fail_i,
  CANARY_QUIET   => canary_quiet,
  CANARY_RELEARN => canary_relearn,
----Runtime scan pause output (drives scrubber_ip enable)----
  SCAN_PAUSE     => scan_pause,
  HOLD_CORR      => hold_corr,
  FREEZE_CLK     => freeze_clk,
  TEST_FREEZE    => test_freeze,
  ICAP_FREE      => icap_free,
  ICAP_IDLE      => icap_idle,
		-- User ports ends
		-- Do not modify the ports beyond this line

		-- Global Clock Signal
		S_AXI_ACLK	=> S_AXI_ACLK,
		-- Global Reset Signal. This Signal is Active LOW
		S_AXI_ARESETN	=> S_AXI_ARESETN,
		-- Write address (issued by master, acceped by Slave)
		S_AXI_AWADDR	=> S_AXI_AWADDR,
		-- Write channel Protection type. This signal indicates the
    		-- privilege and security level of the transaction, and whether
    		-- the transaction is a data access or an instruction access.
		S_AXI_AWPROT	=> S_AXI_AWPROT,
		-- Write address valid. This signal indicates that the master signaling
    		-- valid write address and control information.
		S_AXI_AWVALID	=> S_AXI_AWVALID,
		-- Write address ready. This signal indicates that the slave is ready
    		-- to accept an address and associated control signals.
		S_AXI_AWREADY	=> S_AXI_AWREADY,
		-- Write data (issued by master, acceped by Slave)
		S_AXI_WDATA	=> S_AXI_WDATA,
		-- Write strobes. This signal indicates which byte lanes hold
    		-- valid data. There is one write strobe bit for each eight
    		-- bits of the write data bus.
		S_AXI_WSTRB	=> S_AXI_WSTRB,
		-- Write valid. This signal indicates that valid write
    		-- data and strobes are available.
		S_AXI_WVALID	=> S_AXI_WVALID,
		-- Write ready. This signal indicates that the slave
    		-- can accept the write data.
		S_AXI_WREADY	=> S_AXI_WREADY,
		-- Write response. This signal indicates the status
    		-- of the write transaction.
		S_AXI_BRESP	=> S_AXI_BRESP,
		-- Write response valid. This signal indicates that the channel
    		-- is signaling a valid write response.
		S_AXI_BVALID	=> S_AXI_BVALID,
		-- Response ready. This signal indicates that the master
    		-- can accept a write response.
		S_AXI_BREADY	=> S_AXI_BREADY,
		-- Read address (issued by master, acceped by Slave)
		S_AXI_ARADDR	=> S_AXI_ARADDR,
		-- Protection type. This signal indicates the privilege
    		-- and security level of the transaction, and whether the
    		-- transaction is a data access or an instruction access.
		S_AXI_ARPROT	=> S_AXI_ARPROT,
		-- Read address valid. This signal indicates that the channel
    		-- is signaling valid read address and control information.
		S_AXI_ARVALID	=> S_AXI_ARVALID,
		-- Read address ready. This signal indicates that the slave is
    		-- ready to accept an address and associated control signals.
		S_AXI_ARREADY	=> S_AXI_ARREADY,
		-- Read data (issued by slave)
		S_AXI_RDATA	=> S_AXI_RDATA,
		-- Read response. This signal indicates the status of the
    		-- read transfer.
		S_AXI_RRESP	=> S_AXI_RRESP,
		-- Read valid. This signal indicates that the channel is
    		-- signaling the required read data.
		S_AXI_RVALID	=> S_AXI_RVALID,
		-- Read ready. This signal indicates that the master can
    		-- accept the read data and response information.
		S_AXI_RREADY	=> S_AXI_RREADY
);
end Behavioral;
