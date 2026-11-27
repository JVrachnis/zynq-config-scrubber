  check: process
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
    procedure wait_clean_or(timeout : time) is
      variable t0 : time;
    begin
      t0 := now;
      while frames_dirty /= 0 and (now - t0) < timeout loop
        wait for 10 us;
      end loop;
    end procedure;
    procedure result(tag : string) is
    begin
      report "AUDIT RESULT scen=" & integer'image(SCEN) & " S=" & integer'image(S_TB)
           & " [" & tag & "] t=" & time'image(now)
           & " commits=" & integer'image(wr_commits)
           & " good=" & integer'image(good_commits)
           & " WORSE=" & integer'image(worse_commits)
           & " noop=" & integer'image(noop_commits)
           & " frames_dirty=" & integer'image(frames_dirty)
           & " skip_seen=" & std_logic'image(skip_seen)
           & " init=" & std_logic'image(scrub_diag(0));
    end procedure;
    variable c0 : integer;
  begin
    settle_init;
    case SCEN is
      -- ------------------------------------------------------------------
      -- A: the handler sees only part of a multi-frame event.
      -- 1  = CERN_0 as injected on silicon (frames 8,9: ECC check bits)
      -- 11 = same staging, frames 8,9 carry DATA-bit upsets
      -- 12 = same staging, frames 8,9 carry check bits 10 / 11
      -- ------------------------------------------------------------------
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
        wait for 200 us;                 -- passes go by with the flags withheld
        wait_far(16);                    -- a column-0 pass is past frames 8,9, before 26
        hold_corr <= '0';
        wait for 500 us;
        result("A after 0.5 ms");
        wait for 3 ms;
        c0 := wr_commits;
        result("A after 3.5 ms");
        wait for 1 ms;
        report "AUDIT RATE scen=" & integer'image(SCEN) & " write-backs in the last 1 ms: "
             & integer'image(wr_commits - c0);
      -- ------------------------------------------------------------------
      -- B: corrections in the LAST column of the scan range (bench column 1)
      -- 2  = one frame: adjacent double in idx 36, then a single bit in idx 60
      -- 3  = hit-storm burst: 16 single-bit frames, 8 per column
      -- 31 = 8 single-bit frames, column 0 only (control)
      -- ------------------------------------------------------------------
      when 2 =>
        inject(36, 20, x"00000030");
        wait_clean_or(6 ms);
        result("B idx36 adjacent double (last column)");
        wait for 200 us;
        inject(60, 5, x"00000001");
        wait_clean_or(6 ms);
        result("B idx60 single bit (last column)");
        wait for 200 us;
        inject(10, 5, x"00000001");
        wait_clean_or(6 ms);
        result("control idx10 single bit (column 0)");
      when 3 | 31 =>
        for k in 0 to 7 loop
          inject(20 + k, 11 + k, x"00000010");
          if SCEN = 3 then inject(50 + k, 30 + k, x"00000100"); end if;
        end loop;
        wait_clean_or(20 ms);
        result("burst");
        wait for 2 ms;
        result("burst +2 ms");
      -- ------------------------------------------------------------------
      -- 4: golden-store upset while a frame upset is pending in the same
      --    column: the re-init learns the upset as golden.
      -- ------------------------------------------------------------------
      when 4 =>
        inject(13, 44, x"00000004");
        gm_mask <= x"000000020"; gm_addr <= 44; gm_hit <= '1';   -- column-0 slot, word 44
        wait until rising_edge(clk); wait until rising_edge(clk);
        gm_hit <= '0';
        wait for 1 ms;
        result("golden upset + pending frame upset, 1 ms");
        wait for 4 ms;
        c0 := wr_commits;
        result("golden upset + pending frame upset, 5 ms");
        wait for 1 ms;
        report "AUDIT RATE scen=4 write-backs in the last 1 ms: " & integer'image(wr_commits - c0);
      -- ------------------------------------------------------------------
      -- 5: a masked (dynamic) frame changes content; then a single-bit
      --    upset in another frame of the same column and subgroup.
      --    Run with -gDYN_FRAME=30 (column 0).
      -- ------------------------------------------------------------------
      when 5 =>
        dyn_req <= '1'; wait until dyn_ack = '1' for 1 us; dyn_req <= '0';
        wait for 300 us;
        result("dynamic frame changed, no upset yet");
        inject(DYN_FRAME - 2*S_TB, 3, x"00000001");
        wait for 3 ms;
        result("single-bit upset in the dynamic frame's subgroup");
      -- ------------------------------------------------------------------
      -- 6 / 61: an upset lands in a same-subgroup frame AFTER the detecting
      --    scan pass has read it and BEFORE the handler's compare pass does.
      -- ------------------------------------------------------------------
      when 6 | 61 =>
        inject(5, 10, x"00000008");
        if pcalc_dbg(7) /= '1' then wait until pcalc_dbg(7) = '1' for 2 ms; end if;
        assert pcalc_dbg(7) = '1' report "episode never started" severity failure;
        wait_far(30);                      -- detecting pass is past frame 27
        if SCEN = 6 then inject(27, 30, x"00000040");
        else             inject(27, 30, x"000000C0"); end if;
        wait_clean_or(4 ms);
        result("upset between detection and compare pass");
        wait for 1 ms;
        result("+1 ms");
      -- ------------------------------------------------------------------
      -- 7: beyond-capacity group, mark-and-skip retry. Needs the scratch RTL
      --    with a shortened skip timer (run_audit.sh variant "skipfast").
      -- ------------------------------------------------------------------
      when 7 =>
        inject(8, 5, x"00010001");
        inject(26, 9, x"00100010");
        if skip_seen /= '1' then wait until skip_seen = '1' for 10 ms; end if;
        result("beyond capacity: skip engaged");
        for k in 1 to 12 loop
          wait for 1 ms;
          exit when worse_commits > 0;
        end loop;
        result("after skip retries");
      -- ------------------------------------------------------------------
      -- 8 / 81: FREEZE_CLK (test builds: core clock gated, ICAP controller and
      --    arbiter free-running).  8 = gate during the correction write burst,
      --    81 = gate for 3 us inside the handler's compare pass.
      -- ------------------------------------------------------------------
      when 8 =>
        inject(5, 10, x"00000008");
        wait on wr_toggle for 3 ms;        -- correction write burst has started
        wait for 300 ns;
        freeze_req <= '1';
        wait for 60 us;
        result("core clock gated during the write burst (still frozen)");
        freeze_req <= '0';
        wait for 3 ms;
        result("3 ms after thaw");
      when 81 =>
        inject(5, 10, x"00000008");
        if pcalc_dbg(7) /= '1' then wait until pcalc_dbg(7) = '1' for 2 ms; end if;
        wait until pcalc_dbg(2 downto 0) = "000" for 1 ms;   -- detecting pass over
        wait until pcalc_dbg(2 downto 0) = "010" for 1 ms;   -- compare pass streaming
        wait for 5 us;
        freeze_req <= '1'; wait for 3 us; freeze_req <= '0';
        wait_clean_or(4 ms);
        result("core clock gated 3 us inside the compare pass");
      when others =>
        wait for 1 ms;
        result("baseline");
    end case;
    report "==== AUDIT SCENARIO DONE ====";
    sim_done <= true;
    wait;
  end process;
end tb;
