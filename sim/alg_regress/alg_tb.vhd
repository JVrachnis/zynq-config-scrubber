-- ============================================================================
-- alg_tb: correction-algorithm regression bench (Rev. 1.17, sim/alg_regress).
--
-- Derived from sim/core_tb/core_tb.vhd as of c60f688 with the edits of the
-- 2026-11-23 audit bench (campaign/2026-11-23_audit/repro/gen_audit_tb.py):
-- the engine, the DUT hookup and the ICAP protocol model are core_tb's; added
--   * generics SCEN / S_TB / G_TB / DYN_FRAME / DYN_PAT / ECC_REAL
--   * a faithful Frame-ECC model for word 50 bits 12:0 (check bit n -> 2**n,
--     bit 12 -> overall parity only) and no ECCERROR for a zero syndrome
--   * hold_correction driven, gated core clock (FREEZE_CLK model)
--   * a per-write audit: every FDRI commit is compared with the bench golden
--     image -> "AUDIT COMMIT idx= before= after= new=", and
--     "AUDIT VIOLATION never-write-worse" when a correct bit is written wrong
--   * the scenario stimulus at the end of the file (one per run, -gSCEN=n)
-- This file is self-contained on purpose: it does not track later changes of
-- core_tb.vhd. Run through run.sh.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.all;
use work.log2_pkg.all;
use work.icape_common.all;

entity alg_tb is
  generic (SCEN : integer := 1; S_TB : integer := 2; G_TB : integer := 64;
           DYN_FRAME : integer := 40; DYN_PAT : integer := 0; ECC_REAL : boolean := true);
end alg_tb;

