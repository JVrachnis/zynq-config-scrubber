-- ============================================================================
-- canary_axi_tb (Rev. 1.19b, CANARY_NOTES.md section 8): the canary's AXI
-- wiring, on the REAL AXI slave (Fault_Injection_v1_0_S00_AXI).
--
-- Three slaves get the same AXI traffic and the same inputs:
--   do  Rev. 1.18 (git a1442b7, library r118)  = the reference
--   dn  this branch, canary present (short timers)
--   dz  this branch, CANARY_PERIOD_G = 0 (canary absent)
-- Every register read with CTRL bit 17 clear must return the SAME value from
-- all three, whatever the canary is doing; the canary page and CANARY_FAIL
-- are checked on dn. Each slave has its own ICAP responder (grant = request,
-- busy for 40 cycles after each start) that counts the injector's operations
-- and records the FAR of every write. FRAME_ECC never reports here, so every
-- canary pre-check is NOT READABLE (a miss) and the canary may never write.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library r118;

entity canary_axi_tb is end canary_axi_tb;

architecture tb of canary_axi_tb is
  constant N : integer := 3;                     -- 0 = do (reference), 1 = dn, 2 = dz
  type sl_a  is array (0 to N-1) of std_logic;
  type v32_a is array (0 to N-1) of std_logic_vector(31 downto 0);
  type v26_a is array (0 to N-1) of std_logic_vector(25 downto 0);
  type int_a is array (0 to N-1) of integer;
  signal clk : std_logic := '0';
  signal rstn : std_logic := '0';
  signal stop_clk : boolean := false;
  signal awaddr, araddr : std_logic_vector(4 downto 0) := (others => '0');
  signal wdata : std_logic_vector(31 downto 0) := (others => '0');
  signal awvalid, wvalid, arvalid : std_logic := '0';
  signal awready, wready, bvalid, arready, rvalid : sl_a;
  signal rdata : v32_a;
  signal req, grant, start, wcmd, busy : sl_a := (others => '0');
  signal far : v26_a;
  signal nst, nwr : int_a := (others => 0);
  signal last_wfar : v26_a := (others => (others => '0'));
  type time_a is array (0 to N-1) of time;
  signal wt : time_a := (others => 0 ns);              -- time of the last write operation's start
  signal hold_o, sp, tf, fc, sfa : sl_a;
  signal hs_sel : sl_a := (others => '0');            -- Rev. 1.20b: HS_TEST_SEL (CTRL b18) of dn / dz
  signal can_fail : std_logic;
  signal core_live : std_logic_vector(31 downto 0) := (10 => '1', others => '0');  -- parity initialised
  constant P_C : natural := 100000;   -- 1 ms period (= one production tick)
  constant D_C : natural := 300000;   -- 3 ms dead-man
