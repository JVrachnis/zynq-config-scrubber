-- ============================================================================
-- core_tb: closed-loop testbench for the ENTIRE scrubber_ip.
--   Real DUT (scan driver + syndrome handler + parity calc + memories +
--   2-D EDC + arbiter + ICAP controller) against a behavioural model of the
--   configuration engine: a real frame memory served over the ICAP pin
--   protocol, plus a FRAME_ECCE2 emulation computed from a golden reference.
--   Demonstrates: golden-parity init, clean scan (no false positives),
--   autonomous single-bit correction, adjacent double-bit (2-D) correction,
--   and two-frame same-subgroup correction.  Self-checking.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.all;
use work.log2_pkg.all;
use work.icape_common.all;

entity core_tb is
  -- Rev. 1.16: hit-storm limit handed to the DUT. Run with -gHIT_STORM_G=0 to
  -- prove the hit-storm check below FAILS when the detector is disabled.
  generic (HIT_STORM_G : integer := work.scrubber_ip_pkg.hit_storm_limit_c;
  -- Rev. 1.17 bench hardening ------------------------------------------------
  -- Watchdog timeout handed to the DUT. Default = the PRODUCTION value from
  -- the package (2**28 cycles): the watchdog checks reach it through the
  -- sim_wd_near hook instead of a private 200 us override, which is how a
  -- counter that could not hold the production value went unnoticed (D9).
  -- -gWD_TIMEOUT_G=20000 gives the old bench behaviour.
           WD_TIMEOUT_G : integer := work.scrubber_ip_pkg.wd_timeout_cycles_c;
  -- Per-write audit (see the engine): true = a write-back that makes a frame
  -- worse is only counted and reported, not an immediate failure.
           AUDIT_WARN_G : boolean := false;
  -- The partial-view reproducers (cern0 pattern, upset between the detecting
  -- and the compare pass) mis-write a frame until the correction algorithm
  -- verifies its parity writes (audit D2/D3, branch fix/alg-veto). false =
  -- they run with the audit counting and are reported as XFAIL; true = they
  -- must be violation-free and end clean. FLIP TO TRUE when that fix is in.
           EXPECT_ALG_FIX : boolean := true;
  -- Frame-ECC model: true = word 50 bits 12:0 behave as the check bits (bit
  -- n < 12 gives syndrome 2**n, bit 12 only the overall parity); false = the
  -- old model, in which they were data bits with a data-bit syndrome.
           ECC_REAL_G : boolean := true;
  -- Rev. 1.17b: which piece of the DEVICE the bench models (the DUT runs with
  -- its PRODUCTION geometry table and, for 0, the wrapper's end address).
  --   0 = bottom columns 54 (30 frames) + 55 (42 frames): the END OF THE SCAN
  --       RANGE as on silicon, end_frame_addr = 0x401BA9, then the row end
  --       (two pad frames, FAR leaving block 0 for 0x800000).
  --   1 = top column 55 (42 frames) + bottom column 0 (42 frames): the row
  --       end of the TOP half inside the range (FAR hold, two pad frames,
  --       FAR 0x400000 twice) and the scan driver's change of half.
  -- (END_BACK_G is gone: it encoded "0x401BA9 with a last frame at 0x401BAA",
  -- a frame the device does not have.)
           GEOM_G : integer := 0;
  -- Rev. 1.19d: silicon artefact (r119_diag, S4_14): after an injector-channel write the next FRAME_ECC
  -- pulse of that frame is ECCERROR = 1 with SYNDROME = 0 (no location). true = the engine models it.
           ART_G : boolean := false;
  -- Rev. 1.17c: FAR-output timing of the device model. true = as captured by
  -- the ILA on 2026-11-24 (X2_02/X2_03): FAR steps IN the pulse cycle (F+1 the
  -- cycle before the pulse of frame F, F+2 from the pulse on) and, at the last
  -- frame of a half-row, one cycle BEFORE the pulse. false = the old model
  -- (FAR steps four word cycles after the pulse, also at the row end).
           FAR_SI_G : boolean := true;
  -- 0 = every check. n > 0 = init, then only section n (development and
  -- before/after evidence runs; the run then ends without the ALL CHECKS line)
           SECTION_G : integer := 0;
  -- Rev. 1.19 canary (section 14): each bit removes ONE mechanism of
  -- scrubber_canary (its sim_defeat input) - the discriminating half of the
  -- canary checks. 0 = the canary as built.
           CAN_DEFEAT_G : integer := 0;
  -- 0 = every canary check of section 14; n = only check n (1 = a .. 9 = i)
           CAN_SUB_G : integer := 0;
  -- Rev. 1.20: the TEST hit-storm limit handed to the DUT (hit_storm_test_limit,
  -- selected by hs_test_sel; section 17). Same default as the wrapper.
           HS_TEST_G : integer := 16);
end core_tb;

architecture tb of core_tb is
  constant BW   : integer := 32;
  constant WPF  : integer := 101;
  constant FAW  : integer := 26;
  -- Rev. 1.17b: xc7z010 frames per column of a half-row (device facts: public
  -- part data, vivado/z7geom.py CLB_COLS, confirmed by the 2026-11-24 captures).
  -- Deliberately NOT taken from rtl/v1.8/device_geometry_pkg: the DUT's table
  -- is one of the things under test.
  type dev_cols_t is array (0 to 55) of integer;
  constant DEV_COLS : dev_cols_t := (42, 30, 36, 36, 36, 36, 28, 36, 36, 28, 36, 36, 36, 36, 28, 36, 36, 28,
            36, 36, 36, 36, 28, 36, 36, 28, 36, 36, 36, 36, 36, 36, 36, 36, 30, 36,
            36, 36, 36, 30, 36, 36, 28, 36, 36, 36, 28, 36, 36, 28, 36, 36, 36, 36, 30, 42);
  function pick(g, a, b : integer) return integer is
  begin
    if g = 0 then return a; else return b; end if;
  end function;
  constant COL0_BASE : integer := pick(GEOM_G, 16#401B00#, 16#001B80#);
  constant COL1_BASE : integer := pick(GEOM_G, 16#401B80#, 16#400000#);
  constant C0   : integer := pick(GEOM_G, 30, 42);   -- frames in modelled column 0
  constant C1   : integer := 42;                     -- frames in modelled column 1
  constant NFR  : integer := C0 + C1;                -- modelled frames
  -- mem index of the masked dynamic frame (GEOM 1: away from the row's last
  -- frames, which idx 40 = top column 55 minor 40 would be)
  constant DYN_FRAME : integer := pick(GEOM_G, 40, 70);
  constant GRP  : integer := 64;          -- max_frames_per_group
  -- Rev. 1.17b geometry: two real device columns (see GEOM_G).
  -- col0 = FAR COL0_BASE.. (C0 frames) -> mem 0..C0-1
  -- col1 = FAR COL1_BASE.. (C1 frames) -> mem C0..NFR-1
  -- every other valid block-0 frame reads all-zero, unflagged (as the device's
  -- empty columns do); block 1 and non-existent addresses are garbage frames
  -- with the constant 0x653 flags.
  -- interleave depth under test (power of two); same-subgroup pair = (PAIR_A, PAIR_A+S)
  constant S_TB    : integer := 2;
  constant G_TB    : integer := 64;
  constant PAIR_A  : integer := 12;
  -- end_frame_addr = the LAST REAL FRAME of the range (GEOM_G=0: 0x401BA9,
  -- the value in scrubber_wrapper.vhd)
  constant FAR_END : integer := COL1_BASE + C1 - 1;
  -- golden-store fault hook: a column's slot in its parity memory is
  -- (column mod 5) * 101 words (golden_parity_mem, frames_per_mem = 5); the
  -- hook hits that address in EVERY memory. (GEOM 1: both columns - top 55,
  -- bottom 0 - sit in slot 0 of their memories and are hit together.)
  constant GM0 : integer := (((COL0_BASE / 128) mod 1024) mod 5) * 101;
  constant GM1 : integer := (((COL1_BASE / 128) mod 1024) mod 5) * 101;
  function idx2far(i : integer) return integer is
  begin
    if i < C0 then return COL0_BASE + i; else return COL1_BASE + (i - C0); end if;
  end function;

  signal clk    : std_logic := '0';
  signal reset  : std_logic := '1';
  signal sim_done : boolean := false;

  signal icap_csn, icap_rd_wrn, icap_ready, icap_clk : std_logic;
  signal icap_wrdata, icap_rddata : std_logic_vector(BW-1 downto 0);
  signal fecc_valid, fecc_ecc, fecc_single, fecc_crc : std_logic := '0';
  signal fecc_syndrome : std_logic_vector(12 downto 0) := (others=>'0');
  signal fecc_far : std_logic_vector(FAW-1 downto 0) := (others=>'0');
  signal fecc_synword : std_logic_vector(6 downto 0) := (others=>'0');
  signal fecc_synbit  : std_logic_vector(4 downto 0) := (others=>'0');
  signal scrub_diag : std_logic_vector(7 downto 0);
  signal core_live  : std_logic_vector(31 downto 0);
  signal skip_seen  : std_logic := '0';
  signal pcalc_dbg  : std_logic_vector(7 downto 0);

  signal inj_req   : std_logic := '0';
  signal inj_frame : integer := 0;
  signal inj_word  : integer := 0;
  signal inj_mask  : std_logic_vector(BW-1 downto 0) := (others=>'0');
  signal inj_ack   : std_logic := '0';
  signal frames_dirty : integer := 0;
  signal wr_commits   : integer := 0;
  -- golden-store fault hook (2026 hardening check)
  signal gm_hit  : std_logic := '0';
  signal gm_addr : integer := 0;
  signal gm_mask : std_logic_vector(35 downto 0) := (others => '0');
  signal tmr_flip : std_logic := '0';
  signal tb_hang  : std_logic := '0';
  -- Rev. 1.16 hit-storm self-check
  constant STORM_FRAME : integer := 15;                -- col0, away from the other tests
  constant STORM_WORD  : integer := 10;
  constant STORM_MASK  : std_logic_vector(BW-1 downto 0) := x"00000008";
  signal self_fault : std_logic;
  signal sf_ack     : std_logic := '0';
  signal hold_corr  : std_logic := '0';
  signal storm_on   : std_logic := '0';
  -- Rev. 1.20 (sections 16, 17)
  signal storm2     : std_logic := '0';   -- livelock at ONE episode per sweep (upset back at the next sweep end)
  signal hs_sel     : std_logic := '0';   -- hs_test_sel (CTRL b18)
  signal wd_inj_near : std_logic := '0';  -- sim_wd_inj_near
  -- Rev. 1.20b (section 18)
  signal tb_hang_g   : std_logic := '0';  -- sim_hang_grant: par-calc HOLDS the port, pass frozen
  signal inj_drops   : integer := 0;      -- falling edges of the injector request
  signal inj_cycles  : integer := 0;      -- cycles with injector request or grant
  -- Rev. 1.17 bench hardening
  signal worse_commits, noop_commits : integer := 0;   -- per-write audit
  signal audit_soft : std_logic := '0';                -- XFAIL sections: count, do not fail
  signal heal_req, heal_ack : std_logic := '0';        -- bench repair: mem := golden
  signal skip_clr   : std_logic := '0';
  signal wd_near    : std_logic := '0';
  signal tb_rdy     : std_logic := '1';   -- Rev. 1.19: icap_ready (CTRL b0), section 15
  signal tb_freeze  : std_logic := '0';                -- TEST_FREEZE (section 7)
  -- Rev. 1.18 watchdog hardening (sections 9..13)
  signal tb_inj_req : std_logic := '0';                -- the injector's ICAP request
  signal wd_fault   : std_logic_vector(9 downto 0) := (others => '0');   -- sim_wd_fault
  signal wd_unrec   : std_logic;
  signal pass_count : std_logic_vector(3 downto 0);
  signal wd_dbg     : std_logic_vector(8 downto 0);
  -- Rev. 1.19 canary (section 14). Simulation-scale timing through the
  -- module's generics: period 600 us, timeout 600 us (Rev. 1.19c; 1.19b had
  -- 300 / 300 = 3-4 sweeps), dead-man 2.4 ms, one injector operation 200 us.
  constant CAN_PERIOD_C  : integer := 60000;   -- Rev. 1.19c: was 30000; with the quiet-sweep wait a window (geom 1: ~3-5 sweeps) could outlast a 300 us period, the next cycle then started at the verdict and (i) saw a plant at the old target
  constant CAN_TIMEOUT_C : integer := 60000;   -- Rev. 1.19c: was 30000 (3-4 sweeps); the window now also waits for one quiet sweep, and a real upset inside it (e4, e5) needs ~5 bench sweeps (silicon: 100 ms = ~30 sweeps)
  constant CAN_DEAD_C    : integer := 240000;
  constant CAN_OPT_C     : integer := 20000;
  constant CAN_T_BLIND   : time := (2*CAN_PERIOD_C + CAN_TIMEOUT_C) * 10 ns;   -- max_miss * period + timeout
  signal tb_can_en  : std_logic := '0';
  signal can_idx    : integer := 20;         -- target: modelled frame index, word, bit
  signal can_word   : integer := 33;
  signal can_bit    : integer := 7;
  signal can_ok     : std_logic := '1';
  signal can_far_s  : std_logic_vector(FAW-1 downto 0);
  signal can_word_s : std_logic_vector(6 downto 0);
  signal can_bit_s  : std_logic_vector(4 downto 0);
  signal can_fail, can_relearn, can_hold, can_quiet, can_capmask, can_cmd_off, can_fault_in : std_logic;
  signal can_s0, can_s1, can_s2, can_s3 : std_logic_vector(31 downto 0);
  signal can_defeat : std_logic_vector(7 downto 0);
  signal self_fault_pin : std_logic;         -- as the wrapper drives SELF_FAULT
  signal tb_inhibit : std_logic := '0';      -- corrections inhibited behind the canary's back
  signal dut_hold   : std_logic;
  signal tb_axi_start  : std_logic := '0';   -- the AXI path of the injector (request = tb_inj_req)
  signal tb_axi_expect : std_logic := '0';   -- an injector write the bench asked for itself
  signal tb_axi_far    : std_logic_vector(FAW-1 downto 0) := (others => '0');
  signal tb_axi_word   : std_logic_vector(6 downto 0) := (others => '0');
  signal tb_axi_mask   : std_logic_vector(31 downto 0) := (others => '0');
  signal axi_busy_s    : std_logic;
  signal fi_start, fi_ro, fi_busy : std_logic;
  signal fi_far     : std_logic_vector(FAW-1 downto 0);
  signal fi_word, fi_rb_addr : std_logic_vector(6 downto 0);
  signal fi_mask, fi_rb_data : std_logic_vector(31 downto 0);
  signal ij_request, ij_grant, ij_start, ij_stop, ij_wr, ij_reg, ij_desync : std_logic;
  signal ij_busy, ij_synced, ij_fetch, ij_dov : std_logic;
  signal ij_faddr   : std_logic_vector(FAW-1 downto 0);
  signal ij_nof, ij_cfi : std_logic_vector(19 downto 0);
  signal ij_cwi     : std_logic_vector(log2(WPF)-1 downto 0);
  signal ij_din, ij_dout : std_logic_vector(BW-1 downto 0);
  signal attr_frame : std_logic_vector(FAW-1 downto 0);
  signal attr_static : std_logic;   -- Rev. 1.19c
  signal skip_group : std_logic_vector(10 downto 0);
  signal guard_dbg  : std_logic_vector(9 downto 0);
  signal us_tick    : std_logic := '0';
  -- device-model faults: 0 none; 1 every write silently dropped; 2 port dead
  -- (reads all-zero, no FRAME_ECC pulse, writes dropped - the 0x40131C w60
  -- b15 signature); 5 the scrubber's reads are stale (golden data, no flag)
  -- while the injector's reads and every write are true
  signal blind_mode : integer := 0;
  signal inj_commits, inj_plants, inj_restores, dropped_commits : integer := 0;

  type frame_arr_t is array (0 to NFR-1) of frame_t;

  function gword(f, w : integer) return std_logic_vector is
    variable v : integer;
  begin
    v := (f*131071 + w*8191 + 12345) mod 1073741824;
    return conv_std_logic_vector(v, BW);
  end;

  function enc_word(w : integer) return integer is
  begin
    if w <= 6 then return w+25;
    elsif w <= 37 then return w+26;
    else return w+27; end if;
  end;

  function bswap(d : std_logic_vector(31 downto 0)) return std_logic_vector is
    variable o : std_logic_vector(31 downto 0);
  begin
    for i in 0 to 3 loop
      for j in 0 to 7 loop
        o(8*i+j) := d(8*i+7-j);
      end loop;
    end loop;
    return o;
  end;

begin
  skip_mon: process(clk) begin if rising_edge(clk) then
    if skip_clr = '1' then skip_seen <= '0'; elsif core_live(3) = '1' then skip_seen <= '1'; end if;
  end if; end process;
  clk <= not clk after 5 ns when not sim_done else '0';
  icap_ready <= tb_rdy;   -- Rev. 1.19: was '1' (section 15 holds it low after a raw reset)

  dut: entity work.scrubber_ip
    generic map (
      -- TB masked list: frame 40 is modeled as a dynamic frame (see engine)
      masked_frames => (0 => conv_std_logic_vector(idx2far(DYN_FRAME), FAW),  -- DYN_FRAME's FAR
                        1 => conv_std_logic_vector(63, FAW)),
      wd_timeout_cycles => WD_TIMEOUT_G,  -- Rev. 1.17: production default (was a fixed 20000)
      -- Rev. 1.17b: NO geometry override - the DUT runs with the production
      -- table of device_geometry_pkg against the bench's device model
      subgroups_per_group => S_TB,
      max_frames_per_group => G_TB,
      syndromes_mem_entries => 2*G_TB,
      hit_storm_limit => HIT_STORM_G,
      hit_storm_test_limit => HS_TEST_G    -- Rev. 1.20
    )
    port map (
      clk => clk, reset => reset,
      enable => '1', golden_pmem_init => '1',
      start_frame_addr => conv_std_logic_vector(COL0_BASE, FAW),
      end_frame_addr   => conv_std_logic_vector(FAR_END, FAW),
      status_state => open, heartbeat => open,
      clk_free => clk, icap_idle => open, test_dbg => open, core_live => core_live,
      hold_correction => dut_hold, self_fault => self_fault, self_fault_ack => sf_ack,
      hs_test_sel => hs_sel, sim_wd_inj_near => wd_inj_near,   -- Rev. 1.20
      attr_frame_o => attr_frame, attr_static_o => attr_static, skip_group_o => skip_group, canary_relearn => can_relearn,
      corr_guard_dbg => guard_dbg,
      scrub_diag => scrub_diag, pcalc_dbg => pcalc_dbg,
      sim_gm_corrupt_pulse => gm_hit, sim_gm_corrupt_addr => gm_addr,
      sim_gm_corrupt_mask => gm_mask, sim_tmr_flip => tmr_flip, sim_hang => tb_hang, sim_hang_grant => tb_hang_g,
      sim_wd_near => wd_near, test_freeze => tb_freeze,
      wd_unrecoverable => wd_unrec, pass_count => pass_count, wd_dbg => wd_dbg,
      sim_wd_fault => wd_fault,
      corr_frame_addr => open, corr_frame_data => open, corr_frame_valid => open,
      parity_frame_addr => open, parity_frame_data => open, parity_frame_valid => open,
      icap_csn => icap_csn, icap_rd_wrn => icap_rd_wrn,
      icap_wrdata => icap_wrdata, icap_rddata => icap_rddata,
      icap_ready => icap_ready, icap_clk => icap_clk,
      fecc_syndromevalid => fecc_valid, fecc_eccerror => fecc_ecc,
      fecc_syndrome => fecc_syndrome, fecc_crcerror => fecc_crc,
      fecc_far => fecc_far, fecc_synword => fecc_synword,
      fecc_synbit => fecc_synbit, fecc_eccerrorsingle => fecc_single,
      inject_request => ij_request, inject_grant => ij_grant, inject_start => ij_start,
      inject_stop => ij_stop, inject_write_command => ij_wr,
      inject_register_access => ij_reg, inject_desync => ij_desync,
      inject_busy => ij_busy, inject_synced => ij_synced,
      inject_data_in_fetch => ij_fetch, inject_data_out_valid => ij_dov,
      inject_frame_addr => ij_faddr, inject_num_of_frames => ij_nof,
      inject_cur_frame_index => ij_cfi, inject_cur_word_index => ij_cwi,
      inject_data_in => ij_din, inject_data_out => ij_dout);

  -- Rev. 1.19: the injector core and the canary, wired as in the AXI slave
  -- (fault_Injection_axi_interface): the bench plays the AXI registers.
  fi: entity work.fault_Injection
    port map (CLK => clk, Start => fi_start, desync => '0', request => '0', Busy => fi_busy, synced => open,
      Far_address_i => fi_far, Word_pos_i => fi_word, Fault_Word_i => fi_mask,
      icap_request => open, icap_grant => ij_grant, icap_start => ij_start, icap_stop => ij_stop,
      icap_write_command => ij_wr, icap_register_access => ij_reg, icap_desync => ij_desync,
      icap_busy => ij_busy, icap_synced => ij_synced, icap_data_in_fetch => ij_fetch,
      icap_data_out_valid => ij_dov, icap_frame_addr => ij_faddr, icap_num_of_frames => ij_nof,
      icap_current_frame_index => ij_cfi, icap_current_word_index => ij_cwi,
      icap_data_in => ij_din, icap_data_out => ij_dout,
      rb_addr => fi_rb_addr, rb_data => fi_rb_data, read_only => fi_ro);

  can_far_s  <= conv_std_logic_vector(idx2far(can_idx), FAW);
  can_word_s <= conv_std_logic_vector(can_word, 7);
  can_bit_s  <= conv_std_logic_vector(can_bit, 5);
  can_cmd_off  <= hold_corr or tb_freeze;
  can_fault_in <= self_fault or wd_unrec;
  can_defeat   <= conv_std_logic_vector(CAN_DEFEAT_G, 8);
  dut_hold     <= can_hold or tb_inhibit;
  self_fault_pin <= self_fault or wd_unrec or can_fail;
  -- Rev. 1.20b: injector request drops and request/grant time (section 18)
  injmon_p: process(clk)
    variable rq_d : std_logic := '0';
  begin
    if rising_edge(clk) then
      if rq_d = '1' and core_live(25) = '0' then inj_drops <= inj_drops + 1; end if;
      if core_live(25) = '1' or core_live(26) = '1' then inj_cycles <= inj_cycles + 1; end if;
      rq_d := core_live(25);
    end if;
  end process;
  us_p: process(clk)
    variable n : integer := 0;
  begin
    if rising_edge(clk) then
      if n = 99 then n := 0; us_tick <= '1'; else n := n + 1; us_tick <= '0'; end if;
    end if;
  end process;

  canary: entity work.scrubber_canary
    generic map (canary_period => CAN_PERIOD_C, canary_timeout => CAN_TIMEOUT_C, canary_max_miss => 2,
                 canary_dead => CAN_DEAD_C, canary_op_timeout => CAN_OPT_C,
                 -- Rev. 1.19b: timers counted in ticks; bench ticks 2 us (FSM)
                 -- and 1000 cycles (dead-man), production 1 ms each
                 tick_us => 2, dead_tick => 1000)
    port map (clk => clk, reset => reset, us_tick => us_tick, enable => tb_can_en, ack => sf_ack,
      tgt_far => can_far_s, tgt_word => can_word_s, tgt_bit => can_bit_s, tgt_ok => can_ok,
      cmd_off => can_cmd_off, hold_in => hold_corr, hold_out => can_hold, quiet => can_quiet,
      parity_init => core_live(10), sh_busy => core_live(4), skip_active => core_live(3),
      skip_group => skip_group, fault_latched => can_fault_in, attr_frame => attr_frame, attr_static => attr_static, sweep_tgl => pass_count(0),
      fecc_valid => fecc_valid, fecc_ecc => fecc_ecc, fecc_syndrome => fecc_syndrome,
      relearn => can_relearn,
      axi_request => tb_inj_req, axi_start => tb_axi_start, axi_hold => '0',
      axi_far => tb_axi_far, axi_word => tb_axi_word, axi_mask => tb_axi_mask,
      axi_rb_addr => tb_axi_word, axi_busy => axi_busy_s,
      inj_request => ij_request, inj_start => fi_start, inj_read_only => fi_ro,
      inj_far => fi_far, inj_word => fi_word, inj_mask => fi_mask, inj_rb_addr => fi_rb_addr,
      inj_busy => fi_busy, inj_grant => ij_grant, inj_rb_data => fi_rb_data,
      canary_fail => can_fail, capture_mask => can_capmask,
      status0 => can_s0, status1 => can_s1, status2 => can_s2, status3 => can_s3,
      sim_defeat => can_defeat);

  -- Rev. 1.17: the core once more with every generic at its PRODUCTION default
  -- and the wrapper's scan range, clock stopped and in reset - it costs no
  -- simulation time. It is here to be ELABORATED: the static assertions in
  -- scrubber_ip (watchdog counter range against wd_timeout_cycles, audit D9)
  -- are evaluated against the values that go to silicon whatever generics
  -- this bench was started with, and scan_range_p reports what the silicon
  -- end address resolves to (build.sh prints the line; expected: end
  -- 4201385 = 0x401BA9 -> last frame 4201386 = 0x401BAA, audit D7).
  prod_elab: entity work.scrubber_ip
    -- Rev. 1.17d: with the wrapper's constant init-sweep length (scrubber_ip
    -- asserts that it equals sweep_frames() of the two addresses below)
    generic map (init_sweep_frames => work.device_geometry_pkg.sweep_frames("00" & x"000900", "00" & x"401BA9",
                   work.device_geometry_pkg.top_col_minors_c, work.device_geometry_pkg.bot_col_minors_c))
    port map (
      clk => '0', reset => '1', enable => '0', clk_free => '0', golden_pmem_init => '0',
      start_frame_addr => "00" & x"000900",       -- scrubber_wrapper.vhd
      end_frame_addr   => "00" & x"401BA9",
      icap_rddata => (others=>'0'), icap_ready => '0',
      fecc_syndromevalid => '0', fecc_eccerror => '0', fecc_syndrome => (others=>'0'),
      fecc_crcerror => '0', fecc_far => (others=>'0'), fecc_synword => (others=>'0'),
      fecc_synbit => (others=>'0'), fecc_eccerrorsingle => '0',
      inject_request => '0', inject_start => '0', inject_stop => '0',
      inject_write_command => '0', inject_register_access => '0', inject_desync => '0',
      inject_frame_addr => (others=>'0'), inject_num_of_frames => (others=>'0'),
      inject_data_in => (others=>'0'));

  -- ==========================================================================
  -- Configuration-engine + FRAME_ECC model (single process owns the memory)
  -- ==========================================================================
  engine: process(clk)
    type st_t is (UNSYNCED, PARSE, RSTREAM, WCOLLECT);
    variable st        : st_t := UNSYNCED;
    variable mem       : frame_arr_t;
    variable golden    : frame_arr_t;
    variable inited    : boolean := false;
    variable lastreg   : integer := -1;
    variable payload   : integer := 0;
    variable far_reg   : integer := 0;
    variable art_pend  : integer := -1;   -- Rev. 1.19d (ART_G)
    variable storm2_pend : boolean := false;                          -- Rev. 1.20
    variable pc_last   : std_logic_vector(3 downto 0) := "0000";      -- Rev. 1.20
    variable rd_words  : integer := 0;
    variable wr_words  : integer := 0;
    variable rf, rw    : integer := 0;
    variable dummy_left: integer := 0;
    variable wf_buf    : frame_t;
    type wraw_t is array(0 to 209) of std_logic_vector(31 downto 0);
    variable wraw : wraw_t;
    variable rpipe1, rpipe2, rpipe3, rnext : std_logic_vector(31 downto 0) := (others=>'0');
    variable far_pend : integer := 0;
    -- fecc pipeline: FRAME_ECCE2 outputs are phase-locked to the readback data,
    -- so they ride the same 3-stage delay as the data pipe
    type farp_t is array(1 to 4) of std_logic_vector(FAW-1 downto 0);
    type synp_t is array(1 to 4) of std_logic_vector(12 downto 0);
    type sl3_t  is array(1 to 4) of std_logic;
    type w7p_t  is array(1 to 4) of std_logic_vector(6 downto 0);
    type b5p_t  is array(1 to 4) of std_logic_vector(4 downto 0);
    variable p_far : farp_t := (others=>(others=>'0'));
    variable p_syn : synp_t := (others=>(others=>'0'));
    variable p_vld, p_ecc, p_sgl : sl3_t := (others=>'0');
    variable p_wrd : w7p_t := (others=>(others=>'0'));
    variable p_bit : b5p_t := (others=>(others=>'0'));
    variable n_far : std_logic_vector(FAW-1 downto 0) := (others=>'0');
    variable n_syn : std_logic_vector(12 downto 0) := (others=>'0');
    variable n_vld, n_ecc, n_sgl : std_logic := '0';
    variable n_wrd : std_logic_vector(6 downto 0) := (others=>'0');
    variable n_bit : std_logic_vector(4 downto 0) := (others=>'0');
    variable wr_idx    : integer := 0;
    variable w         : std_logic_vector(31 downto 0);
    variable diff      : std_logic_vector(31 downto 0);
    variable nbits, fw, fb : integer;
    variable syn       : std_logic_vector(12 downto 0);
    -- per-write audit
    variable a_before, a_after, a_new, a_w, a_b : integer;
    variable aw, ad : std_logic_vector(31 downto 0);

    -- Rev. 1.17b: the stream element being read = (rf, rpad).
    --   rpad = 0 : the frame at FAR rf
    --   rpad = 1 : first row pad frame; carries the HELD address of the row's
    --              last frame (measured: FAR holds 0x..1BA9 for one frame)
    --   rpad = 2 : second row pad frame; carries the first address of what
    --              follows (0x400000 after the top half, 0x800000 = block
    --              type 1 after the bottom half)
    -- Pad frames read all-zero and raise no flag (measured, README A.1).
    variable rpad      : integer := 0;
    variable xf, xp, yf, yp : integer := 0;  -- scratch: next elements
    -- FAR -> modelled frame index; -1 = not modelled
    function far2idx(fa : integer) return integer is
    begin
      if fa >= COL0_BASE and fa < COL0_BASE + C0 then return fa - COL0_BASE; end if;
      if fa >= COL1_BASE and fa < COL1_BASE + C1 then return fa - COL1_BASE + C0; end if;
      return -1;
    end function;
    -- a frame the device has (block 0, row 0, column 0..55, minor in range)
    function dev_valid(fa : integer) return boolean is
      variable col : integer;
    begin
      if fa < 0 or fa >= 16#800000# then return false; end if;      -- block type
      if ((fa / 16#20000#) mod 32) /= 0 then return false; end if;  -- row
      col := (fa / 128) mod 1024;
      if col > 55 then return false; end if;
      return (fa mod 128) < DEV_COLS(col);
    end function;
    -- device auto-advance: the element after (fa, pad)
    procedure elem_next(fa, pad : in integer; nfa, npad : out integer) is
      variable col : integer;
    begin
      if pad = 1 then
        npad := 2;
        if fa < 16#400000# then nfa := 16#400000#; else nfa := 16#800000#; end if;
      elsif pad = 2 then
        npad := 0; nfa := fa;
      elsif not dev_valid(fa) then
        npad := 0; nfa := fa + 1;
      else
        col := (fa / 128) mod 1024;
        if (fa mod 128) < DEV_COLS(col) - 1 then
          npad := 0; nfa := fa + 1;
        elsif col < 55 then
          npad := 0; nfa := (fa / 128 + 1) * 128;        -- next column, minor 0
        else
          npad := 1; nfa := fa;                          -- row end: FAR holds
        end if;
      end if;
    end procedure;

    procedure frame_flags(f : integer) is
    begin
      if ART_G and f >= 0 and f = art_pend then
        -- Rev. 1.19d: the silicon artefact after an injector write: flagged, syndrome 0
        n_ecc := '1'; n_sgl := '0'; n_syn := (others=>'0'); n_vld := '1'; art_pend := -1;
        report "ENGINE: zero-syndrome artefact idx=" & integer'image(f);
        return;
      end if;
      if f = -2 then
        -- Rev. 1.17b: row pad frame or an un-modelled (empty) device frame:
        -- a pulse with no flag and syndrome 0
        n_ecc := '0'; n_sgl := '0'; n_syn := (others=>'0'); n_vld := '1';
        return;
      end if;
      if f = -1 then
        -- invalid-region garbage frame: constant embedded-ECC inconsistency
        n_ecc := '1'; n_sgl := '0';
        n_syn := conv_std_logic_vector(16#0653#, 13);
        n_vld := '1';
        return;
      end if;
      if f = DYN_FRAME then
        n_ecc := '1'; n_sgl := '0';
        n_syn := conv_std_logic_vector(16#0653#, 13);
        n_vld := '1';
        return;
      end if;
      nbits := 0; fw := 0; fb := 0;
      syn := (others=>'0');
      for wi in 0 to WPF-1 loop
        diff := mem(f)(wi) xor golden(f)(wi);
        for bi in 0 to BW-1 loop
          if diff(bi)='1' then
            nbits := nbits + 1;
            fw := wi; fb := bi;
            if ECC_REAL_G and wi = 50 and bi <= 12 then
              -- Rev. 1.17: the 13 check bits. Bit n < 12 is syndrome bit n;
              -- bit 12 is the overall parity bit and shows in syn(12) only
              -- (below). The old model gave them a data-bit syndrome, so a
              -- check-bit upset was "located" in word 50 and corrected like
              -- data - no check-bit behaviour could occur in this bench.
              if bi < 12 then syn(bi) := not syn(bi); end if;
            else
              syn(11 downto 0) := syn(11 downto 0) xor
                (conv_std_logic_vector(enc_word(wi),7) & conv_std_logic_vector(bi,5));
            end if;
          end if;
        end loop;
      end loop;
      if (nbits mod 2) = 1 then syn(12) := '1'; else syn(12) := '0'; end if;
      if nbits > 0 and now > 460 us then
        report "ENGINE: flags idx=" & integer'image(f) & " nbits=" & integer'image(nbits);
      end if;

      if nbits = 0 then
        n_ecc := '0'; n_sgl := '0'; n_syn := (others=>'0');
      else
        n_ecc := '1';
        if nbits = 1 then n_sgl := '1'; else n_sgl := '0'; end if;
        n_syn := syn;
        n_wrd := conv_std_logic_vector(fw,7);
        n_bit := conv_std_logic_vector(fb,5);
      end if;
      n_vld := '1';
    end procedure;

    procedure count_dirty is
      variable d : integer := 0;
      variable df : std_logic_vector(31 downto 0);
      variable any : boolean;
    begin
      d := 0;
      for f in 0 to NFR-1 loop
        if f /= DYN_FRAME then
          any := false;
          for wi in 0 to WPF-1 loop
            df := mem(f)(wi) xor golden(f)(wi);
            if df /= conv_std_logic_vector(0,BW) then any := true; end if;
          end loop;
          if any then d := d+1; end if;
        end if;
      end loop;
      frames_dirty <= d;
    end procedure;

  begin
    if rising_edge(clk) then
      if not inited then
        for f in 0 to NFR-1 loop
          for wi in 0 to WPF-1 loop
            golden(f)(wi) := gword(f,wi);
            mem(f)(wi)    := gword(f,wi);
          end loop;
        end loop;
        inited := true;
        frames_dirty <= 0;
      end if;

      inj_ack <= '0';
      heal_ack <= '0';
      if heal_req = '1' and heal_ack = '0' then
        -- bench repair between destructive checks: the device is golden again
        for f in 0 to NFR-1 loop
          for wi in 0 to WPF-1 loop
            mem(f)(wi) := golden(f)(wi);
          end loop;
        end loop;
        heal_ack <= '1';
        count_dirty;
        report "ENGINE: device healed by the bench (mem := golden)";
      end if;

      -- Rev. 1.20 storm2: the upset comes back at the END OF THE SWEEP in which it
      -- was corrected (pass_count steps), so the re-scan right after the write is
      -- clean and the next sweep finds it again: one writing episode per sweep,
      -- the rate the silicon samples of the loop self-upset favour.
      if storm2 = '0' then
        storm2_pend := false;
      elsif pass_count /= pc_last and storm2_pend then
        mem(STORM_FRAME)(STORM_WORD) := golden(STORM_FRAME)(STORM_WORD) xor STORM_MASK;
        storm2_pend := false;
        count_dirty;
      end if;
      pc_last := pass_count;
      if inj_req = '1' and inj_ack = '0' then
        mem(inj_frame)(inj_word) := mem(inj_frame)(inj_word) xor inj_mask;
        inj_ack <= '1';
        count_dirty;
        report "ENGINE: injected into frame " & integer'image(inj_frame)
               & " word " & integer'image(inj_word);
      end if;

      if reset = '1' then
        st := UNSYNCED; icap_rddata <= x"000000D0";
      else
        case st is
          when UNSYNCED =>
            icap_rddata <= x"00000000";
            if icap_csn='0' and icap_rd_wrn='0' then
              w := bswap(icap_wrdata);
              if w = SYNC_WORD then
                st := PARSE; lastreg := -1; payload := 0;
              end if;
            end if;

          when PARSE =>
            icap_rddata <= x"000000D0";
            if icap_csn='0' and icap_rd_wrn='0' then
              w := bswap(icap_wrdata);
              if payload > 0 then
                payload := payload - 1;
                if lastreg = 1 then far_reg := conv_integer(w(FAW-1 downto 0));
                elsif lastreg = 4 then
                  if w(4 downto 0) = "01101" then st := UNSYNCED; end if;
                end if;
              elsif w(31 downto 29) = "001" then
                if w(28 downto 27) = "10" then          -- type1 write
                  lastreg := conv_integer(w(17 downto 13));
                  payload := conv_integer(w(10 downto 0));
                elsif w(28 downto 27) = "01" then       -- type1 read (e.g. FDRO)
                  lastreg := conv_integer(w(17 downto 13));
                  payload := 0;
                end if;
              elsif w(31 downto 29) = "010" then
                if lastreg = 3 then
                  rd_words := conv_integer(w(26 downto 0));
                  rf := far_reg; rpad := 0; rw := 0; dummy_left := WPF;
                  n_far := conv_std_logic_vector(rf, FAW);
                  far_pend := 0;
                  st := RSTREAM;
                  if now > 460 us then
                    report "ENGINE: RD burst start far=" & integer'image(far_reg)
                           & " words=" & integer'image(conv_integer(w(23 downto 0)));
                  end if;
                elsif lastreg = 2 then
                  wr_words := conv_integer(w(26 downto 0));
                  wr_idx := 0;
                  st := WCOLLECT;
                  if now > 460 us then
                    report "ENGINE: WR burst start far=" & integer'image(far_reg)
                           & " count=" & integer'image(conv_integer(w(23 downto 0)));
                  end if;
                end if;
              end if;
            end if;

          when RSTREAM =>
            if icap_csn='0' and icap_rd_wrn='1' then
              n_vld := '0';
              -- compute the next produced word (3 cycles ahead of the ICAP output,
              -- matching real ICAPE2 read latency: the controller fetches 3 early)
              if dummy_left > 0 then
                rnext := bswap(x"0000BEEF");
                dummy_left := dummy_left - 1;
                if dummy_left = 0 then
                  elem_next(rf, rpad, xf, xp);
                  n_far := conv_std_logic_vector(xf, FAW);
                end if;
              else
                if far_pend > 1 then
                  far_pend := far_pend - 1;
                elsif far_pend = 1 then
                  -- legacy model (FAR_SI_G = false): FAR steps to the next
                  -- frame's successor a few cycles after the pulse
                  elem_next(rf, rpad, xf, xp);
                  n_far := conv_std_logic_vector(xf, FAW);
                  far_pend := 0;
                end if;
                -- Rev. 1.17c, ILA X2_02 (2026-11-24): at the LAST frame of a
                -- half-row the FAR output steps to the next row's first
                -- address (0x400000 / 0x800000) ONE CYCLE BEFORE that frame's
                -- pulse - everywhere else it steps in the pulse cycle.
                if FAR_SI_G and rw = WPF-2 and rpad = 0 and dev_valid(rf)
                   and ((rf / 128) mod 1024) = 55 and (rf mod 128) = DEV_COLS(55) - 1 then
                  elem_next(rf, rpad, xf, xp);          -- pad 1
                  elem_next(xf, xp, yf, yp);            -- pad 2: carries the next row's address
                  n_far := conv_std_logic_vector(yf, FAW);
                end if;
                if blind_mode = 2 then
                  rnext := (others => '0');                 -- Rev. 1.19: dead port
                elsif rpad /= 0 then
                  rnext := (others => '0');                 -- row pad frame
                elsif far2idx(rf) >= 0 and blind_mode = 5 and core_live(26) = '0' then
                  rnext := bswap(golden(far2idx(rf))(rw));  -- Rev. 1.19: stale data for the scrubber
                elsif far2idx(rf) >= 0 then
                  rnext := bswap(mem(far2idx(rf))(rw));
                elsif dev_valid(rf) then
                  rnext := (others => '0');                 -- empty device frame
                else
                  rnext := bswap(x"BAD0BAD0");
                end if;
                rw := rw + 1;
                if rw = WPF then
                  if blind_mode = 2 then null;              -- Rev. 1.19: dead port, no pulse
                  elsif rpad /= 0 then frame_flags(-2);
                  elsif far2idx(rf) >= 0 and blind_mode = 5 and core_live(26) = '0' then frame_flags(-2);
                  elsif far2idx(rf) >= 0 then frame_flags(far2idx(rf));
                  elsif dev_valid(rf) then frame_flags(-2);
                  else frame_flags(-1); end if;
                  rw := 0;
                  elem_next(rf, rpad, xf, xp); rf := xf; rpad := xp;
                  if FAR_SI_G then
                    -- silicon (ILA X2_03): FAR shows F+1 up to the cycle before
                    -- the pulse of frame F and F+2 from the pulse cycle on
                    elem_next(rf, rpad, xf, xp);
                    n_far := conv_std_logic_vector(xf, FAW);
                    far_pend := 0;
                  else
                    far_pend := 4;
                  end if;
                end if;
              end if;
              -- 3-stage output pipe (advances only while selected for read)
              icap_rddata <= rpipe3;
              rpipe3 := rpipe2;
              rpipe2 := rpipe1;
              rpipe1 := rnext;
              -- fecc rides the same delay
              fecc_far <= p_far(4); fecc_syndrome <= p_syn(4);
              fecc_valid <= p_vld(4); fecc_ecc <= p_ecc(4); fecc_single <= p_sgl(4);
              fecc_synword <= p_wrd(4); fecc_synbit <= p_bit(4);
              p_far(4):=p_far(3); p_far(3):=p_far(2); p_far(2):=p_far(1); p_far(1):=n_far;
              p_syn(4):=p_syn(3); p_syn(3):=p_syn(2); p_syn(2):=p_syn(1); p_syn(1):=n_syn;
              p_vld(4):=p_vld(3); p_vld(3):=p_vld(2); p_vld(2):=p_vld(1); p_vld(1):=n_vld;
              p_ecc(4):=p_ecc(3); p_ecc(3):=p_ecc(2); p_ecc(2):=p_ecc(1); p_ecc(1):=n_ecc;
              p_sgl(4):=p_sgl(3); p_sgl(3):=p_sgl(2); p_sgl(2):=p_sgl(1); p_sgl(1):=n_sgl;
              p_wrd(4):=p_wrd(3); p_wrd(3):=p_wrd(2); p_wrd(2):=p_wrd(1); p_wrd(1):=n_wrd;
              p_bit(4):=p_bit(3); p_bit(3):=p_bit(2); p_bit(2):=p_bit(1); p_bit(1):=n_bit;
            elsif icap_csn='0' and icap_rd_wrn='0' then
              fecc_valid <= '0';
              w := bswap(icap_wrdata);
              st := PARSE; lastreg := -1; payload := 0;
              icap_rddata <= x"000000D0";
              if now > 460 us then
                report "ENGINE: RD burst end at rf=" & integer'image(rf)
                       & " rw=" & integer'image(rw) & " dummy_left=" & integer'image(dummy_left);
              end if;
            end if;

          when WCOLLECT =>
            if icap_csn='0' and icap_rd_wrn='0' then
              w := bswap(icap_wrdata);
              if wr_idx < WPF then
                wf_buf(wr_idx) := w;
              end if;
              if wr_idx < 210 then wraw(wr_idx) := w; end if;
              wr_idx := wr_idx + 1;
              wr_words := wr_words - 1;
              if wr_idx = WPF then
                assert far2idx(far_reg) /= DYN_FRAME
                  report "FAIL: correction targeted the MASKED dynamic frame"
                  severity failure;
                assert far2idx(far_reg) >= 0
                  report "FAIL: correction targeted an INVALID FAR"
                  severity failure;
                if far2idx(far_reg) >= 0 and (blind_mode = 1 or blind_mode = 2) then
                  dropped_commits <= dropped_commits + 1;   -- Rev. 1.19: write silently dropped
                elsif far2idx(far_reg) >= 0 then
                  -- Rev. 1.17 per-write audit. "Eventually clean" let this
                  -- bench pass while frames 36/37 were each written ten times
                  -- with ~600-1200 wrong bits (audit D1). Every committed
                  -- frame is now compared with the golden image: a bit that
                  -- was correct before the write and is wrong after it is a
                  -- failure, at once, whatever happens later.
                  a_before := 0; a_after := 0; a_new := 0; a_w := -1; a_b := -1;
                  for wi in 0 to WPF-1 loop
                    ad := mem(far2idx(far_reg))(wi) xor golden(far2idx(far_reg))(wi);
                    aw := wf_buf(wi) xor golden(far2idx(far_reg))(wi);
                    for bi in 0 to BW-1 loop
                      if ad(bi) = '1' then a_before := a_before + 1; end if;
                      if aw(bi) = '1' then
                        a_after := a_after + 1;
                        if ad(bi) = '0' then
                          a_new := a_new + 1;
                          if a_w < 0 then a_w := wi; a_b := bi; end if;
                        end if;
                      end if;
                    end loop;
                  end loop;
                  report "AUDIT COMMIT idx=" & integer'image(far2idx(far_reg))
                       & " before=" & integer'image(a_before) & " after=" & integer'image(a_after)
                       & " new=" & integer'image(a_new);
                  if core_live(26) = '1' then art_pend := far2idx(far_reg); end if;   -- Rev. 1.19d (ART_G)
                  if a_new > 0 and core_live(26) = '1' then
                    -- Rev. 1.19: a write by the INJECTOR channel. Unless the
                    -- bench asked for it itself, it must be the canary's plant:
                    -- exactly its one bit, into a frame that was clean.
                    assert tb_axi_expect = '1' or (a_new = 1 and a_before = 0
                           and far2idx(far_reg) = can_idx and a_w = can_word and a_b = can_bit)
                      report "FAIL: injector-channel write is not a clean canary plant: frame idx "
                           & integer'image(far2idx(far_reg)) & " word " & integer'image(a_w) & " bit "
                           & integer'image(a_b) & ", new wrong bits " & integer'image(a_new)
                           & ", wrong bits before " & integer'image(a_before)
                      severity failure;
                    if tb_axi_expect = '0' then inj_plants <= inj_plants + 1; end if;
                  elsif a_new > 0 then
                    worse_commits <= worse_commits + 1;
                    assert AUDIT_WARN_G or audit_soft = '1'
                      report "FAIL: write-back made frame idx " & integer'image(far2idx(far_reg))
                           & " (far " & integer'image(far_reg) & ") WORSE: " & integer'image(a_new)
                           & " bit(s) that were correct are now wrong, first at word "
                           & integer'image(a_w) & " bit " & integer'image(a_b)
                           & " (wrong bits before " & integer'image(a_before)
                           & ", after " & integer'image(a_after) & ")"
                      severity failure;
                    report "AUDIT WORSE (counted): frame idx " & integer'image(far2idx(far_reg))
                         & " " & integer'image(a_new) & " new wrong bit(s), first at word "
                         & integer'image(a_w) & " bit " & integer'image(a_b);
                  elsif a_after = a_before and a_before > 0 then
                    noop_commits <= noop_commits + 1;   -- rewritten as found, still wrong
                  end if;
                  for wi in 0 to WPF-1 loop
                    mem(far2idx(far_reg))(wi) := wf_buf(wi);
                  end loop;
                  -- hit-storm stimulus: the upset is back the moment it has been
                  -- "corrected" - visible on every pass, never removed, and the
                  -- scrubber writes every time (so mark-and-skip never engages)
                  if storm_on = '1' and far2idx(far_reg) = STORM_FRAME then
                    mem(STORM_FRAME)(STORM_WORD) := golden(STORM_FRAME)(STORM_WORD) xor STORM_MASK;
                  end if;
                  if storm2 = '1' and far2idx(far_reg) = STORM_FRAME and core_live(26) = '0' then
                    storm2_pend := true;                -- Rev. 1.20: back at the end of this sweep
                  end if;
                  if core_live(26) = '1' then           -- Rev. 1.19: injector / canary writes apart
                    inj_commits <= inj_commits + 1;
                    if a_new = 0 and a_after < a_before then inj_restores <= inj_restores + 1; end if;
                  else
                    wr_commits <= wr_commits + 1;
                  end if;
                  count_dirty;
                  report "ENGINE: FDRI commit to frame idx " & integer'image(far2idx(far_reg))
                         & " (far " & integer'image(far_reg) & ")";
                  for wi in 0 to WPF-1 loop
                    diff := mem(far2idx(far_reg))(wi) xor golden(far2idx(far_reg))(wi);
                    if diff /= conv_std_logic_vector(0,BW) then
                      report "ENGINE: DIFF w=" & integer'image(wi)
                             & " raw=" & integer'image(conv_integer(wraw(wi)(23 downto 0)))
                             & " gold=" & integer'image(conv_integer(golden(far2idx(far_reg))(wi)(23 downto 0)));
                    end if;
                  end loop;
                end if;
              end if;
              if wr_words <= 0 then
                st := PARSE; lastreg := -1; payload := 0;
              end if;
            end if;
        end case;
      end if;
    end if;
  end process;

  -- progress monitor: report DUT diagnostic state changes (bounded)
  mon: process(clk)
    variable last_d : std_logic_vector(7 downto 0) := (others=>'U');
    variable last_p : std_logic_vector(7 downto 0) := (others=>'U');
    variable n : integer := 0;
  begin
    if rising_edge(clk) and n < 400 then
      if scrub_diag /= last_d then
        report "MON t=" & time'image(now) & " sm_state=" & integer'image(conv_integer(scrub_diag(4 downto 1)))
               & " ec_busy=" & std_logic'image(scrub_diag(5))
               & " fifo_empty=" & std_logic'image(scrub_diag(6))
               & " fifo_rd=" & std_logic'image(scrub_diag(7));
        last_d := scrub_diag; n := n+1;
      end if;
      if pcalc_dbg /= last_p then
        report "MON t=" & time'image(now) & " pcalc_state=" & integer'image(conv_integer(pcalc_dbg(2 downto 0)))
               & " start_ec=" & std_logic'image(pcalc_dbg(5))
               & " ec_done=" & std_logic'image(pcalc_dbg(6))
               & " sh_busy=" & std_logic'image(pcalc_dbg(7));
        last_p := pcalc_dbg; n := n+1;
      end if;
    end if;
  end process;

  -- ==========================================================================
  -- Stimulus & checker
  -- ==========================================================================
  check: process
    variable wc0 : natural;
    variable t_wd : time;
    -- Rev. 1.18 (sections 9..13)
    variable wd_f0   : std_logic_vector(2 downto 0);
    variable wd_p0   : std_logic_vector(3 downto 0);
    variable wd_g0   : std_logic;
    variable wd_n    : integer;
    variable wd_ok   : boolean;
    constant WD_MAX_C : integer := work.scrubber_ip_pkg.wd_max_fires_c;
    -- Rev. 1.20b (section 18): production timeout -> preloads; otherwise the
    -- scaled run (-gWD_TIMEOUT_G=2684355 = 2**28/100: the bench canary's
    -- 200 us op timeout is the silicon 20 ms on that scale), no preloads
    constant WD_PROD18 : boolean := WD_TIMEOUT_G > 10000000;
    constant T18       : time    := WD_TIMEOUT_G * 10 ns;     -- one timeout (silicon 2.68 s)
    constant T18_FIRE  : time    := (WD_TIMEOUT_G / 268) * 10 ns * 350;    -- 3.5 s on that scale
    constant T18_ESC   : time    := (WD_TIMEOUT_G / 268) * 10 ns * 2000;   -- 20 s on that scale
    constant WD_RECOVER_C : integer := 15;    -- Rev. 1.20: scrubber_ip wd_recover_sweeps_c
    variable s16_n, s16_w0 : integer;         -- Rev. 1.20 sections 16, 17
    variable s18_t0, s18_tp, s18_per : time;  -- Rev. 1.20b section 18
    variable s18_d0, s18_c0, s18_sw : integer;
    variable s18_p0 : std_logic_vector(3 downto 0);
    variable s16_t : time;
    variable t_storm, t_hold : time;
    variable wc1 : natural;
    -- Rev. 1.17 bench hardening
    variable w0, n0      : integer;
    variable wd_expected : integer := 0;      -- watchdog fires this bench asked for
    variable s15_f0      : integer;           -- Rev. 1.19 section 15
    variable xfail_worse : integer := 0;      -- worse write-backs inside XFAIL sections
    variable xfail_n, xpass_n : integer := 0;
    impure function sec(n : integer) return boolean is
    begin
      return SECTION_G = 0 or SECTION_G = n;
    end function;
    procedure inject(f, w : integer; m : std_logic_vector(31 downto 0)) is
    begin
      inj_frame <= f; inj_word <= w; inj_mask <= m;
      inj_req <= '1';
      wait until inj_ack = '1' for 1 us;
      assert inj_ack='1' report "inject ack timeout" severity failure;
      inj_req <= '0';
      wait until rising_edge(clk);
    end procedure;
    procedure wait_clean(timeout : time; tag : string) is
      variable t0 : time;
    begin
      t0 := now;
      while frames_dirty /= 0 loop
        wait for 10 us;
        assert (now - t0) < timeout
          report "TIMEOUT waiting for correction: " & tag severity failure;
      end loop;
      report "PASS: " & tag & " corrected (t=" & time'image(now) & ")";
    end procedure;
    -- as wait_clean, but a timeout is the caller's business
    procedure wait_clean_or(timeout : time) is
      variable t0 : time;
    begin
      t0 := now;
      while frames_dirty /= 0 and (now - t0) < timeout loop
        wait for 10 us;
      end loop;
    end procedure;
    -- scan-position marker: the Frame-ECC FAR output shows v (the frame being
    -- streamed is then v-1)
    procedure wait_far(v : integer; tag : string) is
      variable t0 : time;
    begin
      t0 := now;
      loop
        wait until rising_edge(clk);
        exit when conv_integer(fecc_far) = idx2far(v);   -- Rev. 1.17b: v is a frame index
        assert (now - t0) < 3 ms report "scan never reached FAR " & integer'image(v) & ": " & tag severity failure;
      end loop;
    end procedure;
    procedure wait_busy(tag : string) is
    begin
      if pcalc_dbg(7) /= '1' then wait until pcalc_dbg(7) = '1' for 3 ms; end if;
      assert pcalc_dbg(7) = '1' report "episode never started: " & tag severity failure;
    end procedure;
    -- Rev. 1.17 (audit 7.2 item 4): the old "mid-correction" checks keyed on
    -- scrub_diag(4), which had long since become bit 0 of the correction-done
    -- counter - the second upset landed 30 ns AFTER the first frame's commit.
    -- Every mid-episode stimulus now proves where it landed: handler busy and
    -- not one write-back since the first upset.
    procedure assert_mid(cnt0 : natural; tag : string) is
    begin
      assert pcalc_dbg(7) = '1' and wr_commits = cnt0
        report "FAIL: " & tag & " did NOT land mid-episode (handler busy = " & std_logic'image(pcalc_dbg(7))
             & ", write-backs since the first upset: " & integer'image(wr_commits - cnt0) & ")"
        severity failure;
    end procedure;
    -- bench repair + raw reset between destructive checks: device golden,
    -- golden store rebuilt from it, skip / storm / streak state gone
    procedure restart(tag : string) is
    begin
      hold_corr <= '0'; storm_on <= '0'; tb_hang <= '0'; audit_soft <= '0'; tb_freeze <= '0';
      tb_inj_req <= '0'; wd_fault <= (others => '0');
      storm2 <= '0'; hs_sel <= '0'; wd_inj_near <= '0';   -- Rev. 1.20
      tb_hang_g <= '0';                                     -- Rev. 1.20b
      -- Rev. 1.19: canary off, its bit out of the device, model faults off
      blind_mode <= 0; tb_inhibit <= '0'; tb_axi_start <= '0'; tb_axi_expect <= '0';
      tb_can_en <= '0'; tb_rdy <= '1';
      for i in 1 to 4 loop wait until rising_edge(clk); end loop;
      if can_s0(3) = '1' or can_s0(7) = '1' then
        wait until can_s0(3) = '0' and can_s0(7) = '0' for 3 ms;
      end if;
      assert can_s0(3) = '0' and can_s0(7) = '0'
        report "restart: the canary did not come to rest with its bit out (" & tag & ")" severity failure;
      can_idx <= 20; can_word <= 33; can_bit <= 7; can_ok <= '1';
      heal_req <= '1';
      wait until heal_ack = '1' for 1 us;
      assert heal_ack = '1' report "heal ack timeout" severity failure;
      heal_req <= '0';
      reset <= '1'; skip_clr <= '1';
      wait for 100 ns;
      reset <= '0';
      wait until rising_edge(clk);
      skip_clr <= '0';
      wait until scrub_diag(0) = '1' for 5 ms;
      assert scrub_diag(0) = '1' report "restart: golden-parity init never completed (" & tag & ")" severity failure;
      wc0 := wr_commits;
      wait for 200 us;                       -- two or three clean passes
      assert wr_commits = wc0 and frames_dirty = 0 and self_fault = '0' and skip_seen = '0'
        report "restart: device not quiet after heal + reset (" & tag & ")" severity failure;
      report "---- " & tag & " (restart at t=" & time'image(now) & ")";
    end procedure;
    -- take the watchdog to within 200 us of whichever limit applies (production
    -- timeout only; with a short WD_TIMEOUT_G the counters get there unaided)
    procedure wd_kick is
    begin
      if WD_TIMEOUT_G > 60000 then           -- Rev. 1.18: three preloads, 20000 cycles apart
        wd_near <= '1';
        wait until rising_edge(clk); wait until rising_edge(clk);
        wd_near <= '0';
      end if;
    end procedure;
    -- Rev. 1.18: wait for the watchdog fire counter to move
    procedure wd_wait_fire(tmo : time; fired : out boolean) is
      variable f : std_logic_vector(2 downto 0);
    begin
      f := core_live(2 downto 0);
      wait until core_live(2 downto 0) /= f for tmo;
      fired := core_live(2 downto 0) /= f;
    end procedure;
    -- ... and for the next completed sweep (the heartbeat)
    procedure wd_wait_sweep(tmo : time; tag : string) is
      variable p : std_logic_vector(3 downto 0);
    begin
      p := pass_count;
      wait until pass_count /= p for tmo;
      assert pass_count /= p report "FAIL: " & tag & ": no completed sweep within " & time'image(tmo) severity failure;
    end procedure;
    -- Rev. 1.19 canary helpers (section 14)
    variable ip0, ir0, ic0, cp0 : integer;
    variable g0 : std_logic_vector(9 downto 0);
    impure function csub(n : integer) return boolean is
    begin
      return CAN_SUB_G = 0 or CAN_SUB_G = n;
    end function;
    impure function c_pass return integer is begin return conv_integer(can_s0(31 downto 16)); end function;
    impure function c_last return integer is begin return conv_integer(can_s0(15 downto 12)); end function;
    impure function c_miss return integer is begin return conv_integer(can_s0(11 downto 8)); end function;
    impure function c_lat  return integer is begin return conv_integer(can_s2(31 downto 13)); end function;
    impure function c_state return string is
    begin
      return "passes " & integer'image(c_pass) & ", last verdict " & integer'image(c_last)
           & ", consecutive misses " & integer'image(c_miss) & ", canary_fail=" & std_logic'image(can_fail)
           & ", planted=" & std_logic'image(can_s0(3)) & ", dirty frames " & integer'image(frames_dirty);
    end function;
    procedure can_wait_pass(n : integer; tmo : time; tag : string) is
      variable p0 : integer; variable t0 : time;
    begin
      p0 := c_pass; t0 := now;
      while c_pass < p0 + n loop
        wait for 5 us;
        assert (now - t0) < tmo
          report "FAIL: " & tag & ": " & integer'image(c_pass - p0) & " of " & integer'image(n)
               & " canary passes within " & time'image(tmo) & " (" & c_state & ")" severity failure;
      end loop;
    end procedure;
    procedure can_wait_plant(tag : string) is
      variable p0 : integer;
    begin
      p0 := inj_plants;
      wait until inj_plants /= p0 for 3 ms;
      assert inj_plants /= p0 report "FAIL: " & tag & ": no canary plant within 3 ms (" & c_state & ")" severity failure;
    end procedure;
    procedure can_wait_idle is
    begin
      if can_s0(7) = '1' or can_s0(3) = '1' then wait until can_s0(7) = '0' and can_s0(3) = '0' for 3 ms; end if;
    end procedure;
    procedure can_ack is
    begin
      sf_ack <= '1';
      wait until rising_edge(clk); wait until rising_edge(clk);
      sf_ack <= '0';
      wait until rising_edge(clk); wait until rising_edge(clk); wait until rising_edge(clk);
    end procedure;
    procedure wait_dirty0(tmo : time; tag : string) is
    begin
      if frames_dirty /= 0 then wait until frames_dirty = 0 for tmo; end if;
      assert frames_dirty = 0
        report "FAIL: " & tag & ": device not clean after " & time'image(tmo) & " (" & c_state & ")" severity failure;
    end procedure;
    -- an injection through the AXI path of the injector core, as lib.tcl does
    -- it: request, wait for the grant, start
    procedure axi_inject(f, w : integer; m : std_logic_vector(31 downto 0)) is
    begin
      tb_axi_far <= conv_std_logic_vector(idx2far(f), FAW);
      tb_axi_word <= conv_std_logic_vector(w, 7); tb_axi_mask <= m;
      tb_axi_expect <= '1';
      tb_inj_req <= '1';
      wait for 20 us;
      tb_axi_start <= '1';
      if axi_busy_s /= '1' then wait until axi_busy_s = '1' for 1 ms; end if;
      assert axi_busy_s = '1' report "FAIL: AXI injection never started - injector deadlock (" & c_state & ")" severity failure;
      tb_axi_start <= '0';
      wait until axi_busy_s = '0' for 1 ms;
      assert axi_busy_s = '0' report "FAIL: AXI injection never finished (" & c_state & ")" severity failure;
      tb_inj_req <= '0';
      wait for 1 us;
      tb_axi_expect <= '0';
    end procedure;
    -- XFAIL sections (see EXPECT_ALG_FIX)
    procedure xfail_begin is
    begin
      w0 := worse_commits;
      if not EXPECT_ALG_FIX then audit_soft <= '1'; end if;
      wait until rising_edge(clk);
    end procedure;
    procedure xfail_end(tag : string) is
    begin
      -- with or without the algorithm fix the scrubber must not be left
      -- writing: clean, or given up (skip), but quiet
      wc1 := wr_commits;
      wait for 1 ms;
      assert wr_commits = wc1
        report "FAIL: " & tag & ": write-backs still running (" & integer'image(wr_commits - wc1)
             & " in the last ms, frames_dirty=" & integer'image(frames_dirty) & ", skip="
             & std_logic'image(skip_seen) & ")" severity failure;
      assert self_fault = '0'
        report "FAIL: " & tag & ": ended in the hit-storm self-fault instead of a clean device or a skip"
        severity failure;
      if EXPECT_ALG_FIX then
        -- the audit was hard all along: getting here means no write made a frame worse
        report "PASS: " & tag & ": no write-back made a frame worse (frames_dirty="
             & integer'image(frames_dirty) & ", skip=" & std_logic'image(skip_seen) & ")";
      elsif worse_commits > w0 then
        xfail_n := xfail_n + 1;
        xfail_worse := xfail_worse + (worse_commits - w0);
        report "XFAIL (known: audit D2, needs the algorithm fix): " & tag & ": "
             & integer'image(worse_commits - w0) & " write-back(s) made a frame WORSE; then frames_dirty="
             & integer'image(frames_dirty) & ", skip=" & std_logic'image(skip_seen);
      else
        xpass_n := xpass_n + 1;
        report "XPASS: " & tag & ": no write-back made a frame worse - is the algorithm fix in? "
             & "Then run with -gEXPECT_ALG_FIX=true and make that the default.";
      end if;
      audit_soft <= '0';
    end procedure;
  begin
    reset <= '1'; wait for 100 ns; reset <= '0';

    wait until scrub_diag(0) = '1' for 5 ms;
    assert scrub_diag(0)='1' report "golden-parity init never completed" severity failure;
    report "PASS: golden-parity initialization complete (t=" & time'image(now) & ")";

    wait for 300 us;
    assert wr_commits = 0 report "FALSE POSITIVE: write-back during clean scan" severity failure;
    report "PASS: clean scan, no false positives";

    if sec(1) then
    inject(5, 10, x"00000008");
    wait_clean(3 ms, "single-bit (frame 5, word 10, bit 3)");

    inject(9, 10, x"00000030");
    wait_clean(3 ms, "adjacent double-bit (frame 9, word 10, bits 4-5) via 2-D code");

    inject(PAIR_A, 3, x"00000001");
    inject(PAIR_A + S_TB, 7, x"00000002");
    wait_clean(4 ms, "two frames same subgroup (PAIR_A & PAIR_A+S)");

    -- column-LAST frame (idx 35 = FAR 0x23, last minor of col0): at its
    -- SYNDROMEVALID pulse the FAR has already jumped to col1's base, so plain
    -- FAR-1 attribution fails; the measured-geometry lookup must resolve it.
    inject(C0-1, 10, x"00000008");
    wait_clean(4 ms, "COLUMN-LAST frame (last minor of col0) single-bit");

    -- first frame of the second column (idx 36 = FAR 0x80): exercises
    -- cross-column addressing on the correction write path.
    inject(C0, 20, x"00000030");
    wait_clean(4 ms, "cross-column frame (first frame of col1) adjacent double-bit");

    -- S-specific capability: a run of S ADJACENT frames upset at once - every
    -- frame lands in a distinct subgroup, so all are parity-reconstructable.
    -- (At S=2 this pattern would put two frames in each subgroup.)
    if S_TB >= 4 then
      inject(20, 11, x"00000010");
      inject(21, 22, x"00000100");
      inject(22, 33, x"00001000");
      inject(23, 44, x"00010000");
      wait_clean(6 ms, "FOUR adjacent frames (20..23) simultaneously - S=4 capability");
    end if;

    -- ==== golden-store upset (2026 hardening) ============================
    -- Flip one stored data bit in the golden parity BRAM: column 1, subgroup-0
    -- bank, word 50 (mem addr 1*101+50). The next scan pass over column 1
    -- reads golden while accumulating calc parity, the byte-parity check
    -- fires, the pass is poisoned and `initialized` drops - the full golden
    -- re-init then rebuilds the store from the (clean) frames. No frame is
    -- ever written: the upset heals with zero corrections.
    wc0 := wr_commits;
    gm_mask <= x"000000020";  -- data bit 5 of word 50, column 1's slot
    gm_addr <= GM1 + 50;      -- column 1's slot, word 50
    gm_hit  <= '1';
    wait until rising_edge(clk);
    wait until rising_edge(clk);
    gm_hit  <= '0';
    wait until scrub_diag(0) = '0' for 40 ms;
    assert scrub_diag(0) = '0'
      report "golden-store upset never detected (initialized never dropped)" severity failure;
    report "PASS: golden-store upset detected on scan pass - re-init triggered (t=" & time'image(now) & ")";
    wait until scrub_diag(0) = '1' for 10 ms;
    assert scrub_diag(0) = '1' report "golden re-init never completed" severity failure;
    assert wr_commits = wc0
      report "unexpected frame write-back during golden-upset handling" severity failure;
    report "PASS: golden re-init complete, no spurious frame writes";
    -- and the 2-D machinery still works on the rebuilt golden store:
    inject(37, 60, x"00000800");
    wait_clean(6 ms, "post-golden-re-init single-bit (frame 37, col 1)");

    -- ==== TMR fault injection (2026 hardening) ===========================
    -- Flip copy A of the TMR'd registers (pcalc `initialized`, handler's two
    -- syndrome-memory indices) while the scrubber is quietly scanning. The
    -- majority vote must mask the flip (no init drop, no false activity) and
    -- the feedback voter heals the copy within a cycle.
    wc0 := wr_commits;
    tmr_flip <= '1';
    wait until rising_edge(clk); wait until rising_edge(clk);
    tmr_flip <= '0';
    wait for 50 us;
    assert scrub_diag(0) = '1'
      report "TMR flip caused an initialized drop (vote failed to mask)" severity failure;
    assert wr_commits = wc0
      report "TMR flip caused frame write-back activity" severity failure;
    report "PASS: TMR flip at rest masked by majority vote (no disturbance)";

    -- and again in the middle of an error-handling episode: inject, flip
    -- while detection/handling is in flight, and require normal correction.
    inject(6, 42, x"00000080");
    wait for 30 us;
    tmr_flip <= '1';
    wait until rising_edge(clk); wait until rising_edge(clk);
    tmr_flip <= '0';
    wait_clean(6 ms, "single-bit (frame 6) corrected with TMR flip mid-episode");

    -- 2026-09-03: the two checks above pass with the voters BYPASSED (generic
    -- tmr_enable=false): the at-rest flip lands on indices that the next
    -- episode resets, and the mid-episode flip lands in a single-entry
    -- episode where sm_last is never consulted. A check that cannot fail is
    -- not a test. This one stores TWO entries in one group and lands the flip
    -- at several points after the handler goes busy - in store, in the parity
    -- pass, in correction - so a wrong index has consequences. It must fail
    -- with tmr_enable=false (verified: it does) and pass with it true.
    for k in 1 to 5 loop
      inject(PAIR_A, 3, x"00000100");
      inject(PAIR_A + S_TB, 7, x"00000200");
      wait until pcalc_dbg(7) = '1' for 2 ms;       -- handler busy: episode started
      assert pcalc_dbg(7) = '1' report "TMR-multi: episode never started" severity failure;
      case k is
        when 1 => wait for 300 ns;
        when 2 => wait for 2 us;
        when 3 => wait for 8 us;
        when 4 => wait for 25 us;
        when others => wait for 60 us;
      end case;
      tmr_flip <= '1';
      wait until rising_edge(clk); wait until rising_edge(clk);
      tmr_flip <= '0';
      wait_clean(6 ms, "TMR flip #" & integer'image(k) & " inside a two-entry episode: both frames corrected");
    end loop;
    report "PASS: TMR discriminating check (two-entry episode, five flip points)";

    -- ==== watchdog self-reset (2026 hardening) ===========================
    -- Starve the parity calculator's arbiter request: scan passes stop
    -- completing, the progress watchdog must fire, soft-reset the core, and
    -- recovery is the normal boot path (golden re-init) once the hang clears.
    -- Rev. 1.17 (audit D9): the DUT now carries the PRODUCTION timeout (2**28
    -- cycles; the bench used to override it with 20000, which is why a counter
    -- that could not hold 2**28 went unnoticed). The hang is held for 100 us
    -- of real silence, then sim_wd_near puts the counter 20000 cycles short of
    -- the limit: the compare, the fire and the recovery are the production
    -- path, only the 2.7 s of counting in between is skipped. If the counter
    -- cannot hold the timeout this fails (range error, or no fire).
    tb_hang <= '1';
    if WD_TIMEOUT_G > 20000 then
      wait for 100 us;
      assert scrub_diag(0) = '1'
        report "watchdog fired within 100 us although its timeout is " & integer'image(WD_TIMEOUT_G)
             & " cycles" severity failure;
    end if;
    t_wd := now;
    wd_kick;
    wait until scrub_diag(0) = '0' for 2 ms;
    assert scrub_diag(0) = '0'
      report "FAIL: watchdog never fired on a starved scrubber (wd_timeout_cycles = "
           & integer'image(WD_TIMEOUT_G) & ")" severity failure;
    assert (now - t_wd) > 150 us
      report "watchdog fired " & time'image(now - t_wd) & " after the hang/preload - expected ~200 us (20000 cycles)"
      severity failure;
    wd_expected := wd_expected + 1;
    -- NOTE: scrub_diag is cleared by core_reset, so this dip only proves the
    -- watchdog asserted its recovery reset - it does NOT prove anything about
    -- golden. Time how long init stays low to tell the two apart:
    --   ~16 cycles  -> golden PRESERVED across the soft reset (correct)
    --   ~74 us      -> a full golden re-init ran (the 2026-09-01 defect: it
    --                  re-learns any uncorrected upset as golden)
    t_wd := now;
    tb_hang <= '0';
    wait until scrub_diag(0) = '1' for 5 ms;
    assert scrub_diag(0) = '1' report "core never recovered after watchdog" severity failure;
    assert (now - t_wd) < 5 us
      report "watchdog reset triggered a FULL GOLDEN RE-INIT (" & time'image(now - t_wd)
           & ") - golden must be preserved across a soft reset" severity failure;
    report "PASS: watchdog fired (timeout " & integer'image(WD_TIMEOUT_G)
           & " cycles), core recovered with golden PRESERVED (down " & time'image(now - t_wd) & ")";
    inject(8, 55, x"00000400");
    wait_clean(6 ms, "post-watchdog single-bit (frame 8)");

    -- ==== repeat error, same frame (silicon 2026-08-29 finding) ==========
    -- On silicon builds 4-5 the FIRST error in a frame corrects but every
    -- SUBSEQUENT error in the same frame loops uncorrected. Reproduce here.
    inject(17, 40, x"00000100");
    wait_clean(4 ms, "repeat-check: first error (frame 17)");
    wait for 200 us;
    inject(17, 70, x"00002000");
    wait_clean(4 ms, "repeat-check: SECOND error same frame (frame 17)");
    wait for 200 us;
    inject(17, 40, x"00000001");
    wait_clean(4 ms, "repeat-check: THIRD error same frame (frame 17)");

    -- ==== bit flips DURING a correction episode ==========================
    -- The question the hardware cannot yet answer: what happens if an upset
    -- lands while the corrector is mid-episode?
    -- Rev. 1.17: placed by handler-busy (pcalc_dbg(7)), by the scan position
    -- (FAR) and by the algorithm's ICAP request (core_live(5)); every landing
    -- is asserted (assert_mid). The same-SUBGROUP variant of (a) is a known
    -- mis-correction and lives in the XFAIL section below.
    report "---- mid-correction injection experiments ----";

    -- (a) second upset in a DIFFERENT frame of ANOTHER subgroup, after the
    -- detecting pass has read that frame and before the compare pass does
    wc0 := wr_commits;
    inject(5, 10, x"00000008");
    wait_busy("(a)");
    wait_far(30, "(a)");                  -- detecting pass is past frame 22
    inject(22, 30, x"00000040");          -- 5 and 22: different subgroups for S = 2, 4, 8
    assert_mid(wc0, "(a) upset in another frame");
    wait_clean(8 ms, "MID-EPISODE upset in another frame, other subgroup (both corrected)");

    -- (a2) the same, landing while the correction write-back is in flight
    wc0 := wr_commits;
    inject(5, 10, x"00000008");
    if core_live(5) = '1' then wait until core_live(5) = '0' for 100 us; end if;  -- merge fix: request of the PREVIOUS episode
    if core_live(5) /= '1' then wait until core_live(5) = '1' for 3 ms; end if;
    assert core_live(5) = '1' report "correction write never requested (a2)" severity failure;
    inject(22, 30, x"00000040");
    assert_mid(wc0, "(a2) upset in another frame during the write-back");
    wait_clean(8 ms, "MID-WRITE upset in another frame (both corrected)");

    -- (b) second upset in the SAME frame, between its detection and the
    -- compare pass: both bits are in the parity difference
    wc0 := wr_commits;
    inject(9, 15, x"00000010");
    wait_busy("(b)");
    wait_far(30, "(b)");
    inject(9, 70, x"00000200");           -- same frame, while it is being handled
    assert_mid(wc0, "(b) second upset in the same frame");
    wait_clean(8 ms, "MID-EPISODE second upset in the SAME frame");

    -- (b2) the same, landing while that frame's write-back is in flight
    wc0 := wr_commits;
    inject(9, 15, x"00000010");
    if core_live(5) = '1' then wait until core_live(5) = '0' for 100 us; end if;  -- merge fix: request of the PREVIOUS episode
    if core_live(5) /= '1' then wait until core_live(5) = '1' for 3 ms; end if;
    assert core_live(5) = '1' report "correction write never requested (b2)" severity failure;
    inject(9, 70, x"00000200");
    assert_mid(wc0, "(b2) second upset in the same frame during the write-back");
    wait_clean(8 ms, "MID-WRITE second upset in the SAME frame");

    -- (c) golden-store upset (another column's slot) while a correction is in
    -- flight. The episode completes against the intact column-0 reference;
    -- the corrupt word is found on the next pass over column 1 and the store
    -- is rebuilt from a clean device. (A golden upset in the SAME column as a
    -- pending frame upset is audit D6: section 5.)
    -- Rev. 1.17b: needs the two columns in DIFFERENT golden slots (the hook
    -- hits one slot of every memory). GEOM_G=1 has both in slot 0: there the
    -- stimulus is section 5's case (golden upset in the pending frame's own
    -- column), which is checked there.
    if GM0 /= GM1 then
      wc0 := wr_commits;
      inject(13, 44, x"00000004");
      wait_busy("(c)");
      gm_mask <= x"000000040"; gm_addr <= GM1 + 50; gm_hit <= '1';
      wait until rising_edge(clk); wait until rising_edge(clk);
      gm_hit <= '0';
      assert_mid(wc0, "(c) golden-store upset");
      -- the poisoned pass must be discarded and golden rebuilt; the frame error
      -- must still be gone by the end of it
      wait until scrub_diag(0) = '0' for 20 ms;
      wait until scrub_diag(0) = '1' for 20 ms;
      assert scrub_diag(0) = '1' report "no recovery after mid-correction golden upset" severity failure;
      wait_clean(20 ms, "MID-EPISODE golden-store upset (recovered)");
    else
      report "SKIP: (c) mid-episode golden-store upset - both modelled columns share a golden slot at GEOM_G=1 (covered at GEOM_G=0)";
    end if;
    report "PASS: all mid-correction interleavings handled, each landing verified";
    -- Rev. 1.13 mark-and-skip must never fire in a run where every episode
    -- ends in a correction write
    assert skip_seen = '0' report "FAIL: beyond-capacity skip fired in a clean run" severity failure;
    report "PASS: mark-and-skip stayed quiet";

    -- ==== hit-storm self-check (Rev. 1.16) ===============================
    -- (b) nothing above - single, double, two-frame, mid-correction, golden
    -- re-init, watchdog recovery, all injected back to back - may have looked
    -- like a storm.
    assert self_fault = '0'
      report "FAIL: hit-storm self-fault raised by the legitimate checks above" severity failure;
    wait for 300 us;                       -- a few clean passes
    -- (b) a burst: sixteen frames upset at once, eight in each column.
    -- Rev. 1.17: at every S. It used to be skipped at S=4, where frame 52 was
    -- mis-written with ~1200 bits - audit D1, the parity calculator, not S.
    -- Sixteen single-bit frames are sixteen write-backs, no more.
    wc0 := wr_commits;
    for k in 0 to 7 loop
      inject(20 + k, 11 + k, x"00000010");
      inject(50 + k, 30 + k, x"00000100");
    end loop;
    wait_clean(20 ms, "hit-storm (b): SIXTEEN simultaneous single-bit frames");
    wait for 300 us;
    assert self_fault = '0'
      report "FAIL: hit-storm self-fault raised by a 16-frame burst" severity failure;
    assert wr_commits - wc0 = 16
      report "FAIL: 16-frame burst took " & integer'image(wr_commits - wc0)
           & " write-backs, expected 16 (one per frame)" severity failure;
    report "PASS: 16-frame burst at S=" & integer'image(S_TB) & ": 16 write-backs, none made a frame worse";
    -- (a) the storm: one upset that is back after every correction. The flag
    -- must rise, and it must take HIT_STORM_G write-backs to get there - not
    -- a handful (a trigger-happy detector) and not twice as many.
    wc0 := wr_commits;
    storm_on <= '1';
    inject(STORM_FRAME, STORM_WORD, STORM_MASK);
    t_storm := now;
    if self_fault /= '1' then wait until self_fault = '1' for 30 ms; end if;
    assert self_fault = '1'
      report "FAIL: hit-storm NOT flagged - an upset re-detected and rewritten for "
           & time'image(now - t_storm) & " (" & integer'image(wr_commits - wc0)
           & " write-backs) raised no self-fault" severity failure;
    t_storm := now - t_storm;
    report "PASS: hit-storm (a) self-fault raised after " & time'image(t_storm) & ", "
         & integer'image(wr_commits - wc0) & " write-backs (limit " & integer'image(HIT_STORM_G) & ")";
    assert (wr_commits - wc0) >= HIT_STORM_G - 1 and (wr_commits - wc0) <= HIT_STORM_G + 1
      report "FAIL: hit-storm flag after " & integer'image(wr_commits - wc0)
           & " write-backs, expected " & integer'image(HIT_STORM_G) severity failure;
    -- the conservative half: once flagged the scrubber stops writing, and the
    -- flag is sticky although every pass is now quiet
    wait for 100 us;                       -- let an episode in flight finish
    wc1 := wr_commits;
    wait for 1 ms;
    assert wr_commits = wc1
      report "FAIL: scrubber kept writing after the hit-storm self-fault" severity failure;
    assert frames_dirty = 1 report "FAIL: storm upset vanished while inhibited" severity failure;
    assert self_fault = '1' report "FAIL: hit-storm self-fault cleared itself" severity failure;
    report "PASS: hit-storm self-fault is sticky and write-backs are inhibited";
    -- acknowledge with the cause still present: the flag drops, the scrubber
    -- goes straight back to work (and would be flagged again)
    sf_ack <= '1'; wait until rising_edge(clk); wait until rising_edge(clk); sf_ack <= '0';
    wait until rising_edge(clk); wait until rising_edge(clk);
    assert self_fault = '0' report "FAIL: self_fault_ack did not clear the flag" severity failure;
    wait for 500 us;
    assert wr_commits > wc1 report "FAIL: corrections not re-enabled by the acknowledge" severity failure;
    -- remove the cause: the next write-back sticks and the scrubber carries on
    storm_on <= '0';
    wait_clean(6 ms, "hit-storm: cause removed after acknowledge, upset");
    wait for 300 us;
    assert self_fault = '0' report "FAIL: hit-storm flag back although the cause is gone" severity failure;
    -- Rev. 1.17: the storm changes the frame at every write-back, so it is not
    -- the "changed nothing" class of mark-and-skip (D8) and must not be
    -- skipped away from under the storm detector
    assert skip_seen = '0'
      report "FAIL: mark-and-skip engaged on the storm stimulus (write-backs that DO change the frame)"
      severity failure;
    -- (b) HOLD_CORRECTION: a held upset is re-seen by the Frame-ECC on every
    -- pass for as long as the storm needed - and that is not a storm
    hold_corr <= '1';
    inject(4, 33, x"00000400");
    wait for t_storm;
    assert frames_dirty = 1 report "hold: upset did not stay planted" severity failure;
    assert self_fault = '0'
      report "FAIL: hit-storm self-fault raised by a HELD upset (HOLD re-capture)" severity failure;
    hold_corr <= '0';
    wait_clean(6 ms, "hit-storm (b): upset held for the storm time, then released,");
    -- Rev. 1.17 (audit D8): nor is it "no progress" - the episodes that HOLD
    -- cut short must not have added up to a skip
    assert skip_seen = '0'
      report "FAIL: mark-and-skip engaged on episodes aborted by HOLD_CORRECTION" severity failure;
    -- (b) beyond capacity: two even-multiplicity frames in one subgroup. The
    -- handler re-enters the episode until mark-and-skip ends it; write-less
    -- episodes are not a storm. (Last: the skip masks column 1 for 5.4 s.)
    wc0 := wr_commits;
    inject(36 + 8, 5, x"00010001");
    inject(36 + 8 + S_TB, 9, x"00100010");
    wait until skip_seen = '1' for 10 ms;
    assert skip_seen = '1' report "beyond-capacity pattern did not engage mark-and-skip" severity failure;
    wait for 1 ms;
    assert self_fault = '0'
      report "FAIL: hit-storm self-fault raised by the beyond-capacity livelock" severity failure;
    assert wr_commits = wc0
      report "FAIL: beyond-capacity pattern was written to (" & integer'image(wr_commits - wc0)
           & " write-backs)" severity failure;
    report "PASS: hit-storm (b) quiet through burst, HOLD re-capture and beyond-capacity skip";
    end if;  -- section 1

    -- ========================================================================
    -- Rev. 1.17 - reproducers of the 2026-11-23 RTL audit as permanent checks.
    -- Each section starts from a healed, re-initialised device (restart).
    -- ========================================================================

    -- ==== section 2: the last column of the scan range, the row ends ========
    -- D1: a compare pass that followed a pass ended by the parity calculator's
    -- end-of-range exit accumulated against a phase-slipped parity address;
    -- every correction in the column holding end_frame_addr wrote ~600-1200
    -- wrong bits. The per-write audit catches the first of them; in addition
    -- each single-frame error here must cost exactly ONE write-back.
    -- D7 / Rev. 1.17b: the device's row end as measured on 2026-11-24 (README
    -- A.1): the last column has 42 frames, FAR HOLDS at the last frame for one
    -- pulse, two all-zero unflagged pad frames follow, and FAR then shows
    -- 0x400000 (top) or 0x800000 (bottom = end of the scan range) - never the
    -- "43rd minor". What this section caught on the way:
    --   Rev. 1.17 (4d6942f)    init sweep waits for FAR 0x401BAA: the bench
    --                          stops at "golden-parity init never completed";
    --   diagnostic patch r117dA init completes, the 43rd frame of the bounded
    --                          pass is the pad frame, its pulse (FAR 0x800000)
    --                          is attributed to "minor 0, no error" and the
    --                          handler drops the group: TIMEOUT on the first
    --                          check below (silicon: bottom column 55 0/8).
    if sec(2) then
      restart("section 2: last column of the scan range and the row end (audit D1, D7, Rev. 1.17b)");
      wc0 := wr_commits;
      inject(C0, 20, x"00000030");
      wait_clean(4 ms, "D1: adjacent double-bit, first frame of the last column");
      assert wr_commits - wc0 = 1
        report "FAIL: D1: first frame of the last column took " & integer'image(wr_commits - wc0) & " write-backs, expected 1" severity failure;
      wc0 := wr_commits;
      inject(60, 5, x"00000001");
      wait_clean(4 ms, "D1: single bit in the last column (idx 60)");
      assert wr_commits - wc0 = 1
        report "FAIL: D1: idx 60 took " & integer'image(wr_commits - wc0) & " write-backs, expected 1" severity failure;
      wc0 := wr_commits;
      inject(NFR-3, 33, x"00000002");
      wait_clean(4 ms, "last column, third frame from the end");
      inject(NFR-2, 12, x"00000100");
      wait_clean(4 ms, "ROW END: next-to-last frame of the range (FAR holds at its successor)");
      inject(NFR-1, 77, x"00004000");
      wait_clean(4 ms, "ROW END: LAST frame of the scan range (end_frame_addr itself)");
      assert wr_commits - wc0 = 3
        report "FAIL: last three frames took " & integer'image(wr_commits - wc0) & " write-backs, expected 3" severity failure;
      -- the check bits of the last two frames (on the device the only cells
      -- those frames have: the silicon vectors 0x401BA8/9 w50)
      inject(NFR-2, 50, x"00000008");
      wait_clean(4 ms, "ROW END: check bit, next-to-last frame");
      inject(NFR-1, 50, x"00000008");
      wait_clean(4 ms, "ROW END: check bit, last frame");
      inject(NFR-1, 50, x"00001000");
      wait_clean(4 ms, "ROW END: overall-parity bit, last frame");
      wc0 := wr_commits;
      inject(NFR-1, 30, x"00000030");
      wait_clean(4 ms, "ROW END: adjacent double-bit in the last frame");
      assert wr_commits - wc0 = 1
        report "FAIL: double-bit in the last frame took " & integer'image(wr_commits - wc0) & " write-backs, expected 1" severity failure;
      -- two frames of one subgroup, the second being the last frame: both
      -- must be seen in ONE view
      wc0 := wr_commits;
      inject(NFR-1 - 2*S_TB, 40, x"00000008");
      inject(NFR-1, 41, x"00000010");
      wait_clean(6 ms, "ROW END: two same-subgroup frames, one of them the last frame");
      assert wr_commits - wc0 = 2
        report "FAIL: same-subgroup pair at the row end took " & integer'image(wr_commits - wc0) & " write-backs, expected 2" severity failure;
      -- S adjacent frames ending with the last frame (one per subgroup)
      wc0 := wr_commits;
      for k in 0 to S_TB-1 loop
        inject(NFR-1-k, 20+k, x"00000004");
      end loop;
      wait_clean(8 ms, "ROW END: S adjacent frames ending with the last frame of the range");
      assert wr_commits - wc0 = S_TB
        report "FAIL: S adjacent frames at the row end took " & integer'image(wr_commits - wc0) & " write-backs, expected S" severity failure;
      -- Rev. 1.17c: an upset in the LAST frame of a column together with
      -- another one in the same column (silicon X3_01, bottom column 53:
      -- 0x401A84 + 0x401AA3 never corrected on r117b - the handler flushed at
      -- the next-to-last frame's pulse and the re-count then dropped every
      -- episode). col0 is a mid-row column at GEOM_G=0 (bottom 54).
      wc0 := wr_commits;
      inject(4, 20, x"00000008");
      inject(C0-1, 20, x"00000008");
      wait_clean(6 ms, "COLUMN END: a frame and the LAST frame of the same column (col0)");
      assert wr_commits - wc0 = 2
        report "FAIL: frame + last frame of col0 took " & integer'image(wr_commits - wc0) & " write-backs, expected 2" severity failure;
      if GEOM_G = 1 then
        -- the row end of the TOP half, inside the range: col0 = top column 55,
        -- then two pad frames, then bottom column 0
        wc0 := wr_commits;
        inject(C0-2, 50, x"00000008");
        wait_clean(4 ms, "TOP ROW END: check bit, next-to-last frame of the half");
        inject(C0-1, 50, x"00000800");
        wait_clean(4 ms, "TOP ROW END: check bit, last frame of the half");
        inject(C0-1, 13, x"00000100");
        wait_clean(4 ms, "TOP ROW END: single bit, last frame of the half");
        inject(C0-1, 30, x"00000030");
        wait_clean(4 ms, "TOP ROW END: adjacent double-bit, last frame of the half");
        assert wr_commits - wc0 = 4
          report "FAIL: top row end: " & integer'image(wr_commits - wc0) & " write-backs, expected 4" severity failure;
        wc0 := wr_commits;
        for k in 0 to S_TB-1 loop
          inject(C0-1-k, 20+k, x"00000004");
        end loop;
        wait_clean(8 ms, "TOP ROW END: S adjacent frames ending with the last frame of the half");
        assert wr_commits - wc0 = S_TB
          report "FAIL: S adjacent frames at the top row end took " & integer'image(wr_commits - wc0) & " write-backs, expected S" severity failure;
        -- last frame of the half and the first frame after the pad frames
        wc0 := wr_commits;
        inject(C0-1, 60, x"00000001");
        inject(C0, 61, x"00000002");
        wait_clean(6 ms, "TOP ROW END: last frame of the half + first frame of the next half");
        assert wr_commits - wc0 = 2
          report "FAIL: frames either side of the pad frames took " & integer'image(wr_commits - wc0) & " write-backs, expected 2" severity failure;
      end if;
      assert worse_commits = 0 and self_fault = '0' and skip_seen = '0'
        report "FAIL: section 2 ended with worse write-backs / self-fault / skip" severity failure;
      report "PASS: row end: one write-back per frame, the last frames of the range are scrubbed (GEOM_G="
           & integer'image(GEOM_G) & ", end_frame_addr=" & integer'image(FAR_END) & ")";
    end if;

    -- ==== sections 3, 4: partial views (audit D2, V3/V4) - XFAIL ============
    -- The correction algorithm trusts the "single frame in this subgroup" flag
    -- of the detecting pass and XORs the whole subgroup parity difference into
    -- that frame. Any erroneous frame the handler did not register is thereby
    -- copied into the frame being corrected. Not fixed on this branch (it is
    -- the algorithm's: fix/alg-veto) - see EXPECT_ALG_FIX.
    if sec(3) then
      -- an upset lands in a same-subgroup frame AFTER the detecting pass
      -- has read it and BEFORE the handler's compare pass does
      restart("section 3: same-subgroup upset between detecting and compare pass (audit V3)");
      xfail_begin;
      wc0 := wr_commits;
      inject(5, 10, x"00000008");
      wait_busy("section 3");
      wait_far(30, "section 3");
      inject(21, 30, x"00000040");        -- 5 and 21: same subgroup for S = 2, 4, 8, 16
      assert_mid(wc0, "section 3 same-subgroup upset");
      wait_clean_or(6 ms);
      xfail_end("same-subgroup upset between detecting and compare pass");
    end if;

    if sec(4) then
      -- the cern0 pattern as captured on silicon (ILA, 2026-11-23): four
      -- frames, two of them with ECC CHECK-bit upsets, of which the handler
      -- sees only the later two (flags withheld until the pass is between the
      -- pairs). Frames 24/25 are parity-written with 8/9's errors folded in;
      -- with the check-bit syndromes that follow the pair rule then issues
      -- write-backs that change nothing, for ever, unless mark-and-skip (D8)
      -- or the algorithm fix ends it.
      restart("section 4: cern0 partial view (audit 4.1, D2/D3)");
      xfail_begin;
      hold_corr <= '1';
      inject(8, 50, x"00000004"); inject(9, 50, x"00000002");
      inject(24, 92, x"08000000"); inject(25, 92, x"08000000");   -- 8/24 and 9/25: same subgroup for S = 2..16
      wait for 200 us;                    -- passes go by with the flags withheld
      wait_far(16, "section 4");              -- a column-0 pass is past frames 8,9, before 24
      hold_corr <= '0';
      wait_clean_or(6 ms);
      xfail_end("cern0 pattern, partial view after HOLD release");
    end if;

    -- ==== section 5: no progress (audit D8) and golden re-init with an upset
    -- present (audit D6) ====================================================
    -- A golden-store parity error forces a full re-init FROM THE DEVICE. With
    -- an upset pending in a frame the rebuilt reference contains it:
    -- golden XOR current = 0 for that subgroup, the parity merge XORs zero,
    -- the frame is written back exactly as read and its Frame-ECC flag
    -- returns on the next pass - for ever.
    --   D6 (documented, NOT fixed): the upset is learned; the scrubber cannot
    --   correct that frame any more. Expected: it stays upset.
    --   D8 (fixed): mark-and-skip counted those no-op write-backs as progress
    --   and never engaged (11 per ms in the audit; with Rev. 1.16 the hit-storm
    --   alarm ended it after 64 and stopped ALL correction). Expected now: at
    --   most three write-backs, none changing a bit, then the column is
    --   skipped, no self-fault, nothing written afterwards.
    if sec(5) then
      restart("section 5: golden re-init with an upset present (audit D6) / no-progress skip (audit D8)");
      wc0 := wr_commits; n0 := noop_commits;
      inject(13, 44, x"00000004");
      gm_mask <= x"000000020"; gm_addr <= GM0 + 44; gm_hit <= '1';   -- column-0 slot, word 44
      wait until rising_edge(clk); wait until rising_edge(clk);
      gm_hit <= '0';
      wait until scrub_diag(0) = '0' for 5 ms;
      assert scrub_diag(0) = '0' report "golden-store upset (column 0) never detected" severity failure;
      wait until scrub_diag(0) = '1' for 10 ms;
      assert scrub_diag(0) = '1' report "golden re-init never completed (section 5)" severity failure;
      assert wr_commits = wc0 and frames_dirty = 1
        report "section 5: frame 13 was written before the re-init - the stimulus missed its window" severity failure;
      t_wd := now;
      if skip_seen /= '1' then wait until skip_seen = '1' for 6 ms; end if;
      assert skip_seen = '1'
        report "FAIL: no-progress livelock NOT ended by mark-and-skip: " & integer'image(wr_commits - wc0)
             & " write-backs (" & integer'image(noop_commits - n0) & " of them changing nothing) in "
             & time'image(now - t_wd) & " after the re-init, self_fault=" & std_logic'image(self_fault)
        severity failure;
      t_hold := now - t_wd;
      wait for 100 us;
      wc1 := wr_commits;
      wait for 1 ms;
      assert wr_commits = wc1 report "FAIL: write-backs continue although the group is skipped" severity failure;
      assert self_fault = '0'
        report "FAIL: a no-progress loop raised the hit-storm self-fault" severity failure;
      assert (wr_commits - wc0) <= 3 and (noop_commits - n0) = (wr_commits - wc0)
        report "FAIL: expected at most 3 write-backs, all no-ops; got " & integer'image(wr_commits - wc0)
             & ", no-ops " & integer'image(noop_commits - n0) severity failure;
      report "PASS: no-progress loop ended by mark-and-skip after " & integer'image(wr_commits - wc0)
           & " write-back(s) that changed nothing (" & time'image(t_hold) & " after the re-init); no self-fault";
      if frames_dirty = 1 then
        report "KNOWN (audit D6, not fixed): golden re-init with an upset present LEARNED it - "
             & "frame 13 is still upset and will stay so; its column is skipped (beyond_capacity)";
      else
        report "NOTE: frame 13 is clean after a golden re-init with the upset present - D6 fixed? "
             & "Update this check's expectation.";
      end if;
    end if;

    -- ==== section 6: hang INSIDE an episode (audit D10) =====================
    -- The watchdog was held off for as long as the handler was busy, so a hang
    -- that begins inside a correction episode was invisible by construction.
    -- Starve the parity calculator after the handler has gone busy: the
    -- episode can never finish. The episode-proof timer (wd_ep_cnt, 4 x the
    -- timeout) must recover it; the frame is then corrected normally.
    if sec(6) then
      restart("section 6: hang inside a correction episode (audit D10)");
      inject(11, 60, x"00000200");
      wait_busy("section 6");
      tb_hang <= '1';
      wait for 300 us;
      assert pcalc_dbg(7) = '1' and frames_dirty = 1 and scrub_diag(0) = '1'
        report "section 6: the stimulus did not produce a hang with the handler busy" severity failure;
      t_wd := now;
      wd_kick;
      wait until scrub_diag(0) = '0' for 2 ms;
      assert scrub_diag(0) = '0'
        report "FAIL: watchdog blind to a hang inside a correction episode (handler busy for "
             & time'image(now - t_wd + 300 us) & ", held off) - audit D10" severity failure;
      -- Rev. 1.18 (d): ... and it is the EPISODE limit that fires (400 us left
      -- on it after the preload; the scan timer, 200 us, is held by the
      -- episode; the absolute limit is 600 us away)
      assert WD_TIMEOUT_G <= 60000 or ((now - t_wd) > 300 us and (now - t_wd) < 500 us)
        report "FAIL: (d) hang inside an episode: fired " & time'image(now - t_wd)
             & " after the preload, not at the episode limit (400 us)" severity failure;
      wd_expected := wd_expected + 1;
      t_wd := now;
      tb_hang <= '0';
      wait until scrub_diag(0) = '1' for 5 ms;
      assert scrub_diag(0) = '1' report "core never recovered after the episode watchdog" severity failure;
      assert (now - t_wd) < 5 us
        report "episode watchdog reset triggered a full golden re-init (" & time'image(now - t_wd) & ")" severity failure;
      report "PASS: episode watchdog fired on a hang with the handler busy; golden preserved";
      wait_clean(6 ms, "post-episode-watchdog single-bit (frame 11)");
    end if;

    -- ==== section 7: TEST_FREEZE (Rev. 1.17) ================================
    -- Two things changed around the freeze on this branch and neither had a
    -- check (the bench never drove test_freeze):
    --   (a) the watchdog can now fire (D9), so a scan parked by software for
    --       longer than the timeout would be "recovered" by a soft reset in
    --       the middle of an injection. test_freeze is a hold-off now.
    --   (b) mark-and-skip evaluates an episode three cycles after it ended
    --       (D8), and the parity calculator re-phases its read counter when a
    --       pass is read again (D1 sibling). An episode interrupted by the
    --       freeze at five different points must end in ONE write-back, none
    --       worse, and no skip. Observed: with the core clock running the
    --       freeze STALLS the episode (handler stays busy), it does not abort
    --       it - so the "forget the streak" clause of mark_skip_p is not
    --       reached by this stimulus, and (b) passes with that clause or the
    --       D1 hunks removed (evidence.sh d8_freeze / d1_only). It is a
    --       regression guard, not a discriminating check.
    -- The core clock is not gated here (clk_free = clk): this is the freeze as
    -- a parked scan, not the mid-correction clock stop of the wrapper.
    if sec(7) then
      restart("section 7: TEST_FREEZE - a commanded silence is not a hang, aborted episodes are not 'no progress'");
      tb_freeze <= '1';
      wait for 100 us;
      wd_kick;                               -- 200 us short of the limit, if nothing clears it
      wait for 600 us;
      assert scrub_diag(0) = '1' and conv_integer(core_live(2 downto 0)) = wd_expected mod 8
        report "FAIL: watchdog fired while the scan was parked by TEST_FREEZE (a commanded silence, not a hang)"
        severity failure;
      tb_freeze <= '0';
      wait for 300 us;                       -- scan resumes; the preload must be gone
      assert scrub_diag(0) = '1' and conv_integer(core_live(2 downto 0)) = wd_expected mod 8
        report "FAIL: watchdog fired after TEST_FREEZE was released" severity failure;
      report "PASS: TEST_FREEZE holds the watchdog off (700 us frozen against 200 us left on the counter)";
      wc0 := wr_commits;
      inject(7, 20, x"00000100");
      wait_busy("section 7 (b)");
      n0 := 0;
      for k in 1 to 5 loop
        wait for k * 3 us;                   -- a different point of the episode each time
        exit when frames_dirty = 0;
        tb_freeze <= '1';
        wait for 30 us;
        report "section 7: freeze #" & integer'image(k) & " handler busy=" & std_logic'image(pcalc_dbg(7))
             & " write-backs so far " & integer'image(wr_commits - wc0) & " dirty=" & integer'image(frames_dirty);
        tb_freeze <= '0';
        n0 := n0 + 1;
        wait until rising_edge(clk);
      end loop;
      assert n0 >= 3
        report "section 7: only " & integer'image(n0) & " freeze(s) landed before the frame was corrected" severity failure;
      assert skip_seen = '0'
        report "FAIL: mark-and-skip counted episodes interrupted by TEST_FREEZE as 'no progress'" severity failure;
      wait_clean(6 ms, "upset whose episode was interrupted by TEST_FREEZE");
      wait for 200 us;
      assert skip_seen = '0' and self_fault = '0' and wr_commits - wc0 = 1
        report "FAIL: after the TEST_FREEZE interruptions: skip=" & std_logic'image(skip_seen) & " self_fault="
             & std_logic'image(self_fault) & " write-backs=" & integer'image(wr_commits - wc0) severity failure;
      report "PASS: episode interrupted " & integer'image(n0) & " times by TEST_FREEZE: no skip, one write-back, none worse";
      -- (c) the same with HOLD_CORRECTION raised inside the episode (up to
      -- four times; observed: the first episode runs to its write-back with
      -- HOLD up - HOLD withholds NEW flags, it does not cut a running episode
      -- short). No skip, corrected. Like (b) a guard, not discriminating: it
      -- passes with the HOLD clause of mark_skip_p removed (evidence.sh d8_hold).
      wc0 := wr_commits;
      inject(27, 61, x"00002000");
      n0 := 0;
      for k in 1 to 4 loop
        exit when frames_dirty = 0;
        wait_busy("section 7 (c)");
        hold_corr <= '1';
        wait for 60 us;
        report "section 7: hold #" & integer'image(k) & " handler busy=" & std_logic'image(pcalc_dbg(7))
             & " write-backs so far " & integer'image(wr_commits - wc0) & " dirty=" & integer'image(frames_dirty);
        hold_corr <= '0';
        n0 := n0 + 1;
        wait until rising_edge(clk);
      end loop;
      wait_clean_or(6 ms);
      wait for 200 us;
      assert skip_seen = '0'
        report "FAIL: mark-and-skip counted episodes cut short by HOLD_CORRECTION as 'no progress' ("
             & integer'image(n0) & " holds, write-backs " & integer'image(wr_commits - wc0) & ", dirty="
             & integer'image(frames_dirty) & ")" severity failure;
      assert frames_dirty = 0 and self_fault = '0'
        report "FAIL: upset not corrected after " & integer'image(n0) & " HOLD_CORRECTION interruptions" severity failure;
      report "PASS: HOLD_CORRECTION raised inside " & integer'image(n0) & " episode(s): no skip, corrected with "
           & integer'image(wr_commits - wc0) & " write-back(s), none worse";
    end if;

    -- ==== section 8: Frame-ECC check bits (bench item c) ====================
    -- Word 50 bits 12:0 are the check bits (ECC_REAL_G): an upset there has a
    -- one-hot syndrome (bit n < 12) or none but the overall parity (bit 12).
    -- Alone in its subgroup each must be repaired by one write-back that
    -- touches nothing else. (What the pair rule makes of two such syndromes
    -- is audit D3 - the algorithm's, see section 4.)
    if sec(8) then
      restart("section 8: single upsets in the ECC check bits of word 50");
      wc0 := wr_commits;
      inject(15, 50, x"00000008");
      wait_clean(4 ms, "check bit 3 (syndrome 0x008 + overall parity), frame 15");
      inject(16, 50, x"00000800");
      wait_clean(4 ms, "check bit 11 (syndrome 0x800 + overall parity), frame 16");
      inject(45, 50, x"00001000");    -- (not idx 40: that one is the masked dynamic frame)
      wait_clean(4 ms, "overall-parity bit 12 (syndrome 0, parity only), frame 45");
      wait for 200 us;
      assert wr_commits - wc0 = 3 and skip_seen = '0' and self_fault = '0'
        report "FAIL: three check-bit upsets took " & integer'image(wr_commits - wc0)
             & " write-backs (expected 3), skip=" & std_logic'image(skip_seen) severity failure;
      report "PASS: single check-bit upsets (bits 3, 11, 12 of word 50): one write-back each, none worse (ECC_REAL_G="
           & boolean'image(ECC_REAL_G) & ")";
    end if;

    -- ==== sections 9..13: Rev. 1.18 watchdog hardening (WD_NOTES.md) ========
    -- Production timeout path only: sim_wd_near leaves 200 us on the scan
    -- timer, 400 us on the episode timer, 1 ms on the absolute limit (Rev. 1.20: was 600 us).
    -- Every check has a variant in evidence.sh that makes it fail.
    --   9  (g) heartbeat, (a) parity_calc_done stuck high
    --   10 (b) injector request: session inside the bound / stuck, (c) grant stuck
    --   11 (e) a stall the soft reset cannot clear: N fires, then unrecoverable
    --   12 (f) stalls the reset does clear: never escalates
    --   13 (h) one faulty replica of the watchdog
    -- ((d), the hang inside an episode, is section 6.)
    if sec(9) and WD_TIMEOUT_G > 60000 then
      restart("section 9 (g): heartbeat - one count per completed sweep, none in a stall");
      wd_f0 := core_live(2 downto 0);
      wd_n := 0; wd_p0 := pass_count;
      for i in 1 to 100 loop
        wait for 10 us;
        if pass_count /= wd_p0 then
          assert conv_integer(pass_count) = (conv_integer(wd_p0) + 1) mod 16
            report "FAIL: (g) sweep count jumped from " & integer'image(conv_integer(wd_p0)) & " to "
                 & integer'image(conv_integer(pass_count)) severity failure;
          wd_n := wd_n + 1; wd_p0 := pass_count;
        end if;
      end loop;
      assert wd_n >= 3
        report "FAIL: (g) heartbeat: " & integer'image(wd_n)
             & " toggle(s) in 1 ms of healthy scanning (one per completed sweep expected)" severity failure;
      tb_hang <= '1';
      wait for 100 us;
      wd_p0 := pass_count;
      wait for 500 us;
      assert pass_count = wd_p0 report "FAIL: (g) heartbeat toggles while the scan is stalled" severity failure;
      tb_hang <= '0';
      wd_wait_sweep(3 ms, "(g) heartbeat after the stall");
      assert core_live(2 downto 0) = wd_f0 report "section 9 (g): unexpected watchdog fire" severity failure;
      report "PASS: (g) heartbeat: " & integer'image(wd_n) & " sweeps counted in 1 ms, still for 500 us of stall, back after it";

      restart("section 9 (a): parity_calc_done stuck high (a level used to clear the watchdog)");
      wd_fault(8) <= '1';
      wait for 100 us;
      wd_p0 := pass_count;
      wait for 300 us;
      assert pass_count = wd_p0 report "section 9 (a): the stimulus did not stall the scan" severity failure;
      wd_kick;
      t_wd := now;
      wd_wait_fire(2 ms, wd_ok);
      assert wd_ok
        report "FAIL: (a) watchdog silenced by parity_calc_done stuck high (no fire " & time'image(now - t_wd)
             & " after the preload; 200 us were left on the scan timer)" severity failure;
      wd_expected := wd_expected + 1;
      t_wd := now - t_wd;
      wd_fault(8) <= '0';
      wd_wait_sweep(5 ms, "(a) scan after the stuck level is released");
      assert wd_unrec = '0' report "section 9 (a): unexpected escalation" severity failure;
      report "PASS: (a) parity_calc_done stuck high: fired " & time'image(t_wd) & " after the preload; scan back once it is released";
    end if;

    if sec(10) and WD_TIMEOUT_G > 60000 then
      restart("section 10 (b): injector request - a session inside the bound, then one stuck high");
      wd_f0 := core_live(2 downto 0);
      tb_inj_req <= '1';                     -- the injector takes the port: the scan is parked
      wait for 100 us;
      wd_p0 := pass_count;
      inject(9, 10, x"00000030");            -- what it plants: an adjacent double-bit (needs the golden parity)
      wd_kick;                               -- scan / episode preloads go at once (hold-off); 1 ms left on abs (Rev. 1.20)
      wait for 450 us;
      assert core_live(2 downto 0) = wd_f0 and scrub_diag(0) = '1'
        report "FAIL: (b) watchdog fired during a legitimate injector session (550 us held, the bound was 1 ms away)"
             & " - the 2026-09-01 hazard" severity failure;
      assert pass_count = wd_p0 and frames_dirty = 1
        report "section 10 (b): the injector request did not park the scan" severity failure;
      tb_inj_req <= '0';
      wait for 400 us;                       -- past the point where abs would have expired
      assert core_live(2 downto 0) = wd_f0 and scrub_diag(0) = '1'
        report "FAIL: (b) watchdog fired after the injector released the port" severity failure;
      wait_clean(6 ms, "(b) double-bit planted during the injector session");
      assert core_live(2 downto 0) = wd_f0 and wd_unrec = '0'
        report "FAIL: (b) watchdog fired while the planted upset was being corrected" severity failure;
      report "PASS: (b) injector session inside the bound: no fire, golden intact (the double-bit planted during it is corrected)";
      wait for 200 us;
      tb_inj_req <= '1';                     -- and now it never lets go
      wait for 100 us;
      wd_p0 := pass_count;
      wd_kick;
      t_wd := now;
      wd_wait_fire(2 ms, wd_ok);
      assert wd_ok
        report "FAIL: (b) watchdog silenced by an injector request stuck high (no fire " & time'image(now - t_wd)
             & " after the preload; the absolute limit was 1 ms away)" severity failure;
      assert (now - t_wd) > 500 us
        report "FAIL: (b) fired " & time'image(now - t_wd) & " after the preload: the injector hold-off was not honoured"
             & " (scan timer 200 us, episode timer 400 us, absolute limit 1 ms)" severity failure;
      wd_expected := wd_expected + 1;
      t_wd := now - t_wd;
      assert pass_count = wd_p0 report "section 10 (b): the stuck request did not park the scan" severity failure;
      report "PASS: (b) injector request stuck high: fired at the absolute limit, " & time'image(t_wd) & " after the preload";
      -- reset scope: the request is still up (it lives in the AXI slave, which
      -- the soft reset does not reach). It is revoked: the scan comes back by
      -- itself and stays back.
      wait until pass_count /= wd_p0 for 5 ms;
      assert pass_count /= wd_p0
        report "FAIL: (b) the scan did not come back after the fire: the injector request, still high, took the port again"
             & " (the soft reset does not reach it)" severity failure;
      wd_f0 := core_live(2 downto 0);
      inject(10, 12, x"00000040");
      wait_clean(6 ms, "(b) single-bit with the stale injector request still high");
      assert core_live(2 downto 0) = wd_f0 and wd_unrec = '0'
        report "FAIL: (b) second fire / escalation with the stale request revoked" severity failure;
      -- withdrawn and raised again, the injector gets the port as before
      tb_inj_req <= '0';
      wait for 50 us;
      tb_inj_req <= '1';
      wait for 100 us;
      wd_p0 := pass_count;
      wait for 300 us;
      assert pass_count = wd_p0
        report "FAIL: (b) a fresh injector request (withdrawn, raised again) did not get the port" severity failure;
      tb_inj_req <= '0';
      wd_wait_sweep(5 ms, "(b) scan after the fresh request is released");
      report "PASS: (b2) the request left standing is revoked by the fire: scan back without the injector letting go;"
           & " a fresh request gets the port again";

      restart("section 10 (c): injector grant stuck high as the watchdog sees it, scan starved");
      wd_fault(9) <= '1';
      tb_hang <= '1';
      wait for 100 us;
      wd_p0 := pass_count;
      wd_kick;
      t_wd := now;
      wd_wait_fire(2 ms, wd_ok);
      assert wd_ok
        report "FAIL: (c) watchdog silenced by an injector grant stuck high (no fire " & time'image(now - t_wd)
             & " after the preload; the absolute limit was 1 ms away)" severity failure;
      assert (now - t_wd) > 500 us
        report "FAIL: (c) fired " & time'image(now - t_wd) & " after the preload: the injector hold-off was not honoured"
        severity failure;
      wd_expected := wd_expected + 1;
      t_wd := now - t_wd;
      tb_hang <= '0';
      wd_wait_sweep(5 ms, "(c) scan after the starvation ends");
      -- the grant still reads stuck, the scan is healthy: progress clears every timer
      wd_f0 := core_live(2 downto 0);
      wd_kick;
      wait for 1 ms;
      assert core_live(2 downto 0) = wd_f0 and wd_unrec = '0'
        report "FAIL: (c) watchdog fired on a healthy scan because the injector grant reads stuck" severity failure;
      wd_fault(9) <= '0';
      report "PASS: (c) injector grant stuck high: fired at the absolute limit, " & time'image(t_wd)
           & " after the preload; quiet once the scan runs again";
    end if;

    if sec(11) and WD_TIMEOUT_G > 60000 then
      restart("section 11 (e): a stall the soft reset cannot clear - " & integer'image(WD_MAX_C)
              & " fires, then wd_unrecoverable");
      tb_hang <= '1';
      wait for 100 us;
      wd_p0 := pass_count;
      for i in 1 to WD_MAX_C loop
        wd_kick;
        wd_wait_fire(2 ms, wd_ok);
        assert wd_ok report "FAIL: (e) fire " & integer'image(i) & " of " & integer'image(WD_MAX_C) & " did not come" severity failure;
        wd_expected := wd_expected + 1;
        wait for 2 us;
        assert wd_unrec = '0' and conv_integer(wd_dbg(3 downto 0)) = i
          report "FAIL: (e) after fire " & integer'image(i) & ": wd_unrecoverable=" & std_logic'image(wd_unrec)
               & " consecutive count=" & integer'image(conv_integer(wd_dbg(3 downto 0))) severity failure;
        wait for 50 us;
      end loop;
      wd_f0 := core_live(2 downto 0);
      wd_kick;                               -- the next expiry: no reset any more
      wait until wd_unrec = '1' for 2 ms;
      assert wd_unrec = '1' and core_live(2 downto 0) = wd_f0
        report "FAIL: (e) no escalation after " & integer'image(WD_MAX_C) & " consecutive fires: wd_unrecoverable="
             & std_logic'image(wd_unrec) & ", fires since the last one: "
             & integer'image((conv_integer(core_live(2 downto 0)) - conv_integer(wd_f0)) mod 8) severity failure;
      for i in 1 to 3 loop                   -- three more would-be expiries
        wd_kick;
        wait for 800 us;
        assert core_live(2 downto 0) = wd_f0 and scrub_diag(0) = '1' and wd_dbg(7) = '0' and wd_unrec = '1'
          report "FAIL: (e) the watchdog went on resetting after wd_unrecoverable (fires +"
               & integer'image((conv_integer(core_live(2 downto 0)) - conv_integer(wd_f0)) mod 8)
               & ", init=" & std_logic'image(scrub_diag(0)) & ")" severity failure;
      end loop;
      assert pass_count = wd_p0 report "section 11 (e): the scan was not stalled throughout" severity failure;
      -- the stall goes away by itself: scanning and the heartbeat resume, the
      -- flag stays, and nothing is corrected until software acknowledges
      tb_hang <= '0';
      wd_wait_sweep(5 ms, "(e) scan after the stall ends");
      wc0 := wr_commits;
      inject(9, 40, x"00000010");
      wait for 1 ms;
      assert wd_unrec = '1' report "FAIL: (e) wd_unrecoverable cleared itself" severity failure;
      assert wr_commits = wc0 and frames_dirty = 1
        report "FAIL: (e) a correction was started while wd_unrecoverable (write-backs +" & integer'image(wr_commits - wc0)
             & ", dirty frames " & integer'image(frames_dirty) & ")" severity failure;
      report "PASS: (e) " & integer'image(WD_MAX_C) & " fires, then wd_unrecoverable: no further reset in 3 more expiries,"
           & " golden never re-initialised, corrections inhibited, sticky";
      sf_ack <= '1'; wait until rising_edge(clk); wait until rising_edge(clk); sf_ack <= '0';
      wait until rising_edge(clk); wait until rising_edge(clk);
      assert wd_unrec = '0' and conv_integer(wd_dbg(3 downto 0)) = 0
        report "FAIL: (e) self_fault_ack did not clear wd_unrecoverable / the consecutive count" severity failure;
      wait_clean(6 ms, "(e) upset held back while unrecoverable, corrected after the acknowledge");
      tb_hang <= '1';                        -- the acknowledge re-arms the watchdog
      wait for 100 us;
      wd_kick;
      wd_wait_fire(2 ms, wd_ok);
      assert wd_ok report "FAIL: (e) the watchdog was not re-armed by the acknowledge" severity failure;
      wd_expected := wd_expected + 1;
      tb_hang <= '0';
      wd_wait_sweep(5 ms, "(e) scan after the re-armed fire");
      report "PASS: (e) acknowledge clears the flag, the held upset is corrected, the watchdog is armed again";

      -- (e2) the hang sits at one column: every reset is followed by ONE
      -- completed pass and never by a whole sweep. Not a recovery.
      restart("section 11 (e2): one pass completes after each reset, never a sweep - still unrecoverable");
      tb_hang <= '1';
      wait for 100 us;
      wd_p0 := pass_count;
      for i in 1 to WD_MAX_C loop
        wd_kick;
        wd_wait_fire(2 ms, wd_ok);
        assert wd_ok report "FAIL: (e2) fire " & integer'image(i) & " did not come" severity failure;
        wd_expected := wd_expected + 1;
        wait for 2 us;
        wd_g0 := wd_dbg(8);
        tb_hang <= '0';
        wait until wd_dbg(8) /= wd_g0 for 3 ms;         -- one pass completes ...
        assert wd_dbg(8) /= wd_g0 report "section 11 (e2): no pass completed after the reset" severity failure;
        tb_hang <= '1';                                  -- ... and the scan hangs again
        wait for 200 us;
        assert pass_count = wd_p0 report "section 11 (e2): the stimulus let a whole sweep complete" severity failure;
      end loop;
      wd_f0 := core_live(2 downto 0);
      wd_kick;
      wait until wd_unrec = '1' for 2 ms;
      assert wd_unrec = '1' and core_live(2 downto 0) = wd_f0
        report "FAIL: (e2) a single completed pass after each reset was taken for a recovery: wd_unrecoverable="
             & std_logic'image(wd_unrec) & " after " & integer'image(WD_MAX_C) & " fires, fires since: "
             & integer'image((conv_integer(core_live(2 downto 0)) - conv_integer(wd_f0)) mod 8) severity failure;
      report "PASS: (e2) one pass per reset and no sweep: escalated after " & integer'image(WD_MAX_C) & " fires";
      tb_hang <= '0';
      sf_ack <= '1'; wait until rising_edge(clk); wait until rising_edge(clk); sf_ack <= '0';
      wd_wait_sweep(5 ms, "(e2) scan after the acknowledge");
    end if;

    if sec(12) and WD_TIMEOUT_G > 60000 then
      restart("section 12 (f): stalls the soft reset does clear - one fire each, no escalation");
      for i in 1 to WD_MAX_C + 2 loop
        tb_hang <= '1';
        wait for 100 us;
        wd_kick;
        wd_wait_fire(2 ms, wd_ok);
        assert wd_ok report "FAIL: (f) fire " & integer'image(i) & " did not come" severity failure;
        wd_expected := wd_expected + 1;
        wait for 2 us;
        assert conv_integer(wd_dbg(3 downto 0)) = 1 and wd_unrec = '0'
          report "FAIL: (f) stall " & integer'image(i) & ": consecutive count " & integer'image(conv_integer(wd_dbg(3 downto 0)))
               & " after one fire (expected 1), wd_unrecoverable=" & std_logic'image(wd_unrec) severity failure;
        tb_hang <= '0';
        -- Rev. 1.20: the count is forgiven after WD_RECOVER_C (15) completed
        -- sweeps since the end of the reset, not after the first one
        wd_wait_sweep(5 ms, "(f) sweep after the fire");
        wait until rising_edge(clk); wait until rising_edge(clk); wait until rising_edge(clk);
        assert conv_integer(wd_dbg(3 downto 0)) = 1
          report "FAIL: (f) stall " & integer'image(i) & ": consecutive count "
               & integer'image(conv_integer(wd_dbg(3 downto 0))) & " after ONE completed sweep (expected still 1:"
               & " one sweep is not a recovery, Rev. 1.20)" severity failure;
        for k in 2 to WD_RECOVER_C loop
          wd_wait_sweep(5 ms, "(f) recovery sweeps after the fire");
        end loop;
        wait until rising_edge(clk); wait until rising_edge(clk); wait until rising_edge(clk);
        assert conv_integer(wd_dbg(3 downto 0)) = 0 and wd_unrec = '0'
          report "FAIL: (f) stall " & integer'image(i) & ": consecutive count "
               & integer'image(conv_integer(wd_dbg(3 downto 0))) & " after " & integer'image(WD_RECOVER_C)
               & " completed sweeps (expected 0), wd_unrecoverable=" & std_logic'image(wd_unrec) severity failure;
      end loop;
      inject(8, 21, x"00000200");
      wait_clean(6 ms, "(f) single-bit after the recovered stalls");
      report "PASS: (f) " & integer'image(WD_MAX_C + 2) & " stalls in a row, each cleared by its reset: one fire each,"
           & " count still 1 after one sweep, back to 0 after " & integer'image(WD_RECOVER_C) & " sweeps, no escalation";
    end if;

    if sec(13) and WD_TIMEOUT_G > 60000 then
      restart("section 13 (h): one faulty replica of the watchdog neither fires nor silences it");
      for r in 0 to 2 loop
        wd_f0 := core_live(2 downto 0);
        wd_fault(1 downto 0) <= conv_std_logic_vector(r, 2);
        wd_fault(2) <= '1';                  -- its fire request stuck high
        wait for 300 us;
        assert core_live(2 downto 0) = wd_f0 and scrub_diag(0) = '1' and wd_dbg(7) = '0' and wd_unrec = '0'
          report "FAIL: (h) a stuck fire request in replica " & integer'image(r) & " fired the watchdog (fires +"
               & integer'image((conv_integer(core_live(2 downto 0)) - conv_integer(wd_f0)) mod 8) & ")" severity failure;
        wd_fault(2) <= '0';
        wd_fault(4) <= '1'; wd_fault(7) <= '1';          -- its reset-hold counter and reset flag
        wait for 100 us;
        assert core_live(2 downto 0) = wd_f0 and scrub_diag(0) = '1' and wd_dbg(7) = '0'
          report "FAIL: (h) a stuck reset copy in replica " & integer'image(r) & " reset the core" severity failure;
        wd_fault(4) <= '0'; wd_fault(7) <= '0';
        wd_fault(5) <= '1'; wd_fault(6) <= '1';          -- its consecutive count and unrecoverable flag
        wait for 100 us;
        assert wd_unrec = '0' and conv_integer(wd_dbg(3 downto 0)) = 0
          report "FAIL: (h) a stuck escalation copy in replica " & integer'image(r) & " raised wd_unrecoverable / the count"
          severity failure;
        inject(6 + r, 30, x"00000004");
        wait_clean(6 ms, "(h) correction with a stuck unrecoverable copy");
        wd_fault(5) <= '0'; wd_fault(6) <= '0';
        wd_fault(3) <= '1';                  -- its fire request stuck low, and a real stall
        tb_hang <= '1';
        wait for 100 us;
        wd_kick;
        t_wd := now;
        wd_wait_fire(2 ms, wd_ok);
        assert wd_ok
          report "FAIL: (h) a silent replica " & integer'image(r) & " silenced the watchdog (no fire "
               & time'image(now - t_wd) & " after the preload)" severity failure;
        assert (now - t_wd) < 300 us
          report "FAIL: (h) with replica " & integer'image(r) & " silent the fire came late (" & time'image(now - t_wd) & ")"
          severity failure;
        wd_expected := wd_expected + 1;
        tb_hang <= '0';
        wd_fault(3) <= '0';
        wd_wait_sweep(5 ms, "(h) scan after the fire");
        -- Rev. 1.20: the fire is forgiven only after WD_RECOVER_C sweeps; the
        -- next replica's checks expect a count of 0
        for k in 2 to WD_RECOVER_C loop
          wd_wait_sweep(5 ms, "(h) recovery sweeps after the fire");
        end loop;
        wait for 100 us;
      end loop;
      wd_fault <= (others => '0');
      report "PASS: (h) each replica in turn with a stuck-high fire request, stuck reset copies, stuck escalation copies"
           & " and a stuck-low fire request: no spurious fire, no reset, no escalation, real stalls still fire";
    end if;

    -- ==== section 14: Rev. 1.19 canary (CANARY_NOTES.md) ====================
    -- The injector core and scrubber_canary are wired as in the AXI slave; the
    -- canary runs with simulation-scale generics (period 300 us, timeout
    -- 300 us, 2 misses, dead-man 2.4 ms). Every plant is checked by the
    -- engine (exactly the target bit, into a clean frame) and every scrubber
    -- write-back by the per-write audit. The discriminating half of each
    -- check: with the canary off inside the run (BEFORE lines), or a rerun
    -- with one mechanism removed (-gCAN_DEFEAT_G, see CANARY_NOTES.md).
    -- Verdict codes: 1 pass, 2 miss/timeout (restored by the canary), 3 miss/
    -- not detected, 4 miss/pre-check dirty, 5 miss/pre-check unreadable,
    -- 6 miss/stuck, 7 foreign (not counted), 8 aborted (not counted), 10 resolved.
    if sec(14) and csub(1) then
      restart("section 14 (a): canary - normal operation");
      w0 := worse_commits; wc0 := wr_commits; ip0 := inj_plants; ir0 := inj_restores; ic0 := inj_commits;
      wait for 1 ms;
      assert inj_commits = ic0 and c_pass = 0
        report "FAIL: (a) the canary wrote to the device while switched off" severity failure;
      report "BEFORE (a): canary off for 1 ms - no injector write, pass count 0";
      tb_can_en <= '1';
      for k in 1 to 6 loop
        can_wait_pass(1, 3 ms, "(a)");
        assert frames_dirty = 0
          report "FAIL: (a) device not clean when the canary counted pass " & integer'image(k) severity failure;
      end loop;
      assert worse_commits = w0 and inj_restores = ir0 and can_fail = '0' and c_miss = 0
             and (inj_plants - ip0) >= 6 and (wr_commits - wc0) >= 6 and (wr_commits - wc0) <= (inj_plants - ip0)
        report "FAIL: (a) plants " & integer'image(inj_plants - ip0) & ", scrubber write-backs "
             & integer'image(wr_commits - wc0) & ", canary restores " & integer'image(inj_restores - ir0)
             & ", worse write-backs " & integer'image(worse_commits - w0) & " (" & c_state & ")" severity failure;
      report "PASS: (a) 6 canary cycles: each planted bit detected by the scan, corrected by the scrubber (one write-back"
           & " each, 0 worse), readback equal, device clean at every pass; last plant-to-clean latency "
           & integer'image(c_lat) & " us";
    end if;

    if sec(14) and csub(2) then
      restart("section 14 (b1): blind scrubber - configuration port dead, scan cycling (the 0x40131C w60 b15 signature)");
      blind_mode <= 2;
      wait for 200 us;
      wd_p0 := pass_count; wd_f0 := core_live(2 downto 0); ic0 := inj_commits; n0 := dropped_commits;
      wait for 2 ms;
      assert pass_count /= wd_p0
        report "section 14 (b1): the model stalled the scan - this is not the blind-but-cycling case" severity failure;
      assert self_fault_pin = '0' and core_live(2 downto 0) = wd_f0
        report "section 14 (b1): unexpected flag with the canary off" severity failure;
      report "BEFORE (b1, canary off): port dead for 2.2 ms, heartbeat moving, watchdog quiet, SELF_FAULT = 0"
           & " - nothing shows the blind scrubber";
      t_wd := now; tb_can_en <= '1';
      wait until self_fault_pin = '1' for 4 ms;
      assert self_fault_pin = '1' and can_fail = '1'
        report "FAIL: (b1) blind scrubber (port dead) not flagged within 4 ms of enabling the canary (" & c_state & ")"
        severity failure;
      assert (now - t_wd) <= CAN_T_BLIND + 100 us
        report "FAIL: (b1) flagged after " & time'image(now - t_wd) & ", bound " & time'image(CAN_T_BLIND) severity failure;
      assert inj_commits = ic0 and dropped_commits = n0
        report "FAIL: (b1) the canary wrote through a port it could not read" severity failure;
      report "PASS: (b1) canary_fail and SELF_FAULT " & time'image(now - t_wd) & " after enable (bound "
           & time'image(CAN_T_BLIND) & " = 2 periods + timeout), verdict " & integer'image(c_last)
           & " (pre-check unreadable); nothing written";
      can_ack;
      assert can_fail = '0' report "FAIL: (b1) the acknowledge did not clear canary_fail" severity failure;
      wait until can_fail = '1' for 4 ms;
      assert can_fail = '1' report "FAIL: (b1) still blind after the acknowledge, not flagged again" severity failure;
      blind_mode <= 0;
      can_ack;
      can_wait_pass(2, 4 ms, "(b1) port back, acknowledged");
      assert can_fail = '0' report "FAIL: (b1) canary_fail back on a healthy scrubber" severity failure;
      report "PASS: (b1) acknowledge (CTRL b14) clears and re-arms: flagged again while blind, passes once the port is back";

      restart("section 14 (b2): blind - every configuration write silently dropped");
      blind_mode <= 1; n0 := dropped_commits;
      t_wd := now; tb_can_en <= '1';
      wait until self_fault_pin = '1' for 4 ms;
      assert can_fail = '1'
        report "FAIL: (b2) blind scrubber (writes dropped) not flagged (" & c_state & ")" severity failure;
      assert (now - t_wd) <= CAN_T_BLIND + 100 us and frames_dirty = 0 and dropped_commits > n0
        report "FAIL: (b2) flagged after " & time'image(now - t_wd) & ", dirty " & integer'image(frames_dirty) severity failure;
      report "PASS: (b2) canary_fail " & time'image(now - t_wd) & " after enable, verdict " & integer'image(c_last)
           & " (bit absent, never seen flagged: the plant did not land)";

      restart("section 14 (b3): blind - the scrubber reads stale frames, the port itself works");
      blind_mode <= 5; g0 := guard_dbg; ir0 := inj_restores; wc0 := wr_commits; w0 := worse_commits;
      inject(5, 12, x"00000400");
      wait for 1 ms;
      assert frames_dirty = 1 and self_fault_pin = '0'
        report "section 14 (b3): the model did not blind the scrubber" severity failure;
      report "BEFORE (b3, canary off): a real upset sits uncorrected for 1 ms, SELF_FAULT = 0";
      t_wd := now; tb_can_en <= '1';
      wait until self_fault_pin = '1' for 4 ms;
      assert can_fail = '1'
        report "FAIL: (b3) blind scrubber (stale reads) not flagged (" & c_state & ")" severity failure;
      assert (now - t_wd) <= CAN_T_BLIND + 100 us
        report "FAIL: (b3) flagged after " & time'image(now - t_wd) severity failure;
      assert frames_dirty = 1 and (inj_restores - ir0) >= 2 and wr_commits = wc0 and worse_commits = w0
             and guard_dbg = g0 and c_last = 2
        report "FAIL: (b3) the canary's bit was not taken out by the canary alone: dirty frames "
             & integer'image(frames_dirty) & " (1 = the real upset), canary restores " & integer'image(inj_restores - ir0)
             & ", scrubber write-backs " & integer'image(wr_commits - wc0) & ", guard word changed: "
             & boolean'image(guard_dbg /= g0) & ", verdict " & integer'image(c_last) severity failure;
      report "PASS: (b3) canary_fail " & time'image(now - t_wd) & " after enable; each planted bit restored by the canary"
           & " itself (" & integer'image(inj_restores - ir0) & " restores, confirmed by readback), the scrubber wrote nothing,"
           & " guard counters unchanged";
    end if;

    if sec(14) and csub(3) then
      restart("section 14 (c1): corrections inhibited behind the canary's back");
      tb_inhibit <= '1'; ir0 := inj_restores; wc0 := wr_commits;
      wait for 1 ms;
      assert self_fault_pin = '0' report "section 14 (c1): unexpected flag with the canary off" severity failure;
      report "BEFORE (c1, canary off): corrections inhibited for 1 ms, SELF_FAULT = 0";
      t_wd := now; tb_can_en <= '1';
      wait until self_fault_pin = '1' for 4 ms;
      assert can_fail = '1'
        report "FAIL: (c1) inhibited corrections not flagged (" & c_state & ")" severity failure;
      assert (now - t_wd) <= CAN_T_BLIND + 100 us and frames_dirty = 0 and (inj_restores - ir0) >= 2
             and wr_commits = wc0 and c_last = 2
        report "FAIL: (c1) after " & time'image(now - t_wd) & ": " & c_state severity failure;
      report "PASS: (c1) canary_fail " & time'image(now - t_wd) & " after enable (bound " & time'image(CAN_T_BLIND)
           & "), 2 misses, each bit taken out by the canary, device clean";

      restart("section 14 (c2): mark-and-skip stuck on the canary's column (and the dead-man)");
      inject(13, 44, x"00000004");
      gm_mask <= x"000000020"; gm_addr <= GM0 + 44; gm_hit <= '1';
      wait until rising_edge(clk); wait until rising_edge(clk);
      gm_hit <= '0';
      if skip_seen /= '1' then wait until skip_seen = '1' for 20 ms; end if;
      assert skip_seen = '1' and core_live(3) = '1'
        report "section 14 (c2): the stimulus did not produce a skipped column" severity failure;
      wait for 3 ms;
      assert self_fault_pin = '0' and core_live(3) = '1'
        report "section 14 (c2): unexpected flag with the canary off" severity failure;
      report "BEFORE (c2, canary off): column skipped for 3 ms (blind there), SELF_FAULT = 0";
      ip0 := inj_plants; t_wd := now; tb_can_en <= '1';
      wait until self_fault_pin = '1' for 4 ms;
      assert can_fail = '1'
        report "FAIL: (c2/h) a canary that cannot run (its column skipped) raised nothing in 4 ms - a dead canary is silent ("
             & c_state & ")" severity failure;
      assert inj_plants = ip0 and can_s0(6) = '1' and (now - t_wd) >= CAN_DEAD_C * 10 ns
             and (now - t_wd) <= CAN_DEAD_C * 10 ns + 100 us
        report "FAIL: (c2) after " & time'image(now - t_wd) & ", plants " & integer'image(inj_plants - ip0) severity failure;
      report "PASS: (c2/h) skip stuck on the canary's column: nothing planted, dead-man raised canary_fail "
           & time'image(now - t_wd) & " after enable (dead-man " & time'image(CAN_DEAD_C * 10 ns) & ")";
    end if;

    if sec(14) and csub(4) then
      restart("section 14 (d1): raw reset while the canary bit is planted");
      tb_can_en <= '1';
      can_wait_pass(1, 3 ms, "(d1) first cycle");
      can_wait_plant("(d1)");
      assert frames_dirty = 1 report "section 14 (d1): the reset did not land in the window" severity failure;
      reset <= '1'; wait for 100 ns; reset <= '0';
      wait for 20 us;
      wait_dirty0(3 ms, "(d1) the canary bit was left in the device across a raw reset - the golden parity learns it");
      can_wait_pass(3, 8 ms, "(d1) after the reset (a parity learned with the bit in makes every later cycle miss)");
      assert can_fail = '0' and c_miss = 0 and skip_seen = '0'
        report "FAIL: (d1) " & c_state severity failure;
      report "PASS: (d1) raw reset in the window: bit taken out by the canary (planted survives the reset), parity"
           & " learned again, 3 passes after it, no miss, no skip";

      restart("section 14 (d2): watchdog soft reset while the canary bit is planted");
      tb_can_en <= '1';
      can_wait_pass(1, 3 ms, "(d2) first cycle");
      can_wait_plant("(d2)");
      wait_busy("(d2)");                     -- as section 6: a hang inside the episode that corrects the canary bit
      tb_hang <= '1';
      wait for 300 us;
      wd_kick;
      wd_wait_fire(3 ms, wd_ok);
      assert wd_ok report "section 14 (d2): no watchdog fire" severity failure;
      wd_expected := wd_expected + 1;
      tb_hang <= '0';
      wait for 20 us;
      assert scrub_diag(0) = '1' report "FAIL: (d2) the soft reset re-initialised the golden parity" severity failure;
      wait_dirty0(3 ms, "(d2)");
      can_wait_pass(3, 8 ms, "(d2) after the soft reset");
      assert can_fail = '0' and skip_seen = '0' report "FAIL: (d2) " & c_state severity failure;
      report "PASS: (d2) watchdog soft reset in the window: golden kept (preserve_init), device clean, 3 passes after it";

      restart("section 14 (d3): HOLD_CORRECTION while the canary bit is planted");
      tb_can_en <= '1';
      can_wait_pass(1, 3 ms, "(d3) first cycle");
      can_wait_plant("(d3)");
      ir0 := inj_restores; wc0 := wr_commits; ip0 := inj_plants;
      hold_corr <= '1';
      wait_dirty0(1 ms, "(d3) the canary bit stays in a device whose corrector is held");
      wait for 3 * CAN_PERIOD_C * 10 ns;
      assert inj_restores = ir0 + 1 and wr_commits = wc0 and inj_plants = ip0 and can_fail = '0' and c_miss = 0
        report "FAIL: (d3) under HOLD: canary restores " & integer'image(inj_restores - ir0) & ", plants "
             & integer'image(inj_plants - ip0) & ", " & c_state severity failure;
      hold_corr <= '0';
      can_wait_pass(2, 4 ms, "(d3) after the hold");
      report "PASS: (d3) HOLD in the window: bit taken out by the canary at once, no plant and no miss while held, passes after";

      restart("section 14 (d4): TEST_FREEZE while the canary bit is planted");
      tb_can_en <= '1';
      can_wait_pass(1, 3 ms, "(d4) first cycle");
      can_wait_plant("(d4)");
      ir0 := inj_restores; wc0 := wr_commits; ip0 := inj_plants;
      tb_freeze <= '1';
      wait_dirty0(1 ms, "(d4) the canary bit stays in a frozen device");
      wait for 3 * CAN_PERIOD_C * 10 ns;
      assert inj_restores = ir0 + 1 and wr_commits = wc0 and inj_plants = ip0 and can_fail = '0' and c_miss = 0
        report "FAIL: (d4) under TEST_FREEZE: " & c_state severity failure;
      tb_freeze <= '0';
      can_wait_pass(2, 4 ms, "(d4) after the freeze");
      report "PASS: (d4) TEST_FREEZE in the window: bit taken out by the canary, no plant and no miss while frozen, passes after";

      restart("section 14 (d5): canary disabled while its bit is planted");
      tb_can_en <= '1';
      can_wait_pass(1, 3 ms, "(d5) first cycle");
      can_wait_plant("(d5)");
      ip0 := inj_plants;
      tb_can_en <= '0';
      wait_dirty0(1 ms, "(d5) the canary bit stays after the canary is switched off");
      wait for 3 * CAN_PERIOD_C * 10 ns;
      assert inj_plants = ip0 and can_s0(3) = '0' and can_fail = '0' and c_miss = 0
        report "FAIL: (d5) " & c_state severity failure;
      report "PASS: (d5) disable in the window: device clean, nothing planted afterwards";

      restart("section 14 (d6): golden re-initialisation (golden-store upset) while the canary bit is planted");
      tb_can_en <= '1';
      can_wait_pass(1, 3 ms, "(d6) first cycle");
      can_wait_plant("(d6)");
      gm_mask <= x"000000020"; gm_addr <= GM0 + 44; gm_hit <= '1';
      wait until rising_edge(clk); wait until rising_edge(clk);
      gm_hit <= '0';
      if scrub_diag(0) /= '0' then wait until scrub_diag(0) = '0' for 5 ms; end if;
      assert scrub_diag(0) = '0' report "section 14 (d6): the stimulus produced no golden re-init" severity failure;
      wait_dirty0(3 ms, "(d6)");
      can_wait_pass(3, 8 ms, "(d6) after the re-init (a parity learned with the bit in makes every later cycle miss)");
      assert can_fail = '0' and skip_seen = '0' report "FAIL: (d6) " & c_state severity failure;
      report "PASS: (d6) golden re-init in the window: bit taken out, parity learned again without it, 3 passes after";
    end if;

    if sec(14) and csub(5) then
      restart("section 14 (e): real upsets concurrent with canary cycles");
      w0 := worse_commits; tb_can_en <= '1';
      can_wait_pass(1, 3 ms, "(e) first cycle");
      -- e1: same frame, another word, inside the window
      can_wait_plant("(e1)"); cp0 := c_pass;
      inject(20, 60, x"00000100");
      wait_dirty0(3 ms, "(e1) same frame, another word");
      can_wait_idle;
      assert c_last = 7 and c_pass = cp0 and c_miss = 0 and worse_commits = w0
        report "FAIL: (e1) canary bit + real upset in one frame mis-attributed: " & c_state severity failure;
      report "PASS: (e1) real upset in the canary's frame (another word) inside the window: both bits corrected exactly,"
           & " cycle not counted (verdict 7: foreign syndrome)";
      -- e2: same frame, same word, another bit
      can_wait_plant("(e2)"); cp0 := c_pass;
      inject(20, 33, x"00010000");
      wait_dirty0(3 ms, "(e2) same word, another bit");
      can_wait_idle;
      assert c_last = 7 and c_pass = cp0 and c_miss = 0 and worse_commits = w0
        report "FAIL: (e2) " & c_state severity failure;
      report "PASS: (e2) real upset in the canary's word (another bit): both corrected exactly, cycle not counted";
      -- e3: same subgroup, another frame
      can_wait_plant("(e3)");
      inject(24, 12, x"00000040");              -- 20 + 4: same subgroup for S = 2 and S = 4
      wait_dirty0(3 ms, "(e3) same subgroup, another frame");
      can_wait_idle;
      assert c_miss = 0 and worse_commits = w0 report "FAIL: (e3) " & c_state severity failure;
      report "PASS: (e3) real upset in another frame of the canary's subgroup: both frames corrected exactly (verdict "
           & integer'image(c_last) & ")";
      -- e4: another column
      can_wait_plant("(e4)");
      inject(C0 + 5, 70, x"80000000");
      wait_dirty0(3 ms, "(e4) another column");
      can_wait_idle;
      assert c_miss = 0 and worse_commits = w0 report "FAIL: (e4) " & c_state severity failure;
      report "PASS: (e4) real upset in another column inside the window: corrected exactly (verdict "
           & integer'image(c_last) & ")";
      -- e5: a real upset arriving while the canary bit is being corrected
      can_wait_plant("(e5)");
      wait_busy("(e5)");
      inject(24, 14, x"00002000");
      wait_dirty0(3 ms, "(e5) upset during the canary's correction episode");
      can_wait_idle;
      assert c_miss = 0 and worse_commits = w0 report "FAIL: (e5) " & c_state severity failure;
      report "PASS: (e5) real upset (same subgroup) arriving during the canary's correction episode: corrected exactly"
           & " (verdict " & integer'image(c_last) & ")";
      -- e6: a real upset already in the canary's frame: the pre-check refuses to plant
      can_wait_pass(1, 3 ms, "(e6) before");
      tb_inhibit <= '1';                     -- keep the upset in place for one canary cycle
      inject(20, 5, x"00000002");
      ip0 := inj_plants; cp0 := conv_integer(can_s3(23 downto 16));
      wait until conv_integer(can_s3(23 downto 16)) /= cp0 for 2 ms;
      assert conv_integer(can_s3(23 downto 16)) = cp0 + 1 and c_last = 4 and inj_plants = ip0 and frames_dirty = 1
        report "FAIL: (e6) canary and an unresolved real upset in one frame: plants " & integer'image(inj_plants - ip0)
             & ", " & c_state severity failure;
      tb_inhibit <= '0';
      wait_dirty0(3 ms, "(e6)");
      can_wait_pass(2, 4 ms, "(e6) after");
      assert can_fail = '0' and worse_commits = w0 report "FAIL: (e6) " & c_state severity failure;
      report "PASS: (e6) target frame not clean at the pre-check: nothing planted (verdict 4, one miss), the real upset"
           & " corrected exactly once corrections resume, passes after; 0 worse write-backs in (e)";
    end if;

    if sec(14) and csub(6) then
      restart("section 14 (f): AXI injector and canary on the one injector core");
      w0 := worse_commits; tb_can_en <= '1';
      can_wait_pass(1, 3 ms, "(f) first cycle");
      -- f1: an AXI injection inside the canary window
      can_wait_plant("(f1)");
      axi_inject(C0 + 3, 40, x"00000010");
      wait_dirty0(3 ms, "(f1) AXI injection inside the canary window");
      can_wait_idle;
      assert c_miss = 0 report "FAIL: (f1) " & c_state severity failure;
      report "PASS: (f1) AXI injection inside the canary window: landed, both corrected (verdict " & integer'image(c_last) & ")";
      -- f2: the AXI request held over three periods
      can_wait_pass(1, 3 ms, "(f2) before");
      ip0 := inj_plants;
      tb_inj_req <= '1';
      wait for 3 * CAN_PERIOD_C * 10 ns;
      assert inj_plants = ip0 and can_fail = '0'
        report "FAIL: (f2) the canary planted while the AXI path held the injector: " & c_state severity failure;
      tb_inj_req <= '0';
      can_wait_pass(2, 3 ms, "(f2) after the AXI request is withdrawn");
      report "PASS: (f2) AXI request held for 3 periods: the canary waited (no plant), resumed with a pass";
      -- f3: an AXI injection arriving at the canary's claim, 12 phases
      cp0 := conv_integer(can_s3(31 downto 28));
      for k in 0 to 11 loop
        if not (ij_request = '1' and tb_inj_req = '0') then
          wait until ij_request = '1' and tb_inj_req = '0' for 2 ms;
        end if;
        assert ij_request = '1' report "FAIL: (f3) the canary stopped claiming the injector (" & c_state & ")" severity failure;
        for i in 1 to 2*k loop wait until rising_edge(clk); end loop;
        axi_inject(C0 + 3, 41 + k, x"00000001");
        wait_dirty0(3 ms, "(f3) phase " & integer'image(k) & ": AXI flip or canary bit not corrected (lost operation / deadlock)");
        can_wait_idle;
      end loop;
      assert conv_integer(can_s3(31 downto 28)) > cp0
        report "FAIL: (f3) the AXI path never won the injector from the canary (0 pre-emptions in 12 phases)" severity failure;
      can_wait_pass(2, 4 ms, "(f3) after");
      assert can_fail = '0' and c_miss = 0 and worse_commits = w0 report "FAIL: (f3) " & c_state severity failure;
      report "PASS: (f3) 12 AXI injections timed onto the canary's claim: every one landed and was corrected, the canary"
           & " backed off " & integer'image(conv_integer(can_s3(31 downto 28)) - cp0) & " time(s) and retried, no miss, no deadlock";
    end if;

    if sec(14) and csub(7) then
      restart("section 14 (g): 100 canary cycles - guard counters, hit-storm, mark-and-skip, watchdog");
      g0 := guard_dbg; wd_f0 := core_live(2 downto 0); w0 := worse_commits; wc0 := wr_commits;
      ip0 := inj_plants; ir0 := inj_restores; n0 := noop_commits;
      tb_can_en <= '1';
      can_wait_pass(100, 75 ms, "(g)");   -- Rev. 1.19c: 600 us period (was 60 ms at 300 us)
      tb_can_en <= '0';
      wait for 10 us;
      can_wait_idle;
      wait_dirty0(1 ms, "(g)");
      assert guard_dbg = g0 and skip_seen = '0' and self_fault = '0' and wd_unrec = '0'
             and core_live(2 downto 0) = wd_f0 and worse_commits = w0 and noop_commits = n0
             and c_miss = 0 and conv_integer(can_s3(23 downto 16)) = 0 and can_fail = '0'
             and (wr_commits - wc0) = (inj_plants - ip0)
        report "FAIL: (g) after " & integer'image(c_pass) & " cycles: guard word changed " & boolean'image(guard_dbg /= g0)
             & ", skip " & std_logic'image(skip_seen) & ", self_fault " & std_logic'image(self_fault)
             & ", worse " & integer'image(worse_commits - w0) & ", no-op " & integer'image(noop_commits - n0)
             & ", misses " & integer'image(conv_integer(can_s3(23 downto 16))) & ", plants " & integer'image(inj_plants - ip0)
             & ", scrubber write-backs " & integer'image(wr_commits - wc0) & ", canary restores "
             & integer'image(inj_restores - ir0) severity failure;
      report "PASS: (g) " & integer'image(c_pass) & " canary cycles (hit-storm limit " & integer'image(HIT_STORM_G)
           & "): veto / re-count / buffer-abort word unchanged, no skip, no self-fault, 0 watchdog fires, "
           & integer'image(inj_plants - ip0) & " plants = " & integer'image(wr_commits - wc0)
           & " scrubber write-backs, 0 worse, 0 no-op, 0 misses, canary raw-event count "
           & integer'image(conv_integer(can_s3(15 downto 0)));
    end if;

    if sec(14) and csub(8) then
      restart("section 14 (h): dead-man - canary enabled but never reaching a verdict");
      can_ok <= '0'; ic0 := inj_commits;
      t_wd := now; tb_can_en <= '1';
      wait until self_fault_pin = '1' for 4 ms;
      assert can_fail = '1'
        report "FAIL: (h) an enabled canary that reaches no verdict raised nothing in 4 ms - a dead canary is silent ("
             & c_state & ")" severity failure;
      assert can_s0(6) = '1' and inj_commits = ic0 and (now - t_wd) >= CAN_DEAD_C * 10 ns
             and (now - t_wd) <= CAN_DEAD_C * 10 ns + 100 us
        report "FAIL: (h) after " & time'image(now - t_wd) severity failure;
      report "PASS: (h) no verdict for " & time'image(now - t_wd) & " (dead-man " & time'image(CAN_DEAD_C * 10 ns)
           & "): canary_fail, cause = dead-man; nothing written";
      can_ok <= '1';
      can_ack;
      can_wait_pass(2, 3 ms, "(h) after the acknowledge");
      assert can_fail = '0' report "FAIL: (h) " & c_state severity failure;
      report "PASS: (h) acknowledge re-arms; with a valid target the canary passes again";
    end if;

    if sec(14) and csub(9) then
      restart("section 14 (i): target reprogrammed at run time");
      w0 := worse_commits; tb_can_en <= '1';
      can_wait_pass(2, 3 ms, "(i) first target");
      can_idx <= C0 + 7; can_word <= 70; can_bit <= 30;     -- the other column
      ip0 := inj_plants;
      can_wait_pass(3, 4 ms, "(i) second target");
      can_idx <= 3; can_word <= 0; can_bit <= 0;
      can_wait_pass(3, 4 ms, "(i) third target");
      assert (inj_plants - ip0) >= 6 and c_miss = 0 and can_fail = '0' and worse_commits = w0
        report "FAIL: (i) " & c_state severity failure;
      report "PASS: (i) target changed twice while running (other column; word 0 bit 0): every plant at the programmed"
           & " target (engine check), passes continue, no miss";
    end if;

    -- Rev. 1.19c (j): BUSY CAPTURE - the r118e silicon miss 0x40170F w34 b5: one
    -- frame in ANOTHER column is reported by FRAME_ECC every pass and never
    -- repaired (the scrubber gives up on its column: skip; staged with the
    -- beyond-capacity pattern of the hit-storm section: two even-multiplicity
    -- frames in one subgroup of column 1), everything else -
    -- the canary's own bit included - is detected and corrected. Before 1.19c
    -- the canary passed here for ever. Now: no quiet sweep -> V_M_BUSY (12) ->
    -- canary_fail within 2 periods + timeout of enabling it.
    if sec(14) and csub(10) then
      restart("section 14 (j): busy capture - a frame of another column reported every pass, never repaired");
      wd_f0 := core_live(2 downto 0);
      inject(36 + 8, 5, x"00010001");
      inject(36 + 8 + S_TB, 9, x"00100010");
      wait until skip_seen = '1' for 10 ms;
      assert skip_seen = '1' and self_fault = '0'
        report "section 14 (j): the model did not reach the skip state (skip " & std_logic'image(skip_seen)
             & ", self_fault " & std_logic'image(self_fault) & ")" severity failure;
      wd_p0 := pass_count;
      inject(5, 12, x"00000400");
      wait for 2 ms;
      assert pass_count /= wd_p0 and frames_dirty = 2 and self_fault_pin = '0' and core_live(2 downto 0) = wd_f0
        report "section 14 (j): premise - scan moving, only the two skipped frames dirty, no flag with the canary off (dirty "
             & integer'image(frames_dirty) & ", SELF_FAULT " & std_logic'image(self_fault_pin) & ")" severity failure;
      report "BEFORE (j, canary off): frames 44 / " & integer'image(44 + S_TB) & " dirty and skipped for 2 ms, a third upset"
           & " corrected, heartbeat moving, watchdog quiet, SELF_FAULT = 0";
      ip0 := inj_plants; wc0 := wr_commits; w0 := worse_commits;
      t_wd := now; tb_can_en <= '1';
      wait until self_fault_pin = '1' for 4 ms;
      assert self_fault_pin = '1' and can_fail = '1'
        report "FAIL: (j) busy capture not flagged within 4 ms of enabling the canary (" & c_state & ")" severity failure;
      assert (now - t_wd) <= CAN_T_BLIND + 100 us and c_last = 12
        report "FAIL: (j) flagged after " & time'image(now - t_wd) & " (bound " & time'image(CAN_T_BLIND)
             & "), verdict " & integer'image(c_last) & " (expected 12 = no quiet sweep)" severity failure;
      assert (wr_commits - wc0) >= 2 and (wr_commits - wc0) <= (inj_plants - ip0) and worse_commits = w0 and frames_dirty = 2
        report "FAIL: (j) the canary's plants were not corrected by the scrubber (write-backs " & integer'image(wr_commits - wc0)
             & ", plants " & integer'image(inj_plants - ip0) & ", dirty " & integer'image(frames_dirty) & ")" severity failure;
      report "PASS: (j) canary_fail and SELF_FAULT " & time'image(now - t_wd) & " after enable (bound "
           & time'image(CAN_T_BLIND) & "), verdict " & integer'image(c_last) & " (no quiet sweep); the canary's own "
           & integer'image(inj_plants - ip0) & " plants were all corrected by the scrubber - a restore-only canary passes here";
      can_ack;
      wait until can_fail = '1' for 4 ms;
      assert can_fail = '1' and c_last = 12 report "FAIL: (j) still busy after the acknowledge, not flagged again" severity failure;
      report "PASS: (j) acknowledged: flagged again while the frame stays reported";
    end if;

    -- ==== section 15 (Rev. 1.19): boot arming of the watchdog ===============
    -- Silicon (r118e): the scan starts at CTRL b0 (icap_ready) but the watchdog
    -- counted from configuration - a host that started the scrubber > 10.7 s
    -- after programming found wd_unrecoverable on a healthy device. Discriminating:
    -- after a raw reset hold icap_ready low for MORE than 4 scan timeouts (with
    -- the production timeout: 5 sim_wd_near preloads, each one a timeout that has
    -- run out - without arming each gives a fire 200 us later, the 4th the
    -- escalation; with a short -gWD_TIMEOUT_G: 5 timeouts of real time), then
    -- start: 0 fires, no unrecoverable, init + sweep + a correction as normal.
    -- Then (b): icap_ready falling AFTER arming does not disarm - the stall is caught.
    if sec(15) then
      restart("section 15 (a): boot - icap_ready (CTRL b0) low after the raw reset for > 4 scan timeouts, then started");
      s15_f0 := conv_integer(core_live(2 downto 0));
      tb_rdy <= '0';
      wait until rising_edge(clk);
      reset <= '1'; wait for 100 ns; reset <= '0';
      wait until rising_edge(clk);
      if WD_TIMEOUT_G > 60000 then
        for i in 1 to 5 loop
          wait for 50 us; wd_kick; wait for 400 us;
          assert wd_unrec = '0' and conv_integer(core_live(2 downto 0)) = s15_f0
            report "FAIL: section 15 (a): scrubber NOT started by the host, timeout " & integer'image(i)
                 & " of 5: watchdog fires " & integer'image((conv_integer(core_live(2 downto 0)) - s15_f0 + 8) mod 8)
                 & ", wd_unrecoverable=" & std_logic'image(wd_unrec) severity failure;
        end loop;
      else
        for i in 1 to 5 loop
          wait for WD_TIMEOUT_G * 10 ns + 20 us;
          assert wd_unrec = '0' and conv_integer(core_live(2 downto 0)) = s15_f0
            report "FAIL: section 15 (a): scrubber NOT started by the host, timeout " & integer'image(i)
                 & " of 5: watchdog fires " & integer'image((conv_integer(core_live(2 downto 0)) - s15_f0 + 8) mod 8)
                 & ", wd_unrecoverable=" & std_logic'image(wd_unrec) severity failure;
        end loop;
      end if;
      assert scrub_diag(0) = '0' report "section 15 (a): golden init ran without icap_ready (bench premise)" severity failure;
      tb_rdy <= '1';
      wait until scrub_diag(0) = '1' for 5 ms;
      assert scrub_diag(0) = '1' report "FAIL: section 15 (a): golden init never completed after the late start" severity failure;
      wd_wait_sweep(5 ms, "section 15 (a) sweep after the late start");
      inject(8, 21, x"00000200");
      wait_clean(6 ms, "section 15 (a) single-bit after the late start");
      assert wd_unrec = '0' and self_fault = '0' and conv_integer(core_live(2 downto 0)) = s15_f0
        report "FAIL: section 15 (a): after the late start fires=" & integer'image((conv_integer(core_live(2 downto 0)) - s15_f0 + 8) mod 8)
             & " wd_unrecoverable=" & std_logic'image(wd_unrec) severity failure;
      report "PASS: section 15 (a) icap_ready low for > 4 scan timeouts after reset: 0 fires, no unrecoverable;"
           & " started: init, sweep, single-bit corrected";
      -- (b) armed: icap_ready falling is a stall, not a disarm
      tb_rdy <= '0';
      wait for 100 us;
      wd_kick;
      wd_wait_fire(2 ms, wd_ok);
      assert wd_ok report "FAIL: section 15 (b): icap_ready low AFTER arming did not fire the watchdog (disarmed?)" severity failure;
      wd_expected := wd_expected + 1;
      tb_rdy <= '1';
      wd_wait_sweep(5 ms, "section 15 (b) sweep after the fire");
      assert wd_unrec = '0' report "FAIL: section 15 (b): unrecoverable after one fire" severity failure;
      inject(8, 21, x"00000200");
      wait_clean(6 ms, "section 15 (b) single-bit after the recovered stall");
      report "PASS: section 15 (b) icap_ready low after arming: watchdog fired (stall caught, not disarmed), recovered";
    end if;

    -- ==== section 16 (Rev. 1.20): the 0x40169C watchdog blind spot ==========
    -- Silicon 2026-11-27 (campaign/2026-11-27_followup step 4, W1): scan hung
    -- with the par-calc channel holding the port, the fabric canary's injector
    -- request pending (scan and ep held), a pass-done edge when the arbiter
    -- finally handed over (restarted abs: first fire 38.3 s), and after every
    -- reset ~1.3 sweeps then the same hang (the sweep cleared the fire count:
    -- never escalated). Each check has an evidence.sh variant that removes the
    -- matching part of the fix and must FAIL here.
    --   (a) a pass-done edge under an injector hold does not restart abs
    --   (b) the injector hold-off itself is bounded (inj timer)
    --   (c) one sweep after each reset is not a recovery: escalation comes
    if sec(16) and WD_TIMEOUT_G > 60000 then
      restart("section 16 (a): hung pass + injector request pending + pass-done edge at the hand-off");
      tb_hang <= '1';
      wait for 100 us;
      wd_p0 := pass_count;
      tb_inj_req <= '1';                     -- the canary asks for the port
      wait for 20 us;
      wd_kick;                               -- scan 200 / ep 400 us (both held by the request), abs 1 ms
      t_wd := now;
      wait for 300 us;
      wd_fault(8) <= '1';                    -- the hung pass is torn down at the hand-off: ONE pass-done edge
      wait until rising_edge(clk);
      wd_fault(8) <= '0';
      wd_wait_fire(2 ms, wd_ok);
      assert wd_ok and (now - t_wd) < 1100 us
        report "FAIL: section 16 (a): a pass-done edge at the injector hand-off restarted the absolute limit (no fire "
             & time'image(now - t_wd) & " after the preload; 1 ms were left on abs) - the 0x40169C blind spot"
        severity failure;
      assert (now - t_wd) > 900 us
        report "FAIL: section 16 (a): fired " & time'image(now - t_wd) & " after the preload, before the absolute limit"
        severity failure;
      wd_expected := wd_expected + 1;
      assert pass_count = wd_p0 report "section 16 (a): the stimulus let a sweep complete" severity failure;
      report "PASS: section 16 (a) pass-done edge under an injector hold: abs fired at "
           & time'image(now - t_wd) & " after the preload (not restarted)";
      tb_hang <= '0'; tb_inj_req <= '0';
      wd_wait_sweep(5 ms, "section 16 (a) scan after the fire");

      restart("section 16 (b): the injector hold-off is bounded (inj timer)");
      -- legitimate: the injector takes the port of a healthy scrubber for a while
      tb_inj_req <= '1';
      wait for 100 us;
      wd_f0 := core_live(2 downto 0);
      wd_inj_near <= '1'; wait until rising_edge(clk); wd_inj_near <= '0';   -- 200 us left on inj
      wait for 100 us;
      tb_inj_req <= '0';                     -- released inside the bound
      wait for 1 ms;
      assert core_live(2 downto 0) = wd_f0 and wd_unrec = '0'
        report "FAIL: section 16 (b): fired after an injector session that ended inside the inj bound" severity failure;
      -- the hang: request pending behind a stall, never let go; abs is 2**31 cycles away
      tb_hang <= '1';
      wait for 100 us;
      wd_p0 := pass_count;
      tb_inj_req <= '1';
      wait for 20 us;
      wd_inj_near <= '1'; wait until rising_edge(clk); wd_inj_near <= '0';
      t_wd := now;
      wd_wait_fire(1 ms, wd_ok);
      assert wd_ok
        report "FAIL: section 16 (b): an injector request held for ever behind a stall did not fire the inj bound (no fire "
             & time'image(now - t_wd) & " after the preload, 200 us were left) - only abs (21.5 s) bounds the hold-off"
        severity failure;
      assert (now - t_wd) > 150 us
        report "FAIL: section 16 (b): fired " & time'image(now - t_wd) & " after the inj preload (200 us left)" severity failure;
      wd_expected := wd_expected + 1;
      report "PASS: section 16 (b) injector session inside the bound: no fire; request held behind a stall: inj fired "
           & time'image(now - t_wd) & " after the preload";
      tb_hang <= '0'; tb_inj_req <= '0';
      wd_wait_sweep(5 ms, "section 16 (b) scan after the fire");

      restart("section 16 (c): the hang recurs one sweep after every reset (canary-held) - escalation");
      for i in 1 to WD_MAX_C loop
        tb_hang <= '1';
        wait for 50 us;
        tb_inj_req <= '1';
        wait for 20 us;
        wd_inj_near <= '1'; wait until rising_edge(clk); wd_inj_near <= '0';
        wd_wait_fire(1 ms, wd_ok);
        assert wd_ok report "FAIL: section 16 (c): fire " & integer'image(i) & " did not come" severity failure;
        wd_expected := wd_expected + 1;
        tb_inj_req <= '0';                   -- revoked anyway; the canary withdraws and asks again later
        tb_hang <= '0';
        wd_wait_sweep(5 ms, "section 16 (c) one sweep after the reset");
        wait until rising_edge(clk); wait until rising_edge(clk); wait until rising_edge(clk);
        assert conv_integer(wd_dbg(3 downto 0)) = i and wd_unrec = '0'
          report "FAIL: section 16 (c): after fire " & integer'image(i) & " and ONE completed sweep the consecutive count is "
               & integer'image(conv_integer(wd_dbg(3 downto 0))) & " (expected " & integer'image(i)
               & "): one sweep after a reset was taken for a recovery - the 0x40169C pattern never escalates" severity failure;
      end loop;
      wd_f0 := core_live(2 downto 0);
      tb_hang <= '1';
      wait for 50 us;
      tb_inj_req <= '1';
      wait for 20 us;
      wd_inj_near <= '1'; wait until rising_edge(clk); wd_inj_near <= '0';
      wait until wd_unrec = '1' for 1 ms;
      assert wd_unrec = '1' and core_live(2 downto 0) = wd_f0
        report "FAIL: section 16 (c): no escalation after " & integer'image(WD_MAX_C)
             & " fires each followed by one sweep: wd_unrecoverable=" & std_logic'image(wd_unrec) severity failure;
      report "PASS: section 16 (c) " & integer'image(WD_MAX_C) & " fires each followed by one sweep and the same hang:"
           & " count 1.." & integer'image(WD_MAX_C) & ", wd_unrecoverable at the next expiry";
      tb_hang <= '0'; tb_inj_req <= '0';
      sf_ack <= '1'; wait until rising_edge(clk); wait until rising_edge(clk); sf_ack <= '0';
      wd_wait_sweep(5 ms, "section 16 (c) scan after the acknowledge");
      inject(8, 21, x"00000200");
      wait_clean(6 ms, "section 16 (c) single-bit after the acknowledge");
    end if;

    -- ==== section 17 (Rev. 1.20): hit-storm counting rule and test limit ====
    -- (a) a livelock at ONE writing episode per sweep (re-scan after each write
    --     clean, next sweep dirty), test limit selected: flag after HS_TEST_G
    --     write-backs - the count accumulates across dirty sweeps;
    -- (b) the back-to-back storm with the test limit: HS_TEST_G write-backs;
    -- (c) the same one-per-sweep livelock at the production limit: HIT_STORM_G;
    -- (d) test limit selected, isolated corrections with clean sweeps between
    --     them (more than HS_TEST_G in all): no flag.
    if sec(17) and HIT_STORM_G > 0 and HS_TEST_G > 0 then
      restart("section 17 (a): livelock at one writing episode per sweep, test limit selected");
      hs_sel <= '1';
      wc0 := wr_commits; s16_w0 := conv_integer(pass_count);
      storm2 <= '1';
      inject(STORM_FRAME, STORM_WORD, STORM_MASK);
      s16_t := now;
      if self_fault /= '1' then wait until self_fault = '1' for 20 ms; end if;
      assert self_fault = '1'
        report "FAIL: section 17 (a): one-per-sweep livelock NOT flagged with the test limit selected ("
             & integer'image(wr_commits - wc0) & " write-backs in " & time'image(now - s16_t) & ")" severity failure;
      s16_n := wr_commits - wc0;
      assert s16_n >= HS_TEST_G - 1 and s16_n <= HS_TEST_G + 1
        report "FAIL: section 17 (a): flagged after " & integer'image(s16_n) & " write-backs with the test limit selected,"
             & " expected " & integer'image(HS_TEST_G) & " (test limit not honoured)" severity failure;
      report "PASS: section 17 (a) one-per-sweep livelock, test limit: flag after " & integer'image(s16_n)
           & " write-backs, " & time'image(now - s16_t) & ", ~"
           & integer'image((conv_integer(pass_count) - s16_w0 + 16) mod 16) & " (mod 16) sweeps";
      wait for 100 us;
      wc1 := wr_commits;
      wait for 500 us;
      assert wr_commits = wc1 report "FAIL: section 17 (a): scrubber kept writing after the flag" severity failure;
      storm2 <= '0';
      sf_ack <= '1'; wait until rising_edge(clk); wait until rising_edge(clk); sf_ack <= '0';
      wait_clean(6 ms, "section 17 (a) livelock removed, acknowledged,");
      wait for 300 us;
      assert self_fault = '0' report "FAIL: section 17 (a): flag back after the acknowledge" severity failure;

      -- (b) back to back, test limit
      wc0 := wr_commits;
      storm_on <= '1';
      inject(STORM_FRAME, STORM_WORD, STORM_MASK);
      if self_fault /= '1' then wait until self_fault = '1' for 20 ms; end if;
      s16_n := wr_commits - wc0;
      assert self_fault = '1' and s16_n >= HS_TEST_G - 1 and s16_n <= HS_TEST_G + 1
        report "FAIL: section 17 (b): back-to-back storm with the test limit: flag " & std_logic'image(self_fault)
             & " after " & integer'image(s16_n) & " write-backs, expected " & integer'image(HS_TEST_G) severity failure;
      report "PASS: section 17 (b) back-to-back storm, test limit: flag after " & integer'image(s16_n) & " write-backs";
      storm_on <= '0';
      sf_ack <= '1'; wait until rising_edge(clk); wait until rising_edge(clk); sf_ack <= '0';
      wait_clean(6 ms, "section 17 (b) storm removed, acknowledged,");
      wait for 300 us;

      -- (c) production limit, one per sweep
      hs_sel <= '0';
      wait until rising_edge(clk);
      wc0 := wr_commits;
      storm2 <= '1';
      inject(STORM_FRAME, STORM_WORD, STORM_MASK);
      s16_t := now;
      if self_fault /= '1' then wait until self_fault = '1' for 60 ms; end if;
      s16_n := wr_commits - wc0;
      assert self_fault = '1' and s16_n >= HIT_STORM_G - 1 and s16_n <= HIT_STORM_G + 1
        report "FAIL: section 17 (c): one-per-sweep livelock at the production limit: flag " & std_logic'image(self_fault)
             & " after " & integer'image(s16_n) & " write-backs in " & time'image(now - s16_t)
             & ", expected " & integer'image(HIT_STORM_G) severity failure;
      report "PASS: section 17 (c) one-per-sweep livelock, production limit: flag after " & integer'image(s16_n)
           & " write-backs, " & time'image(now - s16_t);
      storm2 <= '0';
      sf_ack <= '1'; wait until rising_edge(clk); wait until rising_edge(clk); sf_ack <= '0';
      wait_clean(6 ms, "section 17 (c) livelock removed, acknowledged,");
      wait for 300 us;

      -- (d) test limit, spaced corrections (as a JTAG campaign produces them)
      hs_sel <= '1';
      wc0 := wr_commits;
      for k in 0 to HS_TEST_G + 3 loop
        inject(1 + (k mod 30), 3 + (k mod 40), x"00000020");
        wait_clean(6 ms, "section 17 (d) spaced correction");
        wait for 200 us;                     -- clean sweeps between them
      end loop;
      assert self_fault = '0'
        report "FAIL: section 17 (d): test limit flagged " & integer'image(wr_commits - wc0)
             & " spaced corrections with clean sweeps between them" severity failure;
      report "PASS: section 17 (d) test limit selected, " & integer'image(wr_commits - wc0)
           & " spaced corrections (clean sweeps between): no flag";
      hs_sel <= '0';
    end if;

    -- ==== section 18 (Rev. 1.20b): canary request refused behind a held grant
    -- Silicon 2026-11-28 (campaign/2026-11-28_r120_fl step 5 (b), S5_04,
    -- r120_test 0x401820 w82 b9, canary ON): the par-calc channel HOLDS the
    -- ICAP grant, the pass frozen; the canary's request is never granted, times
    -- out every canary_op_timeout (20 ms), drops for BACKOFF_C cycles and is
    -- raised again. Rev. 1.20: inj restarted at every drop, scan and ep were
    -- cleared by every request -> first fire only at abs (21.3 s), no
    -- escalation in 60 s.
    -- Two modes:
    --   production timeout (the regression): the timers are taken near their
    --     limits with the sim_wd_near / sim_wd_inj_near preloads at moments the
    --     stimulus defines (request pending and refused);
    --   scaled (-gWD_TIMEOUT_G=2684355 -gSECTION_G=18, evidence run): one
    --     timeout = 2**28/100 cycles, so the bench canary's 200 us op timeout
    --     is the silicon 20 ms on the same scale; NO preload, the real times
    --     are compared with the board criteria (3.5 s first fire, 20 s
    --     escalation).
    --   (a) S5_04 itself: real scrubber_canary + sim_hang_grant: first fire,
    --       count 1..WD_MAX_C, wd_unrecoverable at the next expiry
    --   (b) injector GRANTED (port held: scan, ep paused) and its request
    --       dropping every op timeout: the ACCUMULATED inj bound fires
    --   (c) no false fire: healthy scan, canary on, injector sessions that add
    --       up to more than the bound, completed sweeps between them
    if sec(18) and WD_TIMEOUT_G > 60000 then
      restart("section 18 (a): par-calc holds the grant, the canary's request refused and re-raised (S5_04)");
      tb_can_en <= '1';
      can_wait_pass(1, 3 ms, "section 18 (a) canary before the stall");
      tb_hang_g <= '1';                      -- the stall: grant held, pass frozen
      s18_t0 := now; s18_tp := now;
      wait for 100 us;                       -- the group in flight (and a canary op holding the port) ends
      wd_p0 := pass_count;
      s18_d0 := inj_drops;
      for i in 1 to WD_MAX_C + 1 loop
        wd_f0 := core_live(2 downto 0);
        if WD_PROD18 then
          -- the canary's request pending and refused: scan / ep / abs near their limits
          if not (core_live(25) = '1' and core_live(26) = '0') then
            wait until core_live(25) = '1' and core_live(26) = '0' for 3 ms;
          end if;
          wait until rising_edge(clk);
          assert core_live(25) = '1' and core_live(26) = '0'
                 and core_live(21) = '1' and core_live(24) = '1'   -- arb_dbg: grant 001 (par-calc), granted
            report "FAIL: section 18 (a): expiry " & integer'image(i)
                 & ": no refused canary request pending behind the par-calc grant" severity failure;
          wd_kick;
          t_wd := now;
          if i <= WD_MAX_C then
            wd_wait_fire(900 us, wd_ok);     -- abs was preloaded 1 ms short: a fire before it is scan/ep/inj
            assert wd_ok
              report "FAIL: section 18 (a): expiry " & integer'image(i) & ": no fire within 900 us of the preload"
                   & " (scan 200 us / ep 400 us left, abs 1 ms): the refused, re-raised canary request still"
                   & " clears or holds the scan timer - first fire only at abs (silicon S5_04: 21.3 s)" severity failure;
            assert (now - t_wd) > 150 us
              report "FAIL: section 18 (a): fired " & time'image(now - t_wd) & " after the preload (200 us left)"
              severity failure;
          else
            wait until wd_unrec = '1' for 900 us;
          end if;
        else
          if i <= WD_MAX_C then
            wd_wait_fire(2 * T18, wd_ok);
            assert wd_ok
              report "FAIL: section 18 (a) [scaled]: fire " & integer'image(i) & " did not come within 2 timeouts ("
                   & time'image(2 * T18) & ") of the previous expiry" severity failure;
          else
            wait until wd_unrec = '1' for 2 * T18;
          end if;
          report "section 18 (a) [scaled]: expiry " & integer'image(i) & " at " & time'image(now - s18_t0)
               & " after the stall (" & time'image(now - s18_tp) & " after the previous; silicon-equivalent x100: "
               & time'image((now - s18_t0) * 100) & ")";
          if i = 1 then
            assert (now - s18_t0) <= T18_FIRE
              report "FAIL: section 18 (a) [scaled]: first fire " & time'image(now - s18_t0) & " after the stall > "
                   & time'image(T18_FIRE) & " (3.5 s on this scale)" severity failure;
          end if;
          assert (now - s18_tp) > (T18 * 9) / 10
            report "FAIL: section 18 (a) [scaled]: expiry " & integer'image(i) & " only " & time'image(now - s18_tp)
                 & " after the previous one (one timeout = " & time'image(T18) & ")" severity failure;
          s18_tp := now;
        end if;
        if i <= WD_MAX_C then
          wd_expected := wd_expected + 1;
          wait for 2 us;
          assert conv_integer(wd_dbg(3 downto 0)) = i and wd_unrec = '0'
            report "FAIL: section 18 (a): after fire " & integer'image(i) & " the consecutive count is "
                 & integer'image(conv_integer(wd_dbg(3 downto 0))) & ", wd_unrecoverable="
                 & std_logic'image(wd_unrec) severity failure;
        end if;
      end loop;
      assert wd_unrec = '1' and core_live(2 downto 0) = wd_f0
        report "FAIL: section 18 (a): no escalation after " & integer'image(WD_MAX_C)
             & " fires under the S5_04 stall: wd_unrecoverable=" & std_logic'image(wd_unrec) severity failure;
      assert pass_count = wd_p0 report "section 18 (a): the stimulus let a sweep complete" severity failure;
      assert inj_drops - s18_d0 >= 2
        report "section 18 (a): the canary request did not drop and come back (" & integer'image(inj_drops - s18_d0)
             & " drops) - not the S5_04 pattern" severity failure;
      if WD_PROD18 then
        report "PASS: section 18 (a) S5_04 stall (par-calc holds the grant, canary request refused, "
             & integer'image(inj_drops - s18_d0) & " drops/re-raises): " & integer'image(WD_MAX_C)
             & " fires, each within 900 us of a preload made while the request was pending, wd_unrecoverable at"
             & " the next expiry, " & time'image(now - s18_t0) & " after the stall";
      else
        report "PASS: section 18 (a) [scaled] S5_04 stall: first fire within " & time'image(T18_FIRE)
             & " (3.5 s), wd_unrecoverable " & time'image(now - s18_t0) & " after the stall (silicon-equivalent "
             & time'image((now - s18_t0) * 100) & "; criterion 20 s), " & integer'image(inj_drops - s18_d0)
             & " canary request drops/re-raises";
        assert (now - s18_t0) <= T18_ESC
          report "FAIL: section 18 (a) [scaled]: escalation " & time'image(now - s18_t0) & " after the stall > "
               & time'image(T18_ESC) & " (20 s on this scale)" severity failure;
      end if;
      -- the stall bit goes away; the frozen pass needs one more reset (as on silicon)
      tb_hang_g <= '0';
      can_ack;
      if WD_PROD18 then
        wd_kick;
        wd_wait_fire(1 ms, wd_ok);
      else
        wd_wait_fire(T18 + 1 ms, wd_ok);
      end if;
      if wd_ok then wd_expected := wd_expected + 1; end if;
      wd_wait_sweep(5 ms, "section 18 (a) scan after the stall and the acknowledge");

      restart("section 18 (b): injector granted, its request dropping every op timeout - inj accumulates");
      tb_hang <= '1';                        -- par-calc starved: the injector gets the port
      wait for 50 us;
      wd_p0 := pass_count;
      tb_inj_req <= '1';                     -- canary off: the AXI request goes straight to the injector
      wait for 20 us;
      assert core_live(26) = '1' report "section 18 (b): the injector was not granted" severity failure;
      wd_f0 := core_live(2 downto 0);
      s18_d0 := inj_drops;
      if WD_PROD18 then
        s18_per := 50 us;                    -- 4 drops inside the 200 us left
        wd_inj_near <= '1'; wait until rising_edge(clk); wd_inj_near <= '0';
      else
        s18_per := CAN_OPT_C * 10 ns;        -- 200 us = silicon 20 ms on this scale
      end if;
      t_wd := now;
      wd_ok := false;
      if WD_PROD18 then s18_tp := 1 ms; else s18_tp := T18_FIRE + 1 ms; end if;   -- give-up time
      while not wd_ok and (now - t_wd) < s18_tp loop
        wd_wait_fire(s18_per - 10 us, wd_ok);
        if not wd_ok then
          tb_inj_req <= '0';                 -- dropped for ~BACKOFF_C cycles, raised again
          wait for 10 us;
          tb_inj_req <= '1';
          wd_ok := core_live(2 downto 0) /= wd_f0;
        end if;
      end loop;
      if WD_PROD18 then
        assert wd_ok and (now - t_wd) < 600 us
          report "FAIL: section 18 (b): injector granted, request dropped every " & time'image(s18_per)
               & ": no fire " & time'image(now - t_wd) & " after the inj preload (200 us left, "
               & integer'image(inj_drops - s18_d0) & " drops) - each drop restarts the injector bound"
          severity failure;
        assert (now - t_wd) > 150 us
          report "FAIL: section 18 (b): fired " & time'image(now - t_wd) & " after the inj preload (200 us left)"
          severity failure;
      else
        assert wd_ok and (now - t_wd) <= T18_FIRE
          report "FAIL: section 18 (b) [scaled]: injector granted, request dropped every " & time'image(s18_per)
               & ": no fire within " & time'image(T18_FIRE) & " (3.5 s) - each drop restarts the injector bound"
          severity failure;
      end if;
      wd_expected := wd_expected + 1;
      assert pass_count = wd_p0 report "section 18 (b): the stimulus let a sweep complete" severity failure;
      report "PASS: section 18 (b) injector granted, request dropped every " & time'image(s18_per) & " ("
           & integer'image(inj_drops - s18_d0) & " drops): accumulated inj fired " & time'image(now - t_wd)
           & " after the start";
      tb_inj_req <= '0'; tb_hang <= '0';
      wd_wait_sweep(5 ms, "section 18 (b) scan after the fire");

      restart("section 18 (c): healthy scan, canary on, injector sessions between sweeps - no fire");
      tb_can_en <= '1';
      can_wait_pass(1, 3 ms, "section 18 (c) canary running");
      wd_f0 := core_live(2 downto 0);
      s18_c0 := inj_cycles;
      s18_p0 := pass_count;
      s18_sw := 0;
      if WD_PROD18 then
        -- ONE preload of everything: inj 200 us short, scan 200 / ep 400 us, abs 1 ms;
        -- then six 150 us sessions (900 us of injector time) with sweeps between
        wd_kick;
        wd_inj_near <= '1'; wait until rising_edge(clk); wd_inj_near <= '0';
        for k in 1 to 6 loop
          tb_inj_req <= '1'; wait for 150 us; tb_inj_req <= '0';
          wd_wait_sweep(3 ms, "section 18 (c) sweep after a session"); s18_sw := s18_sw + 1;
          wait for 50 us;
        end loop;
        assert inj_cycles - s18_c0 > 20000
          report "section 18 (c): vacuous - only " & integer'image(inj_cycles - s18_c0)
               & " injector cycles after the preload (20000 left)" severity failure;
      else
        -- 140 ms-equivalent sessions (twice a slow JTAG inject) every 200 ms-equivalent,
        -- until the injector time adds up to 1.25 timeouts
        while inj_cycles - s18_c0 < (WD_TIMEOUT_G / 4) * 5 loop
          tb_inj_req <= '1'; wait for 1400 us; tb_inj_req <= '0';
          wd_wait_sweep(3 ms, "section 18 (c) sweep after a session"); s18_sw := s18_sw + 1;
          wait for 550 us;
          assert core_live(2 downto 0) = wd_f0 report "FAIL: section 18 (c) [scaled]: false fire" severity failure;
        end loop;
      end if;
      assert core_live(2 downto 0) = wd_f0 and wd_unrec = '0'
        report "FAIL: section 18 (c): the watchdog fired on a healthy scan (canary on, "
             & integer'image(inj_cycles - s18_c0) & " injector cycles in " & integer'image(s18_sw)
             & " sessions, completed sweeps between them)" severity failure;
      report "PASS: section 18 (c) healthy scan, canary on: " & integer'image(s18_sw) & " injector sessions, "
           & integer'image(inj_cycles - s18_c0) & " injector request/grant cycles in total (bound left "
           & "after the preload: 20000 / scaled: " & integer'image(WD_TIMEOUT_G) & "), sweeps between them: no fire";
      tb_can_en <= '0';
      can_wait_idle;
    end if;

    -- ==== summary ===========================================================
    report "AUDIT: " & integer'image(wr_commits) & " write-backs; " & integer'image(worse_commits)
         & " made a frame worse (" & integer'image(xfail_worse) & " of them in " & integer'image(xfail_n)
         & " XFAIL check(s)); " & integer'image(noop_commits) & " changed nothing; XPASS: "
         & integer'image(xpass_n);
    if worse_commits > xfail_worse then
      -- only reachable with AUDIT_WARN_G (otherwise the first one was fatal)
      report "WARNING: " & integer'image(worse_commits - xfail_worse)
           & " write-back(s) made a frame worse outside the XFAIL checks (AUDIT_WARN_G)";
    end if;
    -- a watchdog recovery nobody asked for means a hang was silently repaired
    assert conv_integer(core_live(2 downto 0)) = wd_expected mod 8
      report "FAIL: the watchdog fired " & integer'image(conv_integer(core_live(2 downto 0)))
           & " time(s) (mod 8), this bench provoked " & integer'image(wd_expected) severity failure;
    if SECTION_G = 0 then
      report "==== CORE CLOSED-LOOP TB: ALL CHECKS PASSED ====";
    else
      report "==== section " & integer'image(SECTION_G) & " passed (partial run, SECTION_G) ====";
    end if;
    sim_done <= true;
    wait;
  end process;
end architecture;