architecture tb of alg_tb is
  constant BW   : integer := 32;
  constant WPF  : integer := 101;
  constant FAW  : integer := 26;
  constant NFR  : integer := 72;          -- modelled frames (two 36-minor columns)
  constant GRP  : integer := 64;          -- max_frames_per_group
  -- 2026 multi-column geometry (mirrors measured silicon structure):
  -- col0 = FAR 0x00..0x23 (36 minors) -> mem 0..35
  -- col1 = FAR 0x80..0xA3 (36 minors) -> mem 36..71   (jump at the crossing)
  -- FAR >= 0xA4: invalid region (garbage frames, constant 0x653 flags)
  constant COL_MIN : integer := 36;
  -- interleave depth under test (power of two); same-subgroup pair = (PAIR_A, PAIR_A+S)
  constant PAIR_A  : integer := 12;
  constant COL1_BASE : integer := 16#80#;
  constant FAR_END : integer := COL1_BASE + COL_MIN;  -- 0xA4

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
  signal hold_corr : std_logic := '0';
  signal clk_core : std_logic := '0';
  signal freeze_req : std_logic := '0';
  signal wr_toggle : std_logic := '0';
  signal worse_commits, noop_commits, good_commits : integer := 0;
  signal dyn_req, dyn_ack : std_logic := '0';
  function far_of(idx : integer) return integer is
  begin
    if idx < 36 then return idx; else return idx - 36 + 16#80#; end if;
  end;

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
  skip_mon: process(clk) begin if rising_edge(clk) then if core_live(3) = '1' then skip_seen <= '1'; end if; end if; end process;
  clkgen: process
  begin
    while not sim_done loop
      clk <= '1'; if freeze_req = '0' then clk_core <= '1'; end if;
      wait for 5 ns;
      clk <= '0'; clk_core <= '0';
      wait for 5 ns;
    end loop;
    wait;
  end process;
  icap_ready <= '1';

  dut: entity work.scrubber_ip
    generic map (
      -- TB masked list: frame 40 is modeled as a dynamic frame (see engine)
      masked_frames => (0 => conv_std_logic_vector(far_of(DYN_FRAME), FAW),  -- DYN_FRAME's FAR
                        1 => conv_std_logic_vector(63, FAW)),
      wd_timeout_cycles => 20000,  -- 200 us in TB (init ~74 us, passes ~10 us)
      -- TB two-column geometry (matches the engine's FAR map)
      top_col_minors => (0 => COL_MIN, 1 => COL_MIN, others => 0),
      bot_col_minors => (others => 0),
      subgroups_per_group => S_TB,
      max_frames_per_group => G_TB,
      syndromes_mem_entries => 2*G_TB
    )
    port map (
      clk => clk_core, reset => reset,
      enable => '1', golden_pmem_init => '1',
      start_frame_addr => conv_std_logic_vector(0, FAW),
      end_frame_addr   => conv_std_logic_vector(FAR_END, FAW),
      status_state => open, heartbeat => open,
      hold_correction => hold_corr,
      clk_free => clk, icap_idle => open, test_dbg => open, core_live => core_live,
      scrub_diag => scrub_diag, pcalc_dbg => pcalc_dbg,
      sim_gm_corrupt_pulse => gm_hit, sim_gm_corrupt_addr => gm_addr,
      sim_gm_corrupt_mask => gm_mask, sim_tmr_flip => tmr_flip, sim_hang => tb_hang,
      corr_frame_addr => open, corr_frame_data => open, corr_frame_valid => open,
      parity_frame_addr => open, parity_frame_data => open, parity_frame_valid => open,
      icap_csn => icap_csn, icap_rd_wrn => icap_rd_wrn,
      icap_wrdata => icap_wrdata, icap_rddata => icap_rddata,
      icap_ready => icap_ready, icap_clk => icap_clk,
      fecc_syndromevalid => fecc_valid, fecc_eccerror => fecc_ecc,
      fecc_syndrome => fecc_syndrome, fecc_crcerror => fecc_crc,
      fecc_far => fecc_far, fecc_synword => fecc_synword,
      fecc_synbit => fecc_synbit, fecc_eccerrorsingle => fecc_single,
      inject_request => '0', inject_grant => open, inject_start => '0',
      inject_stop => '0', inject_write_command => '0',
      inject_register_access => '0', inject_desync => '0',
      inject_busy => open, inject_synced => open,
      inject_data_in_fetch => open, inject_data_out_valid => open,
      inject_frame_addr => (others=>'0'), inject_num_of_frames => (others=>'0'),
      inject_cur_frame_index => open, inject_cur_word_index => open,
      inject_data_in => (others=>'0'), inject_data_out => open);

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
    variable a_before, a_after, a_new : integer;
    variable aw, ad : std_logic_vector(31 downto 0);

    -- FAR -> modelled frame index; -1 = invalid region
    function far2idx(fa : integer) return integer is
    begin
      if fa >= 0 and fa < COL_MIN then return fa; end if;
      if fa >= COL1_BASE and fa < COL1_BASE + COL_MIN then
        return fa - COL1_BASE + COL_MIN;
      end if;
      return -1;
    end function;
    -- device FAR auto-advance incl. the column jump
    function far_next(fa : integer) return integer is
    begin
      if fa = COL_MIN - 1 then return COL1_BASE; end if;
      return fa + 1;
    end function;

    procedure frame_flags(f : integer) is
    begin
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
            if ECC_REAL and wi = 50 and bi <= 12 then
              if bi < 12 then syn(bi) := not syn(bi); end if;   -- check bit n -> syndrome 2**n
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

      -- a difference whose syndrome is zero raises no flag on the device
      if nbits = 0 or (ECC_REAL and syn = "0000000000000") then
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
      dyn_ack <= '0';
      if dyn_req = '1' and dyn_ack = '0' then
        mem(DYN_FRAME)(17) := mem(DYN_FRAME)(17) xor x"00F00F00";
        mem(DYN_FRAME)(64) := mem(DYN_FRAME)(64) xor x"0000A5A5";
        -- the 16 bits above have Frame-ECC syndrome ZERO (each nibble group
        -- cancels): the content change is invisible to the ECC. DYN_PAT = 1
        -- adds one bit, which gives the change a non-zero syndrome.
        if DYN_PAT = 1 then
          mem(DYN_FRAME)(80) := mem(DYN_FRAME)(80) xor x"00000040";
        end if;
        dyn_ack <= '1';
        report "ENGINE: dynamic frame content changed (16 bits)";
      end if;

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
                  rf := far_reg; rw := 0; dummy_left := WPF;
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
                  wr_toggle <= not wr_toggle;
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
                  n_far := conv_std_logic_vector(far_next(rf), FAW);
                end if;
              else
                if far_pend > 1 then
                  far_pend := far_pend - 1;
                elsif far_pend = 1 then
                  -- FAR steps to the next frame's successor a few cycles after
                  -- the pulse (silicon: when readback enters the next frame)
                  n_far := conv_std_logic_vector(far_next(rf), FAW);
                  far_pend := 0;
                end if;
                if far2idx(rf) >= 0 then
                  rnext := bswap(mem(far2idx(rf))(rw));
                else
                  rnext := bswap(x"BAD0BAD0");
                end if;
                rw := rw + 1;
                if rw = WPF then
                  frame_flags(far2idx(rf));
                  rw := 0; rf := far_next(rf);
                  far_pend := 4;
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
                if far2idx(far_reg) >= 0 then
                  a_before := 0; a_after := 0; a_new := 0;
                  for wi in 0 to WPF-1 loop
                    ad := mem(far2idx(far_reg))(wi) xor golden(far2idx(far_reg))(wi);
                    aw := wf_buf(wi) xor golden(far2idx(far_reg))(wi);
                    for bi in 0 to BW-1 loop
                      if ad(bi) = '1' then a_before := a_before + 1; end if;
                      if aw(bi) = '1' then
                        a_after := a_after + 1;
                        if ad(bi) = '0' then a_new := a_new + 1; end if;
                      end if;
                    end loop;
                  end loop;
                  report "AUDIT COMMIT idx=" & integer'image(far2idx(far_reg))
                       & " before=" & integer'image(a_before) & " after=" & integer'image(a_after)
                       & " new=" & integer'image(a_new);
                  if a_new > 0 then
                    worse_commits <= worse_commits + 1;
                    report "AUDIT VIOLATION never-write-worse: frame idx " & integer'image(far2idx(far_reg))
                         & " written with " & integer'image(a_new) & " bits that were correct before";
                  elsif a_after = a_before and a_before > 0 then
                    noop_commits <= noop_commits + 1;
                  else
                    good_commits <= good_commits + 1;
                  end if;
                  for wi in 0 to WPF-1 loop
                    mem(far2idx(far_reg))(wi) := wf_buf(wi);
                  end loop;
                  wr_commits <= wr_commits + 1;
                  count_dirty;
                  report "ENGINE: FDRI commit to frame idx " & integer'image(far2idx(far_reg))
                         & " (far " & integer'image(far_reg) & ")";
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
  -- ==========================================================================
  -- Stimulus: one scenario per run, selected with -gSCEN=n. Every FDRI commit
  -- is audited by the engine (AUDIT COMMIT / AUDIT VIOLATION); the scenario
  -- ends with one REGRESS line that run.sh judges.
  -- ==========================================================================
  check: process
    constant SG_A : integer := 8;            -- reference frame, column 0
    variable tc, tw : integer;
    procedure inject(f, w : integer; m : std_logic_vector(31 downto 0)) is
    begin
      inj_frame <= f; inj_word <= w; inj_mask <= m;
      inj_req <= '1';
      wait until inj_ack = '1' for 1 us;
      assert inj_ack='1' report "inject ack timeout" severity failure;
      inj_req <= '0';
      wait until rising_edge(clk);
    end procedure;
    procedure settle_init is
    begin
      reset <= '1'; wait for 100 ns; reset <= '0';
      wait until scrub_diag(0) = '1' for 5 ms;
      assert scrub_diag(0)='1' report "golden-parity init never completed" severity failure;
      wait for 300 us;
      assert wr_commits = 0 report "write-back during clean scan" severity failure;
    end procedure;
    -- wait until the Frame-ECC FAR output shows v (scan position marker)
    procedure wait_far(v : integer) is
    begin
      loop
        wait until rising_edge(clk);
        exit when conv_integer(fecc_far) = v;
      end loop;
    end procedure;
    -- staging: flags withheld while the upsets are planted, released while the
    -- scan is at FAR v (pick v in the OTHER column for a complete first view)
    procedure stage is
    begin
      hold_corr <= '1';
      wait for 2 us;
    end procedure;
    procedure release_at(v : integer) is
    begin
      wait for 150 us;
      wait_far(v);
      hold_corr <= '0';
    end procedure;
    procedure wait_clean_or(timeout : time) is
      variable t0 : time;
    begin
      t0 := now;
      while frames_dirty /= 0 and (now - t0) < timeout loop
        wait for 10 us;
      end loop;
    end procedure;
    procedure wait_skip_or(timeout : time) is
    begin
      if skip_seen /= '1' then wait until skip_seen = '1' for timeout; end if;
    end procedure;
    -- final verdict line: settle, then measure the write-back rate over 0.5 ms
    procedure finish is
      variable c : integer;
    begin
      wait for 400 us;
      c := wr_commits;
      wait for 500 us;
      report "REGRESS scen=" & integer'image(SCEN) & " S=" & integer'image(S_TB)
           & " G=" & integer'image(G_TB)
           & " commits=" & integer'image(wr_commits)
           & " good=" & integer'image(good_commits)
           & " worse=" & integer'image(worse_commits)
           & " noop=" & integer'image(noop_commits)
           & " dirty=" & integer'image(frames_dirty)
           & " rate=" & integer'image(wr_commits - c)
           & " skip=" & std_logic'image(skip_seen)
           & " init=" & std_logic'image(scrub_diag(0));
    end procedure;
  begin
    settle_init;
    case SCEN is
      -- ---- (a) partial view, CERN_0 pattern (audit scenarios 1/11/12) ------
      -- frames 8,9 present but not seen by the detecting pass (flags released
      -- while the scan is between 9 and 26); 26,27 seen.
      when 1 | 11 | 12 =>
        hold_corr <= '1';
        if SCEN = 1 then
          inject(8, 50, x"00000004"); inject(9, 50, x"00000002");
        elsif SCEN = 11 then
          inject(8, 10, x"00000008"); inject(9, 11, x"00000010");
        else
          inject(8, 50, x"00000400"); inject(9, 50, x"00000800");
        end if;
        inject(26, 92, x"08000000"); inject(27, 92, x"08000000");
        wait for 200 us;
        wait_far(16);
        hold_corr <= '0';
        wait for 3 ms;
      -- ---- (f) same bit position, partial view: 8 unseen, 24 seen ----------
      when 13 =>
        hold_corr <= '1';
        inject(8, 92, x"08000000"); inject(24, 92, x"08000000");
        wait for 200 us;
        wait_far(16);
        hold_corr <= '0';
        wait for 3 ms;
      -- ---- (b) upset between the detecting pass and the compare pass -------
      -- 6: second upset single-bit, 61: double-bit, both in a same-subgroup
      -- frame (21) the detecting pass has already read
      when 6 | 61 =>
        inject(5, 10, x"00000008");
        if pcalc_dbg(7) /= '1' then wait until pcalc_dbg(7) = '1' for 2 ms; end if;
        assert pcalc_dbg(7) = '1' report "episode never started" severity failure;
        wait_far(30);
        if SCEN = 6 then inject(21, 30, x"00000040");
        else             inject(21, 30, x"000000C0"); end if;
        wait_clean_or(4 ms);
      -- ---- two-frame event landing while the scan is inside the column -----
      when 62 =>
        wait for 100 us;
        wait_far(16);
        inject(8, 10, x"00000008"); inject(24, 30, x"00000040");
        wait_clean_or(4 ms);
      -- ---- (c) beyond-capacity group, mark-and-skip expiry mid-column ------
      -- needs the scratch RTL with the shortened skip timer (run.sh SKIPFAST)
      when 7 =>
        inject(8, 5, x"00010001");
        inject(8 + 9*S_TB, 9, x"00100010");
        wait_skip_or(10 ms);
        for k in 1 to 6 loop
          wait for 1 ms;
          exit when worse_commits > 0;
        end loop;
      -- ---- D4: gated core clock (test builds) ------------------------------
      when 8 =>
        inject(5, 10, x"00000008");
        wait on wr_toggle for 3 ms;        -- correction write burst has started
        wait for 300 ns;
        freeze_req <= '1';
        wait for 60 us;
        report "REGRESS-NOTE scen=8 while frozen: commits=" & integer'image(wr_commits)
             & " worse=" & integer'image(worse_commits);
        tc := wr_commits; tw := worse_commits;
        freeze_req <= '0';
        wait for 3 ms;
        report "REGRESS-NOTE scen=8 after thaw: commits=" & integer'image(wr_commits - tc)
             & " worse=" & integer'image(worse_commits - tw);
      when 81 =>
        inject(5, 10, x"00000008");
        if pcalc_dbg(7) /= '1' then wait until pcalc_dbg(7) = '1' for 2 ms; end if;
        wait until pcalc_dbg(2 downto 0) = "000" for 1 ms;   -- detecting pass over
        wait until pcalc_dbg(2 downto 0) = "010" for 1 ms;   -- compare pass streaming
        wait for 5 us;
        freeze_req <= '1'; wait for 3 us; freeze_req <= '0';
        wait_clean_or(4 ms);
      -- ---- garbage parity: corrections in the last scanned column (D1) -----
      when 2 =>
        inject(36, 20, x"00000030");
        wait_clean_or(3 ms);
        wait for 200 us;
        inject(60, 5, x"00000001");
        wait_clean_or(3 ms);
      -- ---- D5: masked (dynamic) frame changes content; -gDYN_FRAME=30 ------
      -- 5 : then a single-bit upset in the dynamic frame's subgroup
      -- 51: then a double-bit upset there (run with -gDYN_PAT=1: the content
      --     change has a non-zero syndrome)
      -- 52: the same with DYN_PAT=0 (zero-syndrome change): the documented
      --     residual hole of the syndrome-consistency check
      when 5 | 51 | 52 =>
        dyn_req <= '1'; wait until dyn_ack = '1' for 1 us; dyn_req <= '0';
        wait for 300 us;
        if SCEN = 5 then inject(DYN_FRAME - 2*S_TB, 3, x"00000001");
        else             inject(DYN_FRAME - 2*S_TB, 3, x"00000003"); end if;
        wait for 2 ms;
      -- ---- (e) capacity, FINDINGS 14.2 cases A..H (complete first view) ----
      when 20 =>                                   -- A: singles, two columns
        stage; inject(10, 5, x"00000001"); inject(50, 30, x"00000100");
        release_at(COL1_BASE + 20); wait_clean_or(4 ms);
      when 21 =>                                   -- B: two singles, two subgroups
        stage; inject(SG_A, 5, x"00000001"); inject(SG_A + 1, 30, x"00000100");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 22 =>                                   -- C: two singles, one subgroup
        stage; inject(SG_A, 5, x"00000001"); inject(SG_A + S_TB, 30, x"00000100");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 23 =>                                   -- C: four singles, one subgroup
        stage;
        inject(SG_A, 5, x"00000001");          inject(SG_A + S_TB, 30, x"00000100");
        inject(SG_A + 2*S_TB, 61, x"00010000"); inject(SG_A + 3*S_TB, 99, x"80000000");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 24 =>                                   -- D: one adjacent double
        stage; inject(SG_A, 40, x"00000030");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 25 =>                                   -- F: two doubles, two subgroups
        stage; inject(SG_A, 40, x"00000030"); inject(SG_A + 1, 41, x"00000C00");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 26 =>                                   -- E': double + single, one subgroup
        stage; inject(SG_A, 40, x"00000030"); inject(SG_A + S_TB, 7, x"00000002");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 27 =>                                   -- H: doubles, two columns
        stage; inject(10, 40, x"00000030"); inject(50, 41, x"00000C00");
        release_at(COL1_BASE + 20); wait_clean_or(4 ms);
      when 28 =>                                   -- E: two doubles, one subgroup
        stage; inject(SG_A, 40, x"00000030"); inject(SG_A + S_TB, 41, x"00000C00");
        release_at(COL1_BASE + 8); wait_skip_or(4 ms);
      when 29 =>                                   -- G: four doubles, two per subgroup
        stage;
        inject(SG_A, 40, x"00000030");     inject(SG_A + S_TB, 41, x"00000C00");
        inject(SG_A + 1, 42, x"00030000"); inject(SG_A + 1 + S_TB, 43, x"C0000000");
        release_at(COL1_BASE + 8); wait_skip_or(4 ms);
      when 30 =>                                   -- odd >= 3 in one frame, alone:
        -- 0x38 aliases to (w,2), the spread triple to (19,10): located but
        -- not confirmed by the parity -> whole-frame reconstruction
        stage; inject(SG_A, 40, x"00000038");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
        stage; inject(SG_A + 1, 3, x"00000001"); inject(SG_A + 1, 50, x"00100000");
        inject(SG_A + 1, 97, x"40000000");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
        -- three bits whose syndrome is NOT a bit position (words 0,1,2 bit 0)
        stage; inject(SG_A, 0, x"00000001"); inject(SG_A, 1, x"00000001");
        inject(SG_A, 2, x"00000001");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 31 =>                                   -- lone check-bit upsets
        inject(SG_A, 50, x"00000001"); wait_clean_or(3 ms); wait for 100 us;
        inject(SG_A, 50, x"00000020"); wait_clean_or(3 ms); wait for 100 us;
        inject(SG_A, 50, x"00000400"); wait_clean_or(3 ms); wait for 100 us;
        inject(SG_A, 50, x"00000800"); wait_clean_or(3 ms); wait for 100 us;
        inject(SG_A, 50, x"00001000"); wait_clean_or(3 ms);
      when 32 =>                                   -- double + check bit, one subgroup
        stage; inject(SG_A, 40, x"00000030"); inject(SG_A + S_TB, 50, x"00000008");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 33 =>                                   -- adjacent frames, one bit each
        stage;
        for k in 0 to 3 loop inject(SG_A + k, 20 + k, x"00000100"); end loop;
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 34 =>                                   -- whole-frame cases around the check bits
        -- word 50 bits 13:12 (overall-parity bit + first data bit), bits 12:11
        -- (two check bits), and six spread bits in one frame (even, flagged)
        stage; inject(SG_A, 50, x"00003000");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
        stage; inject(SG_A + 1, 50, x"00001800");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
        stage; inject(SG_A, 3, x"00000011"); inject(SG_A, 60, x"00008100");
        inject(SG_A, 99, x"80000001");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      -- ---- (f) the same bit position in two frames of one subgroup ---------
      when 40 =>                                   -- data bit
        stage; inject(SG_A, 92, x"08000000"); inject(SG_A + S_TB, 92, x"08000000");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 41 | 42 | 43 =>                         -- check bit 2 / 10 / 12
        stage;
        if SCEN = 41 then    inject(SG_A, 50, x"00000004"); inject(SG_A + S_TB, 50, x"00000004");
        elsif SCEN = 42 then inject(SG_A, 50, x"00000400"); inject(SG_A + S_TB, 50, x"00000400");
        else                 inject(SG_A, 50, x"00001000"); inject(SG_A + S_TB, 50, x"00001000");
        end if;
        release_at(COL1_BASE + 8);
        wait for 2 ms;
      when 44 =>                                   -- three frames, same data bit
        stage;
        inject(SG_A, 92, x"08000000"); inject(SG_A + S_TB, 92, x"08000000");
        inject(SG_A + 2*S_TB, 92, x"08000000");
        release_at(COL1_BASE + 8); wait_clean_or(4 ms);
      when 45 =>                                   -- same check bit in frames 8 and 26 of
        stage;                                     -- the CERN_0 aftermath (0x1004 twice)
        inject(8, 50, x"00000004");  inject(9, 50, x"00000002");
        inject(26, 50, x"00000004"); inject(27, 50, x"00000002");
        release_at(COL1_BASE + 8);
        wait for 2 ms;
      -- ---- ECC-invisible frame (zero Frame-ECC syndrome) in an ORDINARY frame --
      -- Four adjacent bits starting at a multiple of four (word 20, bits 7:4)
      -- have syndrome zero: the frame raises no flag, only the vertical parity
      -- of its subgroup carries the difference.
      -- 53: then a single-bit upset in another frame of the subgroup: the
      --     located bit is written alone (row 2), nothing is imported; the
      --     invisible frame stays wrong and undetected (dirty = 1)
      -- 54: then a double-bit upset there: whole-frame reconstruction imports
      --     the four bits - KNOWN LIMITATION (the syndrome check cannot see it)
      -- 55: the invisible frame alone: never detected, never written
      -- 56: then a single-bit upset at one of the SAME four positions (20,4):
      --     the parity bit there cancels, row 2 is not confirmed, the frame is
      --     alone -> parity fallback (row 1) imports - KNOWN LIMITATION
      -- 57: 54 with a three-bit unlocated error instead of the double
      when 53 | 54 | 55 | 56 | 57 =>
        inject(SG_A + S_TB, 20, x"000000F0");
        wait for 400 us;                             -- several clean passes
        assert wr_commits = 0 and pcalc_dbg(7) = '0'
          report "REGRESS-NOTE invisible frame was detected (unexpected)" severity note;
        report "REGRESS-NOTE invisible frame planted: commits=" & integer'image(wr_commits)
             & " sh_busy=" & std_logic'image(pcalc_dbg(7));
        if SCEN /= 55 then
          stage;
          if    SCEN = 53 then inject(SG_A, 5, x"00000001");
          elsif SCEN = 54 then inject(SG_A, 40, x"00000030");
          elsif SCEN = 56 then inject(SG_A, 20, x"00000010");
          else                 inject(SG_A, 0, x"00000001"); inject(SG_A, 1, x"00000001");
                               inject(SG_A, 2, x"00000001");
          end if;
          release_at(COL1_BASE + 8);
        end if;
        wait for 2 ms;
      when others =>
        wait for 1 ms;
    end case;
    finish;
    report "==== REGRESS SCENARIO DONE ====";
    sim_done <= true;
    wait;
  end process;
end tb;