begin
  clk <= not clk after 5 ns when not stop_clk;

  resp_g : for i in 0 to N-1 generate
    process(clk)
      variable cnt : integer := 0;
    begin
      if rising_edge(clk) then
        grant(i) <= req(i);
        if cnt > 0 then
          cnt := cnt - 1;
          if cnt = 0 then busy(i) <= '0'; end if;
        elsif start(i) = '1' and busy(i) = '0' then
          busy(i) <= '1'; cnt := 40;
          nst(i) <= nst(i) + 1;
          if wcmd(i) = '1' then nwr(i) <= nwr(i) + 1; last_wfar(i) <= far(i); wt(i) <= now; end if;
        end if;
      end if;
    end process;
  end generate;
  do_i : entity r118.Fault_Injection_v1_0_S00_AXI
    port map (icap_request => req(0), icap_grant => grant(0), icap_start => start(0), icap_ready => open,
      icap_stop => open, icap_write_command => wcmd(0), icap_register_access => open, icap_desync => open,
      icap_busy => busy(0), icap_synced => '1', icap_data_in_fetch => '0', icap_data_out_valid => '0',
      icap_frame_addr => far(0), icap_num_of_frames => open, icap_current_frame_index => (others => '0'),
      icap_current_word_index => (others => '0'), icap_data_in => open, icap_data_out => (others => '0'),
      CRCERROR => '0', ECCERROR => '0', ECCERRORSINGLE => '0', FAR => (others => '0'), SYNBIT => (others => '0'),
      SYNDROME => (others => '0'), SYNDROMEVALID => '0', SYNWORD => (others => '0'),
      SCRUB_DIAG => x"5A", PCALC_DBG => x"A5", RST_DBG => "10101", CORE_LIVE => core_live,
      SELF_FAULT => '0', SELF_FAULT_ACK => sfa(0), CORR_GUARD_DBG => "0110011001", WD_STATUS => (others => '0'),
      SCAN_PAUSE => sp(0), HOLD_CORR => hold_o(0), TEST_FREEZE => tf(0), FREEZE_CLK => fc(0),
      ICAP_FREE => '1', ICAP_IDLE => '1', DETECT_PULSE => '0', CORRECT_PULSE => '0', DIAG_PULSES => (others => '0'),
      S_AXI_ACLK => clk, S_AXI_ARESETN => rstn, S_AXI_AWADDR => awaddr, S_AXI_AWPROT => "000",
      S_AXI_AWVALID => awvalid, S_AXI_AWREADY => awready(0), S_AXI_WDATA => wdata, S_AXI_WSTRB => "1111",
      S_AXI_WVALID => wvalid, S_AXI_WREADY => wready(0), S_AXI_BRESP => open, S_AXI_BVALID => bvalid(0),
      S_AXI_BREADY => '1', S_AXI_ARADDR => araddr, S_AXI_ARPROT => "000", S_AXI_ARVALID => arvalid,
      S_AXI_ARREADY => arready(0), S_AXI_RDATA => rdata(0), S_AXI_RRESP => open, S_AXI_RVALID => rvalid(0),
      S_AXI_RREADY => '1');

  dn_i : entity work.Fault_Injection_v1_0_S00_AXI
    generic map (CANARY_PERIOD_G => P_C, CANARY_TIMEOUT_G => P_C, CANARY_DEAD_G => D_C,
                 CANARY_OP_TMO_G => 50000)
    port map (icap_request => req(1), icap_grant => grant(1), icap_start => start(1), icap_ready => open,
      icap_stop => open, icap_write_command => wcmd(1), icap_register_access => open, icap_desync => open,
      icap_busy => busy(1), icap_synced => '1', icap_data_in_fetch => '0', icap_data_out_valid => '0',
      icap_frame_addr => far(1), icap_num_of_frames => open, icap_current_frame_index => (others => '0'),
      icap_current_word_index => (others => '0'), icap_data_in => open, icap_data_out => (others => '0'),
      CRCERROR => '0', ECCERROR => '0', ECCERRORSINGLE => '0', FAR => (others => '0'), SYNBIT => (others => '0'),
      SYNDROME => (others => '0'), SYNDROMEVALID => '0', SYNWORD => (others => '0'),
      SCRUB_DIAG => x"5A", PCALC_DBG => x"A5", RST_DBG => "10101", CORE_LIVE => core_live,
      SELF_FAULT => '0', SELF_FAULT_ACK => sfa(1), CORR_GUARD_DBG => "0110011001", WD_STATUS => (others => '0'),
      HS_TEST_SEL => hs_sel(1), SCAN_PAUSE => sp(1), HOLD_CORR => hold_o(1), TEST_FREEZE => tf(1), FREEZE_CLK => fc(1),
      ICAP_FREE => '1', ICAP_IDLE => '1', DETECT_PULSE => '0', CORRECT_PULSE => '0', DIAG_PULSES => (others => '0'),
      CANARY_FAIL => can_fail, CANARY_QUIET => open, CANARY_RELEARN => open,
      S_AXI_ACLK => clk, S_AXI_ARESETN => rstn, S_AXI_AWADDR => awaddr, S_AXI_AWPROT => "000",
      S_AXI_AWVALID => awvalid, S_AXI_AWREADY => awready(1), S_AXI_WDATA => wdata, S_AXI_WSTRB => "1111",
      S_AXI_WVALID => wvalid, S_AXI_WREADY => wready(1), S_AXI_BRESP => open, S_AXI_BVALID => bvalid(1),
      S_AXI_BREADY => '1', S_AXI_ARADDR => araddr, S_AXI_ARPROT => "000", S_AXI_ARVALID => arvalid,
      S_AXI_ARREADY => arready(1), S_AXI_RDATA => rdata(1), S_AXI_RRESP => open, S_AXI_RVALID => rvalid(1),
      S_AXI_RREADY => '1');

  dz_i : entity work.Fault_Injection_v1_0_S00_AXI
    generic map (CANARY_PERIOD_G => 0)
    port map (icap_request => req(2), icap_grant => grant(2), icap_start => start(2), icap_ready => open,
      icap_stop => open, icap_write_command => wcmd(2), icap_register_access => open, icap_desync => open,
      icap_busy => busy(2), icap_synced => '1', icap_data_in_fetch => '0', icap_data_out_valid => '0',
      icap_frame_addr => far(2), icap_num_of_frames => open, icap_current_frame_index => (others => '0'),
      icap_current_word_index => (others => '0'), icap_data_in => open, icap_data_out => (others => '0'),
      CRCERROR => '0', ECCERROR => '0', ECCERRORSINGLE => '0', FAR => (others => '0'), SYNBIT => (others => '0'),
      SYNDROME => (others => '0'), SYNDROMEVALID => '0', SYNWORD => (others => '0'),
      SCRUB_DIAG => x"5A", PCALC_DBG => x"A5", RST_DBG => "10101", CORE_LIVE => core_live,
      SELF_FAULT => '0', SELF_FAULT_ACK => sfa(2), CORR_GUARD_DBG => "0110011001", WD_STATUS => (others => '0'),
      HS_TEST_SEL => hs_sel(2), SCAN_PAUSE => sp(2), HOLD_CORR => hold_o(2), TEST_FREEZE => tf(2), FREEZE_CLK => fc(2),
      ICAP_FREE => '1', ICAP_IDLE => '1', DETECT_PULSE => '0', CORRECT_PULSE => '0', DIAG_PULSES => (others => '0'),
      CANARY_FAIL => open, CANARY_QUIET => open, CANARY_RELEARN => open,
      S_AXI_ACLK => clk, S_AXI_ARESETN => rstn, S_AXI_AWADDR => awaddr, S_AXI_AWPROT => "000",
      S_AXI_AWVALID => awvalid, S_AXI_AWREADY => awready(2), S_AXI_WDATA => wdata, S_AXI_WSTRB => "1111",
      S_AXI_WVALID => wvalid, S_AXI_WREADY => wready(2), S_AXI_BRESP => open, S_AXI_BVALID => bvalid(2),
      S_AXI_BREADY => '1', S_AXI_ARADDR => araddr, S_AXI_ARPROT => "000", S_AXI_ARVALID => arvalid,
      S_AXI_ARREADY => arready(2), S_AXI_RDATA => rdata(2), S_AXI_RRESP => open, S_AXI_RVALID => rvalid(2),
      S_AXI_RREADY => '1');

  stim : process
    variable errs, nchk : integer := 0;
    variable lr : v32_a;                                   -- last read, per slave
    variable pg : std_logic_vector(31 downto 0);
    variable w0, s0 : int_a;
    variable t0 : time;
    variable busy_diff : integer := 0;
    variable dmax : time := 0 ns;
    procedure tick(c : natural) is
    begin
      for k in 1 to c loop wait until rising_edge(clk); end loop;
    end procedure;
    procedure chk(c : boolean; m : string) is
    begin
      nchk := nchk + 1;
      if not c then report "FAIL: " & m severity error; errs := errs + 1; end if;
    end procedure;
    procedure wr(a : natural; d : std_logic_vector(31 downto 0)) is
    begin
      awaddr <= std_logic_vector(to_unsigned(a, 5)); wdata <= d; awvalid <= '1'; wvalid <= '1';
      loop wait until rising_edge(clk); exit when awready(1) = '1'; end loop;
      chk(awready(0) = '1' and awready(2) = '1', "write handshake not in lockstep");
      awvalid <= '0'; wvalid <= '0';
      tick(3);
    end procedure;
    procedure ctrl(d : std_logic_vector(31 downto 0)) is
    begin
      wr(12, d);
    end procedure;
    -- read one register from all three; cmp: compare dn and dz with do
    procedure rd(a : natural; m : string; cmp : boolean := true) is
    begin
      araddr <= std_logic_vector(to_unsigned(a, 5)); arvalid <= '1';
      loop wait until rising_edge(clk); exit when arready(1) = '1'; end loop;
      arvalid <= '0';
      loop wait until rising_edge(clk); exit when rvalid(1) = '1'; end loop;
      chk(rvalid(0) = '1' and rvalid(2) = '1', "read handshake not in lockstep (" & m & ")");
      lr := rdata;
      if cmp then
        chk(rdata(0) = rdata(1) and rdata(0) = rdata(2), "read " & m & " @0x" & to_hstring(std_logic_vector(to_unsigned(a, 8)))
            & ": r118=" & to_hstring(rdata(0)) & " canary=" & to_hstring(rdata(1)) & " absent=" & to_hstring(rdata(2)));
      end if;
      tick(2);
    end procedure;
    procedure regs(m : string) is
    begin
      for a in 0 to 7 loop rd(4 * a, m & " reg" & integer'image(a)); end loop;
    end procedure;
    -- canary page n of dn (CTRL bit 17, sub-page CTRL[9:8]); CTRL restored to base
    procedure page(pn : natural; base : std_logic_vector(31 downto 0)) is
    begin
      ctrl(base or x"00020000" or std_logic_vector(to_unsigned(pn * 256, 32)));
      rd(28, "page", false);
      pg := lr(1);
      ctrl(base);
    end procedure;
    procedure outs(m : string) is
    begin
      tick(4);
      chk(sp(0) = sp(1) and sp(0) = sp(2) and hold_o(0) = hold_o(1) and hold_o(0) = hold_o(2)
          and tf(0) = tf(1) and tf(0) = tf(2) and fc(0) = fc(1) and fc(0) = fc(2),
          "control outputs differ (" & m & ")");
    end procedure;
    procedure inject(base : std_logic_vector(31 downto 0); f : std_logic_vector(31 downto 0); quick : boolean) is
    begin
      wr(0, f); wr(4, x"00000014"); wr(8, x"00000080");
      if not quick then ctrl(base); tick(300); end if;
      ctrl(base or x"00000002");                       -- request
      if not quick then tick(2000); end if;
      ctrl(base or x"00000006");                       -- start
      -- STATUS: identical to Rev. 1.18 except Busy (b1), which is the core's
      -- busy ON BEHALF OF THE AXI PATH: 0 while a host start waits for a
      -- canary operation to end (only a back-to-back request + start can
      -- meet one; lib.tcl waits 20 ms after the request)
      for k in 1 to 4 loop
        rd(16, "STATUS during a host injection", false);
        chk(((lr(0) xor lr(1)) and x"FFFFFFFD") = x"00000000" and lr(0) = lr(2),
            "STATUS during a host injection: r118=" & to_hstring(lr(0)) & " canary=" & to_hstring(lr(1)));
        if lr(0)(1) /= lr(1)(1) then busy_diff := busy_diff + 1; end if;
      end loop;
      tick(3000);
      ctrl(base); tick(500);
    end procedure;
  begin
    rstn <= '0'; tick(20); rstn <= '1'; tick(20);
    -- ---- A: canary disabled (reset state) ---------------------------------
    regs("after reset");
    inject(x"00000000", x"00000C81", false);
    chk(nwr(0) = 1 and nwr(1) = 1 and nwr(2) = 1 and nst(0) = nst(1) and nst(0) = nst(2),
        "A host injection: writes " & integer'image(nwr(0)) & "/" & integer'image(nwr(1)) & "/" & integer'image(nwr(2))
        & ", operations " & integer'image(nst(0)) & "/" & integer'image(nst(1)) & "/" & integer'image(nst(2)));
    chk(last_wfar(1) = "00" & x"000C81", "A host injection wrote the wrong frame");
    report "A: write start, canary disabled vs Rev. 1.18: " & time'image(wt(1) - wt(0))
      & "; canary absent vs Rev. 1.18: " & time'image(wt(2) - wt(0));
    regs("after a host injection");
    for s in 0 to 7 loop
      ctrl(std_logic_vector(to_unsigned(s * 256, 32)));           rd(28, "debug sel " & integer'image(s));
      ctrl(std_logic_vector(to_unsigned(s * 256 + 4096, 32)));    rd(28, "debug sel " & integer'image(s) & " + b12");
    end loop;
    ctrl(x"00000020"); outs("pause");  ctrl(x"00000040"); outs("hold");
    ctrl(x"00000080"); outs("freeze"); ctrl(x"00000800"); outs("clock freeze");
    ctrl(x"00004000"); tick(3); chk(sfa(0) = sfa(1) and sfa(0) = sfa(2), "SELF_FAULT_ACK differs");
    ctrl(x"00000000"); outs("all off");
    regs("after the control bits");
    report "A done: " & integer'image(nchk) & " checks, " & integer'image(errs) & " failed";

    -- ---- B: the canary's own register map (dn) ----------------------------
    page(0, x"00000000");
    chk(pg(1) = '1' and pg(0) = '0' and pg(2) = '0' and pg(4) = '0',
        "B1 page 0 after reset (present 1, enabled 0, target 0 invalid): " & to_hstring(pg));
    chk(lr(2) = x"00000000", "B1 canary absent: page must read 0, reads " & to_hstring(lr(2)));
    -- target load on the RISING edge of CTRL bit 16 only
    wr(0, x"00000C81"); wr(4, x"00000714");
    ctrl(x"00010000"); ctrl(x"00000000");
    page(1, x"00000000"); chk(pg(25 downto 0) = "00" & x"000C81", "B2 page 1 FAR: " & to_hstring(pg));
    page(2, x"00000000"); chk(pg(6 downto 0) = "0010100" and pg(12 downto 8) = "00111", "B2 page 2 word/bit: " & to_hstring(pg));
    page(0, x"00000000"); chk(pg(2) = '1', "B2 valid target not valid: " & to_hstring(pg));
    wr(0, x"00000D01"); ctrl(x"00000000");
    page(1, x"00000000"); chk(pg(25 downto 0) = "00" & x"000C81", "B3 target changed without CTRL b16");
    ctrl(x"00010000"); wr(0, x"00000C81"); ctrl(x"00010000");      -- b16 held high: one load only
    page(1, x"00010000"); chk(pg(25 downto 0) = "00" & x"000D01", "B3 load on the edge only: " & to_hstring(pg));
    ctrl(x"00000000"); ctrl(x"00010000"); ctrl(x"00000000");
    page(1, x"00000000"); chk(pg(25 downto 0) = "00" & x"000C81", "B3 reload: " & to_hstring(pg));
    -- the FAR guard and the word rule on the target
    wr(0, x"00000A01"); ctrl(x"00010000"); ctrl(x"00000000");      -- column 20: dynamic
    page(0, x"00000000"); chk(pg(2) = '0', "B4 dynamic column accepted as target");
    wr(0, x"00000C81"); wr(4, x"00000732"); ctrl(x"00010000"); ctrl(x"00000000");   -- word 50
    page(0, x"00000000"); chk(pg(2) = '0', "B4 ECC word 50 accepted as target");
    wr(4, x"00000714"); ctrl(x"00010000"); ctrl(x"00000000");
    page(0, x"00000000"); chk(pg(2) = '1', "B4 valid target refused");
    -- (an upset of the target register -> parity -> invalid is NOT simulated
    -- here: GHDL 6 cannot force through an external name; see CANARY_NOTES 8)
    regs("after the target loads");
    report "B1-B4 done: " & integer'image(nchk) & " checks, " & integer'image(errs) & " failed";

    -- ---- C: enabled, valid target; FRAME_ECC silent -> NOT READABLE misses ---
    w0 := nwr; s0 := nst;
    ctrl(x"00008000");
    page(0, x"00008000"); chk(pg(0) = '1', "C1 enable not on page 0");
    t0 := now;
    while can_fail = '0' and now - t0 < 6 ms loop
      -- host register traffic all the time: nothing may be dropped (dn = r118)
      wr(8, std_logic_vector(to_unsigned((now - t0) / 1 us, 32)));
      rd(8, "MASK written during canary operations");
      rd(16, "STATUS during canary operations");
    end loop;
    chk(can_fail = '1', "C1 no canary_fail after 6 ms of misses");
    chk(now - t0 > 1 ms and now - t0 < 3100 us, "C1 canary_fail at " & time'image(now - t0) & " (2 misses, 1 ms period)");
    chk(nwr(1) = w0(1), "C1 the canary WROTE through a port it could not read");
    chk(nst(1) > s0(1), "C1 the canary never ran an operation");
    chk(nst(0) = s0(0) and nst(2) = s0(2), "C1 operations in the slaves without a canary");
    page(0, x"00008000");
    chk(pg(4) = '1' and pg(5) = '1' and pg(6) = '0' and pg(15 downto 12) = x"5" and unsigned(pg(11 downto 8)) >= 2,
        "C1 page 0 after the misses (fail, cause misses, verdict 5, misses >= 2): " & to_hstring(pg));
    regs("canary failed");
    -- b14 acknowledges and re-arms
    ctrl(x"0000C000"); ctrl(x"00008000");
    chk(can_fail = '0', "C2 CTRL b14 did not clear canary_fail");
    page(0, x"00008000");
    chk(pg(4) = '0' and pg(5) = '0' and pg(11 downto 8) = x"0", "C2 page 0 after the ack: " & to_hstring(pg));
    -- switched off: no more operations
    ctrl(x"00000000"); tick(20000);
    s0 := nst; tick(300000);
    chk(nst(1) = s0(1), "C3 the canary operated while disabled");
    page(0, x"00000000"); chk(pg(0) = '0', "C3 enable still on page 0");
    ctrl(x"00004000"); ctrl(x"00000000");
    report "C done: " & integer'image(nchk) & " checks, " & integer'image(errs) & " failed";

    -- ---- D: dead-man (enabled, target invalid: the canary cannot run) -------
    wr(0, x"00000A01"); ctrl(x"00010000"); ctrl(x"00000000");
    s0 := nst;
    ctrl(x"00008000"); t0 := now;
    while can_fail = '0' and now - t0 < 8 ms loop tick(100); end loop;
    chk(can_fail = '1' and now - t0 >= 3 ms and now - t0 < 4100 us,
        "D1 dead-man: canary_fail=" & std_logic'image(can_fail) & " after " & time'image(now - t0) & " (dead-man 3 ms)");
    chk(nst(1) = s0(1), "D1 the canary operated with an invalid target");
    page(0, x"00008000");
    chk(pg(4) = '1' and pg(6) = '1' and pg(5) = '0', "D1 page 0 (fail, cause dead-man): " & to_hstring(pg));
    ctrl(x"0000C000"); ctrl(x"00000000");
    chk(can_fail = '0', "D2 CTRL b14 did not clear the dead-man fail");
    page(0, x"00000000"); chk(pg(4) = '0' and pg(6) = '0', "D2 page 0 after the ack: " & to_hstring(pg));
    report "D done: " & integer'image(nchk) & " checks, " & integer'image(errs) & " failed";

    -- ---- E: host injections racing the canary's operations -----------------
    -- each one issued at a different offset from the canary claiming the
    -- core; "quick" = request and start back to back (no 20 ms wait as in
    -- lib.tcl). Exactly ONE host write per injection, at the host's frame,
    -- in all three slaves; no register write lost (regs compared).
    wr(0, x"00000C81"); wr(4, x"00000714"); ctrl(x"00010000"); ctrl(x"00000000");
    ctrl(x"00008000");
    for k in 0 to 15 loop
      w0 := nwr;
      wait until rising_edge(clk) and req(1) = '1' and req(0) = '0';   -- the canary requests
      tick(k * 9);
      inject(x"00008000", x"00000D01", k mod 2 = 1);
      tick(2000);
      chk(nwr(0) = w0(0) + 1 and nwr(1) = w0(1) + 1 and nwr(2) = w0(2) + 1,
          "E host injection " & integer'image(k) & ": writes +" & integer'image(nwr(0) - w0(0)) & "/+"
          & integer'image(nwr(1) - w0(1)) & "/+" & integer'image(nwr(2) - w0(2)));
      chk(last_wfar(1) = "00" & x"000D01", "E host injection " & integer'image(k) & " wrote frame 0x"
          & to_hstring(last_wfar(1)));
      chk(wt(0) = wt(2) and wt(1) >= wt(0) and wt(1) - wt(0) < 2 us, "E host injection " & integer'image(k)
          & ": write started " & time'image(wt(1) - wt(0)) & " after Rev. 1.18's");
      if wt(1) - wt(0) > dmax then dmax := wt(1) - wt(0); end if;
      regs("after racing injection " & integer'image(k));
    end loop;
    report "E: max host-write delay vs Rev. 1.18 = " & time'image(dmax) & "; STATUS reads with Busy differing: "
      & integer'image(busy_diff);
    page(3, x"00008000");
    report "E: canary pre-emptions by the AXI path (page 3 [31:28]) = " & integer'image(to_integer(unsigned(pg(31 downto 28))));
    ctrl(x"00000000");

    -- ---- F (Rev. 1.20b): CTRL bit 18 (HS_TEST_SEL) collides with nothing --
    -- Silicon 2026-11-28 (r120_fl step 6): SCRUB_DIAG STATUS[22:17] read 0x00
    -- with b18 set and 0x12 without. b18 must only drive HS_TEST_SEL: every
    -- register (STATUS with SCRUB_DIAG in [23:16] included), every debug
    -- select and every control output must read as in Rev. 1.18, which has
    -- no b18 function at all.
    for v in 0 to 1 loop
      if v = 0 then pg := x"00000001"; else pg := x"00008001"; end if;   -- canary off / on
      ctrl(pg);
      tick(4);
      chk(hs_sel(1) = '0' and hs_sel(2) = '0', "F HS_TEST_SEL high with CTRL b18 = 0");
      rd(16, "F STATUS, b18 = 0", false);
      w0(0) := to_integer(unsigned(lr(1)(23 downto 16)));
      ctrl(pg or x"00040000");
      tick(4);
      chk(hs_sel(1) = '1' and hs_sel(2) = '1', "F HS_TEST_SEL not driven by CTRL b18");
      outs("F b18");
      regs("F CTRL b18 set");
      rd(16, "F STATUS, b18 = 1", false);
      chk(lr(1)(23 downto 16) = x"5A" and lr(2)(23 downto 16) = x"5A"
          and to_integer(unsigned(lr(1)(23 downto 16))) = w0(0),
          "F SCRUB_DIAG (STATUS[23:16]) with CTRL b18: " & to_hstring(lr(1)(23 downto 16)) & " / "
          & to_hstring(lr(2)(23 downto 16)) & ", expected 5A as with b18 = 0");
      for k in 0 to 7 loop
        ctrl(pg or x"00040000" or std_logic_vector(to_unsigned(k * 256, 32)));
        rd(28, "F debug sel " & integer'image(k) & " + b18");
      end loop;
      ctrl(pg or x"00041000"); rd(28, "F debug b12 (CORE_LIVE) + b18");
      ctrl(pg);
      tick(4);
      chk(hs_sel(1) = '0' and hs_sel(2) = '0', "F HS_TEST_SEL stuck after CTRL b18 cleared");
    end loop;
    ctrl(x"00000000");
    report "F done: " & integer'image(nchk) & " checks, " & integer'image(errs) & " failed";
    report "SUMMARY canary_axi_tb: " & integer'image(nchk) & " checks, " & integer'image(errs) & " failed";
    assert errs = 0 report "canary_axi_tb FAILED" severity failure;
    report "canary_axi_tb ALL CHECKS PASSED";
    stop_clk <= true;
    wait;
  end process;
end tb;
