-- ============================================================================
-- scrubber_canary  (Rev. 1.19, CANARY_NOTES.md)
--
-- In-fabric self-test of the scrubber: once per canary_period one KNOWN,
-- harmless configuration bit is flipped through the existing fault injector
-- (as a second requester of the injector core; the AXI path has priority),
-- the scrubber must detect and correct it, and the result is checked
-- INDEPENDENTLY of the scrubber: by the FRAME_ECCE2 outputs for that frame
-- and by a read-only readback of the word through the injector.
--
--   pre-check   read-only read of the target frame: FRAME_ECC must attribute
--               the read to the target and flag nothing (port alive, frame
--               clean). Otherwise nothing is written.
--   plant       read-modify-write, one bit, under the SAME arbiter grant.
--   window      watch FRAME_ECC for the target frame: flagged with the
--               canary's own single-bit syndrome = detected; read clean again
--               = corrected. canary_timeout bounds the wait.
--   verify      read-only readback; the bit must be back and the word equal
--               to the pre-plant word. A bit still there is flipped back by
--               the canary itself (restore) and confirmed by one more read.
--
-- canary_max_miss consecutive misses -> canary_fail (sticky, triplicated).
-- A canary that reaches no verdict for canary_dead cycles while it is
-- enabled and not commanded off -> canary_fail too (dead-man, triplicated).
--
-- The canary's own reads are hidden from the syndrome handler (hold_out),
-- so only the SCAN can find the planted bit; "planted" and the active target
-- have no reset, so a raw reset in the window is resolved afterwards and a
-- golden parity learned meanwhile is discarded (relearn).
--
-- Rev. 1.19c QUIET SWEEP (silicon, r118e pins 4e: 0x40170F w34 b5). "Seen
-- flagged with my syndrome" is the canary's OWN FRAME_ECC tap, not the
-- scrubber's report: with that bit the scrubber skipped one column, kept
-- correcting everything else (a canary there passes) and reported the dead
-- frame on every pass - the host capture latch never showed anything else.
-- So the window now closes early only when the bit is seen corrected AND one
-- complete sweep since the plant (between two toggles of the scrubber's sweep
-- counter, sweep_tgl) had NO flagged frame other than the canary's own and
-- those ignored by design (scrubber_ip attr_static_o: masked list, geometry
-- validity - NOT the run-time skip). Corrected but no quiet sweep by the
-- time-out = V_M_BUSY (a miss): a frame the scan reports every pass and never
-- repairs fails the canary in max_miss x period + timeout (2.1 s) wherever the
-- canary sits. A real upset elsewhere is repaired within a sweep or two and
-- only lengthens the window (time-out = ~30 sweeps). A stopped sweep counter
-- = no quiet sweep = misses (fail-safe).
--
-- canary_period = 0: the canary is absent (pass-through of the AXI injector).
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity scrubber_canary is
  generic (
    canary_period     : natural := 100000000;  -- cycles between cycle starts (1 s at 100 MHz); 0 = absent
    canary_timeout    : natural := 10000000;   -- plant -> seen corrected, cycles (100 ms, ~30 sweeps)
    canary_max_miss   : natural := 2;          -- consecutive misses before canary_fail
    canary_dead       : natural := 800000000;  -- dead-man: cycles without a verdict (8 s)
    canary_op_timeout : natural := 2000000;    -- one injector operation, request to done (20 ms)
    tmr_enable        : boolean := true;
    -- Rev. 1.19b (size): the four timers above stay specified in clock cycles,
    -- but are COUNTED in ticks. period / timeout / op time-out: one shared tick
    -- of tick_us us_tick pulses (1 ms); dead-man: its OWN prescaler of
    -- dead_tick clock cycles (1 ms), independent of us_tick and of the FSM's
    -- tick, so that a stopped FSM tick is still caught by the dead-man.
    clk_per_us        : positive := 100;       -- us_tick period in clock cycles (the AXI slave's us_pre)
    tick_us           : positive := 1000;
    dead_tick         : positive := 100000
  );
  port (
    clk           : in  std_logic;             -- free-running clock (the injector's)
    reset         : in  std_logic;             -- raw reset
    us_tick       : in  std_logic;             -- one cycle per microsecond (latency; the FSM's timer tick)
    enable        : in  std_logic;             -- CTRL bit 15
    ack           : in  std_logic;             -- CTRL bit 14 (self-fault acknowledge): clears canary_fail, re-arms
    tgt_far       : in  std_logic_vector(25 downto 0);
    tgt_word      : in  std_logic_vector(6 downto 0);
    tgt_bit       : in  std_logic_vector(4 downto 0);
    tgt_ok        : in  std_logic;             -- FAR guard verdict for tgt_far/tgt_word (registered)
    -- scrubber observation
    cmd_off       : in  std_logic;             -- commanded: hold / freeze / pause / clock freeze
    hold_in       : in  std_logic;             -- CTRL bit 6
    hold_out      : out std_logic;             -- registered: hold_in OR the canary's own reads
    quiet         : out std_logic;             -- registered: the canary's own reads alone
    parity_init   : in  std_logic;
    sh_busy       : in  std_logic;
    skip_active   : in  std_logic;
    skip_group    : in  std_logic_vector(10 downto 0);
    fault_latched : in  std_logic;             -- hit-storm self_fault or wd_unrecoverable
    attr_frame    : in  std_logic_vector(25 downto 0);  -- scrubber_ip.attr_r (shared frame attribution)
    attr_static   : in  std_logic := '0';  -- Rev. 1.19c: attr_frame is ignored by design (masked list / geometry), not by a skip
    sweep_tgl     : in  std_logic := '0';  -- Rev. 1.19c: toggles at every completed scan sweep (pass count LSB = HEARTBEAT)
    fecc_valid    : in  std_logic;
    fecc_ecc      : in  std_logic;
    fecc_syndrome : in  std_logic_vector(12 downto 0);
    relearn       : out std_logic;             -- discard the golden parity (learned with the bit planted)
    -- AXI side of the injector
    axi_request   : in  std_logic;
    axi_start     : in  std_logic;
    axi_hold      : in  std_logic;             -- host is reading the frame buffer (CTRL bit 13)
    axi_far       : in  std_logic_vector(25 downto 0);
    axi_word      : in  std_logic_vector(6 downto 0);
    axi_mask      : in  std_logic_vector(31 downto 0);
    axi_rb_addr   : in  std_logic_vector(6 downto 0);
    axi_busy      : out std_logic;             -- injector busy on behalf of the AXI path
    -- injector core side
    inj_request   : out std_logic;
    inj_start     : out std_logic;
    inj_read_only : out std_logic;
    inj_far       : out std_logic_vector(25 downto 0);
    inj_word      : out std_logic_vector(6 downto 0);
    inj_mask      : out std_logic_vector(31 downto 0);
    inj_rb_addr   : out std_logic_vector(6 downto 0);
    inj_busy      : in  std_logic;
    inj_grant     : in  std_logic;
    inj_rb_data   : in  std_logic_vector(31 downto 0);
    -- results
    canary_fail   : out std_logic;
    capture_mask  : out std_logic;             -- a FRAME_ECC event of the canary's own frame, window open
    status0       : out std_logic_vector(31 downto 0);
    status1       : out std_logic_vector(31 downto 0);
    status2       : out std_logic_vector(31 downto 0);
    status3       : out std_logic_vector(31 downto 0);
    -- simulation only (tied to zero in hardware): each bit removes ONE
    -- mechanism, for the discriminating half of the bench checks
    --   0 no relearn   1 planted/target cleared by reset   2 own reads not hidden
    --   3 no abort on commanded-off   4 dead-man off   5 no restore
    --   6 no AXI priority (no back-off)   7 no pre-check
    sim_defeat    : in  std_logic_vector(7 downto 0) := (others => '0')
  );
end scrubber_canary;

architecture rtl of scrubber_canary is
  function maj(a, b, c : std_logic) return std_logic is
  begin
    return (a and b) or (a and c) or (b and c);
  end function;
  function b2s(b : boolean) return std_logic is
  begin
    if b then return '1'; else return '0'; end if;
  end function;
  function nz(n : natural) return natural is   -- ranges of an absent canary
  begin
    if n = 0 then return 1; else return n; end if;
  end function;
  function cdiv(n, d : natural) return natural is   -- ceiling division
  begin
    return (n + d - 1) / d;
  end function;
  function onehot(b : std_logic_vector(4 downto 0)) return std_logic_vector is
    variable m : std_logic_vector(31 downto 0) := (others => '0');
  begin
    m(to_integer(unsigned(b))) := '1';
    return m;
  end function;
  -- timer lengths in ticks (a free-running tick: a wait of n ticks lasts
  -- (n-1 .. n] tick periods, so one tick is added where a MINIMUM matters)
  constant P_TICKS : natural := nz(cdiv(canary_period, clk_per_us * tick_us));
  constant W_TICKS : natural := cdiv(canary_timeout, clk_per_us * tick_us) + 1;
  constant O_TICKS : natural := cdiv(canary_op_timeout, clk_per_us * tick_us) + 1;
  constant D_TICKS : natural := cdiv(canary_dead, dead_tick) + 1;
  constant SETTLE_C  : natural := 8;      -- cycles after an operation before its result is read
  constant GUARD_C   : natural := 32;     -- cycles after the plant before window events count
  constant BACKOFF_C : natural := 1024;   -- cycles before a refused / pre-empted operation is retried
begin

g_off : if canary_period = 0 generate
  inj_request <= axi_request;  inj_start <= axi_start;  inj_read_only <= '0';
  inj_far <= axi_far;  inj_word <= axi_word;  inj_mask <= axi_mask;  inj_rb_addr <= axi_rb_addr;
  axi_busy <= inj_busy;
  hold_out <= hold_in;  quiet <= '0';  relearn <= '0';  canary_fail <= '0';  capture_mask <= '0';
  status0 <= (others => '0');  status1 <= (others => '0');
  status2 <= (others => '0');  status3 <= (others => '0');
end generate;

g_on : if canary_period /= 0 generate
  type st_t is (S_IDLE, S_REQ, S_GNT, S_SETUP, S_START, S_BUSY, S_SETTLE, S_EVAL, S_WAIT, S_BACKOFF);
  type ph_t is (P_PRE, P_PLANT, P_VERIFY, P_RESTORE, P_CONFIRM);
  signal st : st_t := S_IDLE;
  signal ph : ph_t := P_PRE;
  -- state that must SURVIVE a raw reset (no reset term; configuration value 0):
  -- the bit may be in the device, and this is what is needed to take it out
  signal planted  : std_logic := '0';
  signal taint    : std_logic := '0';     -- golden parity was (re)learned while planted
  signal act_far  : std_logic_vector(25 downto 0) := (others => '0');
  signal act_word : std_logic_vector(6 downto 0)  := (others => '0');
  signal act_bit  : std_logic_vector(4 downto 0)  := (others => '0');
  signal exp_w    : std_logic_vector(6 downto 0)  := (others => '0');  -- syndrome [11:5]; [12] = 1, [4:0] = act_bit
  signal pre_word : std_logic_vector(31 downto 0) := (others => '0');
  -- registered inputs
  signal sh_busy_r, init_r, cmd_off_r, fault_r, skip_mine_r, en_r, axi_want_r : std_logic := '0';
  -- FRAME_ECC event of the active target frame (the handler's sampling point)
  signal sv_d, mine_r, ev, ev_ecc, ev_own : std_logic := '0';
  -- Rev. 1.19d: FRAME_ECC flagged the frame with SYNDROME = 0 (no location): an artefact, not an upset
  signal ev_zero : std_logic := '0';
  -- Rev. 1.19c quiet-sweep monitor (window only): a FRAME_ECC event of any OTHER
  -- frame the scrubber is meant to see (evx), a flagged one since the last sweep
  -- boundary (fdirty), a boundary seen since the plant (oref), and one complete
  -- sweep since the plant with no such flag (qsw)
  signal stat_r, evx, fdirty, oref, qsw, swp_r, swp_d : std_logic := '0';
  -- injector ownership
  signal own, can_req, can_start, can_ro, can_wr, quiet_i : std_logic := '0';
  -- readback of the last operation, reduced to three registered compares
  -- (Rev. 1.19b: was a 32-bit copy of the word)
  signal rb_bit_ok, rb_eq, rb_plant_ok : std_logic := '0';
  signal rd_seen, rd_ecc : std_logic := '0';
  -- window flags
  signal det_seen, foreign, clean_seen, timed_out, aborted, plant_odd, restored, resolve_only : std_logic := '0';
  -- timers
  signal tpre  : natural range 0 to tick_us - 1 := 0;    -- shared tick prescaler (us_tick pulses)
  signal tick  : std_logic := '0';
  signal pcnt  : natural range 0 to P_TICKS := 0;
  signal wcnt  : natural range 0 to W_TICKS := 0;
  signal ocnt  : natural range 0 to O_TICKS := 0;
  signal scnt  : natural range 0 to BACKOFF_C := 0;
  signal due   : std_logic := '0';
  -- plant -> seen-clean latency of the LAST window in us (live while a window
  -- is open; Rev. 1.19b: the separate copy latched on PASS is gone)
  signal lat   : unsigned(16 downto 0) := (others => '0');
  signal rl_cnt: unsigned(4 downto 0)  := (others => '0');
  signal relearn_r : std_logic := '0';
  -- accounting
  signal miss_cnt   : unsigned(3 downto 0)  := (others => '0');
  signal pass_cnt   : unsigned(15 downto 0) := (others => '0');
  signal miss_tot   : unsigned(7 downto 0)  := (others => '0');
  signal inc_tot    : unsigned(3 downto 0)  := (others => '0');
  signal pre_tot    : unsigned(3 downto 0)  := (others => '0');
  signal raw_cnt    : unsigned(15 downto 0) := (others => '0');
  signal verdict_tgl: std_logic := '0';
  signal miss_trip  : std_logic := '0';
  signal cause_miss, cause_dead : std_logic := '0';
  -- triplicated fail flag and dead-man timer (watchdog-replica style, Rev. 1.18)
  type dcnt_t is array (0 to 2) of natural range 0 to D_TICKS;
  signal dcnt   : dcnt_t := (others => 0);
  signal dpre   : natural range 0 to dead_tick - 1 := 0;  -- the dead-man's own prescaler (single)
  signal dtick  : std_logic := '0';
  signal fail_x : std_logic_vector(2 downto 0) := "000";
  signal dead_x : std_logic_vector(2 downto 0) := "000";
  signal tgl_x  : std_logic_vector(2 downto 0) := "000";
  signal fail_v, dm_hold : std_logic;
  attribute DONT_TOUCH : string;
  attribute DONT_TOUCH of dcnt, fail_x, dead_x, tgl_x : signal is "true";
  -- verdicts (status0[15:12] = position in this list)
  --   V_PASS      detected by the scan, corrected by the scrubber, readback equal
  --   V_M_TIMEOUT not corrected in time; the canary took its bit out itself
  --   V_M_NOTDET  bit absent but never seen flagged (plant lost / scan blind)
  --   V_M_DIRTY   pre-check: the target frame is not clean
  --   V_M_NOREAD  pre-check: FRAME_ECC did not show the target frame
  --   V_M_STUCK   the bit could not be verified / taken out
  --   V_I_FOREIGN another upset shared the frame: not counted
  --   V_I_ABORT   commanded off inside the window: not counted
  --   V_I_SKIP    the injector was not available: cycle not run, not counted
  --   V_RESOLVED  a bit left by a reset / an unresolved cycle was taken out
  --   V_M_LATE    corrected by the scrubber, but after canary_timeout
  --   V_M_BUSY    (Rev. 1.19c) corrected, but not ONE sweep since the last verdict
  --               came back clean elsewhere: another frame is reported every pass and
  --               never repaired (the capture latch is monopolised; skip / blind)
  type v_t is (V_NONE, V_PASS, V_M_TIMEOUT, V_M_NOTDET, V_M_DIRTY, V_M_NOREAD, V_M_STUCK,
               V_I_FOREIGN, V_I_ABORT, V_I_SKIP, V_RESOLVED, V_M_LATE, V_M_BUSY);
  signal last_v     : v_t := V_NONE;
  signal retry_wait : std_logic := '0';
  signal go         : std_logic := '0';
  signal exp_hi     : unsigned(6 downto 0);
begin

  -- ---- injector multiplexer: the AXI path unless the canary owns the core ----
  mux_p : process(clk)
  begin
    if rising_edge(clk) then
      inj_request <= axi_request or can_req;
      if own = '1' then inj_start <= can_start; else inj_start <= axi_start; end if;
    end if;
  end process;
  inj_read_only <= can_ro   when own = '1' else '0';
  inj_far       <= act_far  when own = '1' else axi_far;
  inj_word      <= act_word when own = '1' else axi_word;
  -- the canary's mask is decoded from act_bit (registers) for its write
  -- operations (plant / restore) and is zero for its read-only operations; the
  -- core takes Fault_Word_i into its own register while idle
  inj_mask      <= onehot(act_bit) when own = '1' and can_wr = '1' else
                   (others => '0') when own = '1' else axi_mask;
  inj_rb_addr   <= act_word when own = '1' else axi_rb_addr;
  axi_busy      <= inj_busy and not own;
  quiet         <= quiet_i;
  capture_mask  <= planted and mine_r;

  -- ---- FRAME_ECC tap --------------------------------------------------------
  -- attr_frame is held through the cycle after the pulse, which is where the
  -- handler samples the error flag; so does this.
  tap_p : process(clk)
  begin
    if rising_edge(clk) then
      sv_d   <= fecc_valid;
      mine_r <= b2s(attr_frame = act_far);
      ev     <= sv_d and mine_r;
      stat_r <= attr_static;                              -- Rev. 1.19c: same sampling point as mine_r
      evx    <= sv_d and not mine_r and not stat_r;       -- aligned with ev (same registers)
      ev_ecc <= fecc_ecc;
      ev_own <= b2s(fecc_syndrome = ('1' & exp_w & act_bit));
      ev_zero <= b2s(fecc_syndrome = (fecc_syndrome'range => '0'));   -- Rev. 1.19d
      hold_out <= hold_in or (quiet_i and not sim_defeat(2));
    end if;
  end process;

  -- Frame-ECC syndrome of a single data-bit upset at (word, bit): bit 12 =
  -- overall parity, [11:5] = encoded word (the handler's decode, inverted),
  -- [4:0] = bit. Word 50 holds the check bits and is refused by the guard.
  exp_hi <= unsigned(tgt_word) + 25 when unsigned(tgt_word) <= 6 else
            unsigned(tgt_word) + 26 when unsigned(tgt_word) <= 37 else
            unsigned(tgt_word) + 27;

  main_p : process(clk)
    procedure let_go is
    begin
      own <= '0'; can_req <= '0'; can_start <= '0'; quiet_i <= '0'; can_ro <= '0'; can_wr <= '0';
    end procedure;
    procedure conclude(v : v_t) is
    begin
      last_v <= v;
      if v = V_PASS then
        pass_cnt <= pass_cnt + 1;  miss_cnt <= (others => '0');
        verdict_tgl <= not verdict_tgl;
      elsif v = V_M_TIMEOUT or v = V_M_NOTDET or v = V_M_DIRTY or v = V_M_NOREAD
            or v = V_M_STUCK or v = V_M_LATE or v = V_M_BUSY then
        if miss_cnt /= 15  then miss_cnt <= miss_cnt + 1; end if;
        if miss_tot /= 255 then miss_tot <= miss_tot + 1; end if;
        verdict_tgl <= not verdict_tgl;
      elsif v = V_I_FOREIGN or v = V_I_ABORT then
        if inc_tot /= 15 then inc_tot <= inc_tot + 1; end if;
      end if;
    end procedure;
    -- step back from the injector and try again shortly: a new cycle that has
    -- not planted yet starts over, a planted bit is still to be resolved
    procedure back_off is
    begin
      let_go;
      if ph = P_PRE then due <= '1'; end if;
      scnt <= BACKOFF_C;  st <= S_BACKOFF;
    end procedure;
    -- an operation that could not be run (no grant, handler busy, AXI in the way)
    procedure op_fail is
    begin
      back_off;
      if ph = P_PRE then last_v <= V_I_SKIP; end if;
    end procedure;
    -- the bit is confirmed absent: what was this cycle worth?
    procedure finish_cycle is
    begin
      planted <= '0';
      if resolve_only = '1' then conclude(V_RESOLVED);
      elsif aborted = '1' then conclude(V_I_ABORT);
      elsif foreign = '1' or plant_odd = '1' then conclude(V_I_FOREIGN);
      elsif restored = '1' then conclude(V_M_TIMEOUT);
      elsif det_seen = '0' then conclude(V_M_NOTDET);
      elsif timed_out = '1' and clean_seen = '1' and qsw = '0' then conclude(V_M_BUSY);   -- Rev. 1.19c
      elsif timed_out = '1' then conclude(V_M_LATE);
      elsif rb_eq = '0' or rd_ecc = '1' then conclude(V_I_FOREIGN);
      else conclude(V_PASS);
      end if;
    end procedure;
  begin
    if rising_edge(clk) then
      -- registered inputs (the core is one LUT away from its +0.17 ns slack)
      sh_busy_r   <= sh_busy;
      init_r      <= parity_init;
      cmd_off_r   <= cmd_off;
      fault_r     <= fault_latched;
      en_r        <= enable;
      skip_mine_r <= skip_active and b2s(skip_group = (tgt_far(22) & tgt_far(16 downto 7)));
      axi_want_r  <= axi_request or axi_start or axi_hold;
      go          <= en_r and tgt_ok and init_r and not cmd_off_r and not fault_r
                     and not skip_mine_r and b2s(rl_cnt = 0);
      miss_trip   <= b2s(canary_max_miss /= 0 and miss_cnt >= canary_max_miss);
      if miss_trip = '1' then cause_miss <= '1'; end if;
      if maj(dead_x(0), dead_x(1), dead_x(2)) = '1' then cause_dead <= '1'; end if;
      -- a golden parity (re)learned while the bit is in the device contains it
      if planted = '1' and init_r = '0' and sim_defeat(0) = '0' then taint <= '1'; end if;
      if rl_cnt /= 0 then rl_cnt <= rl_cnt - 1; end if;
      relearn_r <= b2s(rl_cnt /= 0);
      -- raw error events of the canary's own frame (statistics: subtract)
      if ev = '1' and ev_ecc = '1' and planted = '1' then raw_cnt <= raw_cnt + 1; end if;
      -- Rev. 1.19c quiet-sweep monitor, inside the window only (from the plant).
      -- Sweep boundary = a toggle of the scrubber's completed-sweep counter (NOT a
      -- read of the canary frame: the correction episode reads it too, and two
      -- such reads microseconds apart are no sweep - bench 14 (j) passed on it).
      -- A sweep with no flagged frame other than the canary's own (and those
      -- ignored by design) is quiet.
      swp_r <= sweep_tgl; swp_d <= swp_r;
      if st /= S_WAIT then
        fdirty <= '0'; oref <= '0'; qsw <= '0';
      else
        if evx = '1' and ev_ecc = '1' then fdirty <= '1'; end if;
        if swp_r /= swp_d then
          if oref = '1' and fdirty = '0' then qsw <= '1'; end if;
          oref <= '1'; fdirty <= '0';
        end if;
      end if;
      -- FRAME_ECC result of the canary's own read
      if ev = '1' and own = '1' then
        rd_seen <= '1';
        if ev_ecc = '1' then rd_ecc <= '1'; end if;
      end if;
      -- the shared tick (">=": a prescaler / counter upset beyond its range
      -- recovers at the next count instead of running through its width)
      tick <= '0';
      if us_tick = '1' then
        if tpre >= tick_us - 1 then tpre <= 0; tick <= '1'; else tpre <= tpre + 1; end if;
      end if;
      if tick = '1' then
        if pcnt >= P_TICKS - 1 then pcnt <= 0; due <= '1'; else pcnt <= pcnt + 1; end if;
      end if;
      if us_tick = '1' and st = S_WAIT and clean_seen = '0' and lat /= (lat'range => '1') then lat <= lat + 1; end if;

      if ack = '1' then
        miss_cnt <= (others => '0'); cause_miss <= '0'; cause_dead <= '0';
      end if;

      if reset = '1' then
        st <= S_IDLE;  ph <= P_PRE;
        own <= '0'; can_req <= '0'; can_start <= '0'; quiet_i <= '0'; can_ro <= '0'; can_wr <= '0';
        pcnt <= 0; tpre <= 0; tick <= '0'; due <= '0'; rl_cnt <= (others => '0'); retry_wait <= '0';
        miss_cnt <= (others => '0'); pass_cnt <= (others => '0'); miss_tot <= (others => '0');
        inc_tot <= (others => '0'); pre_tot <= (others => '0'); raw_cnt <= (others => '0');
        last_v <= V_NONE; cause_miss <= '0'; cause_dead <= '0'; miss_trip <= '0';
        det_seen <= '0'; foreign <= '0'; clean_seen <= '0'; timed_out <= '0';
        aborted <= '0'; plant_odd <= '0'; restored <= '0'; resolve_only <= '0';
        -- planted, taint, act_*, exp_w, pre_word: NOT reset (see above)
        if sim_defeat(1) = '1' then planted <= '0'; taint <= '0'; end if;
      else
        case st is
          when S_IDLE =>
            let_go;
            if planted = '1' then
              -- a bit may be in the device (reset in the window, or an
              -- unresolved cycle): take it out before anything else
              if retry_wait = '0' then
                resolve_only <= '1';
                det_seen <= '0'; foreign <= '0'; clean_seen <= '0'; timed_out <= '0';
                aborted <= '0'; plant_odd <= '0'; restored <= '0';
                ph <= P_VERIFY; ocnt <= O_TICKS; st <= S_REQ;
              elsif due = '1' then
                due <= '0'; retry_wait <= '0';
              end if;
            elsif taint = '1' then
              -- the bit is out, but a golden parity was learned with it in:
              -- discard that parity (core reset WITHOUT preserve_init)
              if cmd_off_r = '0' then taint <= '0'; rl_cnt <= (others => '1'); end if;
            elsif due = '1' and go = '1' then
              due <= '0';
              act_far <= tgt_far; act_word <= tgt_word; act_bit <= tgt_bit;
              exp_w <= std_logic_vector(exp_hi);
              resolve_only <= '0';
              det_seen <= '0'; foreign <= '0'; clean_seen <= '0'; timed_out <= '0';
              aborted <= '0'; plant_odd <= '0'; restored <= '0';
              ph <= P_PRE; ocnt <= O_TICKS; st <= S_REQ;
            end if;

          when S_REQ =>          -- injector free, handler idle: claim the core
            if ocnt = 0 then
              op_fail;
            else
              if tick = '1' then ocnt <= ocnt - 1; end if;
              if axi_want_r = '0' and inj_busy = '0' and sh_busy_r = '0' then
                own <= '1'; can_req <= '1'; scnt <= 4; st <= S_GNT;
              end if;
            end if;

          when S_GNT =>          -- wait for the arbiter; the AXI path wins
            if ocnt = 0 then
              op_fail;
            else
              if tick = '1' then ocnt <= ocnt - 1; end if;
              if axi_want_r = '1' and sim_defeat(6) = '0' then
                back_off;
                if pre_tot /= 15 then pre_tot <= pre_tot + 1; end if;
              elsif inj_grant = '1' then
                if scnt /= 0 then
                  scnt <= scnt - 1;
                elsif sh_busy_r = '1' then      -- an episode started meanwhile: not now
                  back_off;
                else
                  quiet_i <= '1';               -- the handler does not see the canary's reads
                  scnt <= 3; st <= S_SETUP;
                end if;
              else
                scnt <= 4;
              end if;
            end if;

          when S_SETUP =>
            rd_seen <= '0'; rd_ecc <= '0';
            if ph = P_PLANT or ph = P_RESTORE then
              can_ro <= '0'; can_wr <= '1';       -- mask = onehot(act_bit), see inj_mask
            else
              can_ro <= '1'; can_wr <= '0';       -- mask = 0
            end if;
            if scnt /= 0 then
              scnt <= scnt - 1;
            else
              if ph = P_PLANT then planted <= '1'; end if;
              can_start <= '1'; st <= S_START;
            end if;

          when S_START =>
            if ocnt = 0 then
              op_fail;
            else
              if tick = '1' then ocnt <= ocnt - 1; end if;
              if inj_busy = '1' then can_start <= '0'; st <= S_BUSY; end if;
            end if;

          when S_BUSY =>         -- no time-out: an operation is never abandoned half-way
            if inj_busy = '0' then scnt <= SETTLE_C; st <= S_SETTLE; end if;

          when S_SETTLE =>
            if scnt /= 0 then scnt <= scnt - 1;
            else
              -- rb_data is a register of the core, held while the canary owns
              -- it (rb_addr = act_word); pre_word is the pre-check's word
              rb_bit_ok   <= b2s(inj_rb_data(to_integer(unsigned(act_bit)))
                                 = pre_word(to_integer(unsigned(act_bit))));
              rb_eq       <= b2s(inj_rb_data = pre_word);
              rb_plant_ok <= b2s((inj_rb_data xor pre_word) = onehot(act_bit));
              st <= S_EVAL;
            end if;

          when S_EVAL =>
            case ph is
              when P_PRE =>
                if (rd_seen = '1' and rd_ecc = '0') or sim_defeat(7) = '1' then
                  if go = '1' then              -- port alive, frame clean: plant under the same grant
                    pre_word <= inj_rb_data;      -- still the pre-check's word (own = 1)
                    ph <= P_PLANT; scnt <= 3; st <= S_SETUP;
                  else
                    let_go; due <= '1'; last_v <= V_I_SKIP; st <= S_IDLE;
                  end if;
                else
                  let_go;
                  if rd_seen = '1' then conclude(V_M_DIRTY); else conclude(V_M_NOREAD); end if;
                  st <= S_IDLE;
                end if;
              when P_PLANT =>
                let_go;
                if rb_plant_ok = '0' then plant_odd <= '1'; end if;
                wcnt <= W_TICKS; scnt <= GUARD_C; lat <= (others => '0');
                st <= S_WAIT;
              when P_VERIFY =>
                if rd_seen = '1' and rb_bit_ok = '1' then
                  let_go; finish_cycle; st <= S_IDLE;
                elsif rd_seen = '1' and rd_ecc = '1' and sim_defeat(5) = '0' then
                  -- still flipped, and the read is credible: take it out
                  ph <= P_RESTORE; scnt <= 3; st <= S_SETUP;
                else
                  let_go; conclude(V_M_STUCK); retry_wait <= '1'; st <= S_IDLE;
                end if;
              when P_RESTORE =>
                restored <= '1';
                ph <= P_CONFIRM; scnt <= 3; st <= S_SETUP;
              when P_CONFIRM =>
                let_go;
                if rd_seen = '1' and rb_bit_ok = '1' then
                  finish_cycle;
                else
                  conclude(V_M_STUCK); retry_wait <= '1';
                end if;
                st <= S_IDLE;
            end case;

          when S_WAIT =>         -- the bit is in the device: the SCAN has to find it
            if scnt /= 0 then
              scnt <= scnt - 1;
            elsif ev = '1' then
              if ev_ecc = '1' then
                -- Rev. 1.19d (silicon, r119_diag S4_14): every window showed, 70-400 us after the plant and
                -- before the scan's detection, one event of the target frame with ECCERROR = 1 and
                -- SYNDROME = 0 (handler idle) -> FOREIGN every cycle -> dead-man false alarm. A zero
                -- syndrome locates nothing and is no second upset of the frame: ignored (neither
                -- foreign nor clean). A real upset has a non-zero syndrome (single: [12] = 1; double:
                -- [11:0] /= 0) and still counts as foreign.
                if ev_own = '1' then det_seen <= '1'; elsif ev_zero = '0' then foreign <= '1'; end if;
              else
                clean_seen <= '1';
              end if;
            end if;
            if wcnt /= 0 and tick = '1' then wcnt <= wcnt - 1; end if;
            if (cmd_off_r = '1' or en_r = '0' or fault_r = '1' or init_r = '0') and sim_defeat(3) = '0' then
              aborted <= '1';
              ph <= P_VERIFY; ocnt <= O_TICKS; st <= S_REQ;
            elsif clean_seen = '1' and qsw = '1' then   -- Rev. 1.19c: corrected AND one quiet sweep
              ph <= P_VERIFY; ocnt <= O_TICKS; st <= S_REQ;
            elsif wcnt = 0 then
              timed_out <= '1';
              ph <= P_VERIFY; ocnt <= O_TICKS; st <= S_REQ;
            end if;

          when S_BACKOFF =>
            if scnt /= 0 then
              scnt <= scnt - 1;
            elsif ph = P_PRE then
              st <= S_IDLE;
            else
              ph <= P_VERIFY; ocnt <= O_TICKS; st <= S_REQ;
            end if;
        end case;
      end if;
    end if;
  end process;

  relearn <= relearn_r;      -- a register: it goes straight into the core's reset

  -- ---- sticky fail flag and dead-man timer, three replicas ------------------
  -- The dead-man is cleared by a CHANGE of verdict_tgl (a stuck FSM cannot
  -- produce one) and held at zero while the canary is switched off, commanded
  -- off, or a fault is already latched on SELF_FAULT.
  dm_hold <= (not en_r) or cmd_off_r or fault_r or sim_defeat(4);
  -- the dead-man's own prescaler (clock cycles, not us_tick, not the FSM's
  -- tick): a stopped FSM tick or us_tick cannot also stop the dead-man
  dpre_p : process(clk)
  begin
    if rising_edge(clk) then
      dtick <= '0';
      if reset = '1' then
        dpre <= 0;
      elsif dpre >= dead_tick - 1 then
        dpre <= 0; dtick <= '1';
      else
        dpre <= dpre + 1;
      end if;
    end if;
  end process;
  rep_g : for r in 0 to 2 generate
    on_g : if r = 0 or tmr_enable generate
      rep_p : process(clk)
      begin
        if rising_edge(clk) then
          tgl_x(r) <= verdict_tgl;
          if reset = '1' or ack = '1' then
            fail_x(r) <= '0'; dead_x(r) <= '0'; dcnt(r) <= 0;
          else
            fail_x(r) <= fail_v or miss_trip or dead_x(r);
            if dm_hold = '1' or tgl_x(r) /= verdict_tgl or canary_dead = 0 then
              dcnt(r) <= 0; dead_x(r) <= '0';
            elsif dcnt(r) >= D_TICKS then       -- >= canary_dead since the last verdict
              dead_x(r) <= '1';
            elsif dtick = '1' then
              dcnt(r) <= dcnt(r) + 1;
            end if;
          end if;
        end if;
      end process;
    end generate;
    off_g : if r /= 0 and not tmr_enable generate
      fail_x(r) <= fail_x(0); dead_x(r) <= dead_x(0); tgl_x(r) <= tgl_x(0); dcnt(r) <= 0;
    end generate;
  end generate;
  fail_v      <= maj(fail_x(0), fail_x(1), fail_x(2));
  canary_fail <= fail_v;

  -- ---- status (AXI debug pages, see fault_Injection_axi_interface) ----------
  status0 <= std_logic_vector(pass_cnt)
             & std_logic_vector(to_unsigned(v_t'pos(last_v), 4))
             & std_logic_vector(miss_cnt)
             & b2s(st /= S_IDLE) & cause_dead & cause_miss & fail_v
             & planted & tgt_ok & '1' & en_r;
  status1 <= aborted & restored & timed_out & foreign & det_seen & taint & tgt_far;
  status2 <= fdirty & qsw & std_logic_vector(lat) & tgt_bit & '0' & tgt_word;
  status3 <= std_logic_vector(pre_tot) & std_logic_vector(inc_tot)
             & std_logic_vector(miss_tot) & std_logic_vector(raw_cnt);
end generate;

end rtl;
