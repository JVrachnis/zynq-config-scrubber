# Rev. 1.19 integration (2026-11-25) - canary merge, boot-time watchdog fix, first light

Worktree fpgaMaster-int, branch integ/rev1.17 (start d862a4b); merges feature/canary (2079f5b).
Log appended as it runs; each pass criterion is written BEFORE its run. Host load (`uptime`)
reported with each block (start of session: load 17.1 / 10.6 / 9.6).

## Stage 1 - merge + boot fix (no board)
### 1.1 merge
`git merge feature/canary` -> 8f8aed7, conflict-free as predicted (CANARY_NOTES 11).

### 1.2 boot fix (rtl/v1.8/scrubber_ip.vhd, watchdog block)
Per replica an ARMED flag `wd_armed_x(r)` (triplicated small state, DONT_TOUCH, 2-of-3 vote
re-sampled every cycle): `wd_armed_x(r) <= v_armed or icap_ready`, cleared by the raw reset only.
`v_armed = '0'` is one more term of the timers' clear condition (as a commanded pause: disarmed time
counts toward nothing). icap_ready = CTRL b0, the bit that starts the scan. Why this condition:
it is OR-ed with the live icap_ready every cycle, so while the scrubber runs even two flipped copies
re-arm at the next clock - no single upset disarms a running watchdog; after arming, CTRL b0
falling / stuck low does NOT disarm (the stall is caught: bench 15 (b)); enable = not scan_pause
stays a commanded pause (unchanged, already listed as not covered). 0->1 upset before start:
voted away; if it won, Rev. 1.18 boot behaviour (an alarm, not silence). Documented in the block
comment ("Rev. 1.19 BOOT ARMING").

### 1.3 bench - criteria (written before the runs)
* core_tb section 15 (new): (a) after a raw reset icap_ready low for > 4 scan timeouts (production
  timeout: 5 sim_wd_near preloads 450 us apart, each = one expired timeout; short timeout
  `-gWD_TIMEOUT_G=20000`: 5 x timeout of real time), then start -> PASS needs 0 fires,
  wd_unrecoverable 0, golden init, a sweep and a single-bit corrected. (b) icap_ready low after
  arming -> must fire within 2 ms (not disarmed), recover with a sweep, no unrecoverable.
* Discriminating: the same section with `or v_armed = '0'` removed (.runs/rev) MUST FAIL in (a).
* Regression: `./build.sh` ALL CHECKS PASSED, 0 worse write-backs; run_matrix S2G64 and S4G64 ALL
  PASS; `sim/alg_regress/run.sh REF=HEAD` 48 PASS / 4 XFAIL / 1 skip; sim/axi_tb 0 failed.

#### 1.3 results so far (boot fix)
* section 15, production timeout (`.runs/fix`): `PASS: section 15 (a) icap_ready low for > 4 scan timeouts after
  reset: 0 fires, no unrecoverable; started: init, sweep, single-bit corrected` and `PASS: section 15 (b) icap_ready
  low after arming: watchdog fired (stall caught, not disarmed), recovered`.
* section 15, `-gWD_TIMEOUT_G=20000` (5 x 200 us of real time disarmed, `.runs/short`): both PASS.
* reverted (`or v_armed = '0'` removed, `.runs/rev`): **FAILS** as required -
  `IPDBG WATCHDOG fired ... - soft reset` then
  `FAIL: section 15 (a): scrubber NOT started by the host, timeout 1 of 5: watchdog fires 1, wd_unrecoverable='0'`.

### 1.4 blind class / busy capture - analysis (before the fix)
The canary's "PASS needs the bit SEEN flagged with its own syndrome" is NOT the condition the pins finding asks for:
the canary taps FRAME_ECC itself (scrubber_ip.attr_r + SYNDROMEVALID / ECCERROR / SYNDROME) and never looks at what
the scrubber REPORTS; the host capture latch is even masked for the canary frame (`can_capmask`). In the 0x40170F
signature (column skipped, its dead frame flagged every pass, the rest corrected - P1 / P3 restored 10/10) the tap
sees the canary bit flagged and then clean: PASS for ever. Bench proof, new core_tb 14 (j) "busy capture" (two
even-multiplicity frames in one subgroup of column 1 -> mark-and-skip, reported every pass, never repaired; canary in
column 0): on the merged RTL `FAIL: (j) busy capture not flagged within 4 ms of enabling the canary (passes 14, last
verdict 1, consecutive misses 0, canary_fail='0', planted='0', dirty frames 2)`.
A first fix (sweep marker = scan read of the canary frame) failed the same check (passes 14): the correction episode
reads the canary frame too, two such reads microseconds apart looked like a quiet "sweep". Also not used: the host
capture latch itself (sticky until the HOST acks - a pins-only supervisor never acks; masked for the canary frame).

Fix (Rev. 1.19c, `scrubber_canary.vhd` + one port each in scrubber_ip / wrapper / AXI slave): the window closes early
only when the bit is seen corrected AND one complete sweep since the plant - between two toggles of the scrubber's
completed-sweep counter (WD_STATUS(1) = HEARTBEAT) - had no flagged frame other than the canary's own and those
ignored by design (new `scrubber_ip.attr_static_o` = masked list + geometry validity, i.e. `masked_hit` WITHOUT the
run-time skip term). Corrected but no quiet sweep by the time-out (100 ms = ~30 sweeps) -> new miss verdict
**12 V_M_BUSY**; 2 in a row -> canary_fail -> SELF_FAULT, bound max_miss x period + timeout = 2.1 s, wherever the
canary sits. A real upset elsewhere only lengthens the window by a sweep or two. Page 2 b31 / b30 = fdirty / qsw.
Criteria: 14 (j) PASS (canary_fail within CAN_T_BLIND of enabling, verdict 12, the canary's plants corrected by the
scrubber); the same check with the `V_M_BUSY` line removed FAILS; all other section 14 checks still PASS.

## Stage 2 - builds: criteria (written before the builds, 21:10)
`vivado/r119_builds.sh` (= r118_builds.sh with r119 names, order prod, s4g64, test so that the project is left in the
r119_test configuration): per build sed + `r117_build.sh <name> mref`; `r117_build.tcl` now adds
`rtl/modules/canary/scrubber_canary.vhd` to the project (idempotent) and, after `update_module_reference` +
`validate_bd_design`, sources `r118e_bd_pins.tcl` (now usable in-session) so the EMIO / IRQ_F2P / TTC0 nets are
re-applied after EVERY module-reference update. PASS per build: write_bitstream complete; mode in the OOC synthesis
log (`TEST_MODE_G bound to`, S, G; canary generics at default: period 100000000, enable false); canary present in the
routed netlist (scrubber_canary cells / its registers in the .ll / utilisation hierarchy, not optimised away);
watchdog replicas present incl. 3 x `wd_armed_x`; pins nets present (PINS_BD lines); WNS >= 0; LUT / FF / BRAM vs
r118e (4142 / 3764 / 20.5 test, 4100 / 3710 / 20.5 prod). Timing failure inside the canary -> one obviously safe
pipeline register only, else stop.

## Stage 2 results, first pass (RTL e94b18a, 21:09-21:28, host load ~19-22)
| build | mode (OOC synthesis log) | LUT | FF | BRAM | WNS | worst path |
|---|---|---|---|---|---|---|
| r119_prod (bit fd69449c) | TEST_MODE_G 0, S 2, G 64, CANARY_PERIOD_G 1e8, ENABLE 0 | 4676 | 4107 | 20.5 | +0.151 | attr_r[9] -> syndr_handler/rc_abort_cnt[0]/CE |
| r119_s4g64 (bit b36c5093) | TEST_MODE_G 1, S 4, G 64 | 5473 | 4419 | 37.5 | +0.253 | golden_par_mem/bot_rd_sel -> mem_rd_data |
| r119_test (bit 2ba10a76) | TEST_MODE_G 1, S 2, G 64 | 4703 | 4162 | 20.5 | **-0.213 (8 endpoints)** | attr_r[10] -> attr_static_o logic -> masked_hit -> fecc_eccerror_filt -> syndr_handler/sm_last_a[3]/D, 11 levels |
Canary present in all three (321-322 FFs under `injector/canary_inst` in the .ll); watchdog `wd_rep_g` 294 bits as r118e
plus 3 `wd_armed_x`; pins nets re-applied ("already connected" for all five in every build).
**r119_test failed timing**, and the cause is the integration, not the canary module: splitting `static_hit` out of
`masked_hit` (for `attr_static_o`) made the static geometry compare a preserved node in the core's own
attr_r -> masked_hit -> handler path. Fix (Rev. 1.19c, cycle-identical): `attr_c`, a DONT_TOUCH duplicate of
`attr_r` (same D, same enable), feeds `attr_frame_o` and a separate `static_cmp` cone for the canary;
`mask_cmp` / `masked_hit` are back to the Rev. 1.18 structure. No latency change, no behaviour change (attr_c = attr_r
every cycle). Benches re-run on it: core_tb sections 14 and 15 and a full build.sh; all three builds redone.

## Stage 3 - first light on r119_test: criteria (written 21:41, before any r119 board run; board budget 2.5 h)
PLAIN planting only; the injector guard refuses columns 19-24; no guard-disabled build; `uptime` with every block;
> 5 % VOID = block invalid. Lists from this build's own archive (`builds/r119_test_fda3f82*`), positions re-checked
with `selfupset_ebd.py --query` (value 0, non-essential, unmasked).
1. Sanity, canary OFF (reset state). PASS = `vl_validate` 26 checks 0 BAD (negatives negative); JTAG baseline 0
   differing bits; idle 120 s (`pins_idle.tcl`) 0 pin alarms, 0 fires, unrec 0, raw ECC +0; `canary status`:
   present 1, enabled 0. **Boot test** (`pe_boot2.tcl 30 30 30`: reprogram, CTRL held 0 for 30 s, then enable):
   PASS = fires 0 and unrec 0 and SELF_FAULT pin 0 at every 250 ms poll of all three, scan running after the
   enable (r118e: 12 s already gave 3 fires + wd_unrecoverable at 10.9 s).
2. No regression, canary OFF. PASS = last-column set (7 events x 5, plain, rb_event_cycle) every event CORRECTED
   exact, counters 0, JTAG 0 bits; list A (204 rows / 172 injected) `campaign_v3.tcl` every injected row PASS,
   negatives negative, 0 VOID, counters 0, JTAG after 0 bits; list A on r119_prod: same.
3. Canary target: `canary_pick.py --build builds/r119_test_*` -> candidates; each planted 20x plain through the AXI
   injector with the scrubber running: detected and corrected exactly 20/20, counters 0, JTAG clean at the end.
   A candidate that fails any one is not used.
4. Canary ON, idle 10 min. PASS = passes advance 600 +- 10 % (~1/s), misses 0 (page 3 total), canary_fail 0,
   SELF_FAULT pin 0, heartbeat pin alive throughout, 0 fires, raw ECC difference = canary raw difference, JTAG
   clean at the end (canary bit restored: attach readback 0 bits). Then list A with the canary ON and the default
   `::VL(canary_hw) 0` (switched off around every record injection): same PASS as 2, plus: the canary passes resume
   after the block, misses 0, no row disturbed (row-by-row identical verdicts to item 2).
5. Blind-class catch. Screen for BLIND fatals of this placement (short `pins_sup.tcl` block on the self-upset list,
   canary OFF, AXI supervisor = truth); for each BLIND bit found (and the staged busy-capture case: the
   beyond-capacity pair of bench 14 (j) on real frames, if it can be planted plain) n >= 3 with the canary ON:
   PASS = canary_fail + SELF_FAULT pin within 2.1 s + poll of the plant, verdict MISS_BUSY / MISS_* on page 0;
   with the canary OFF the same bit must NOT raise SELF_FAULT in the same window (discriminating half).
6. Pins-only supervisor with the canary ON (`pins_sup.tcl`, >= 100 essential + 20 sham + 20 ctrl,
   R119_CANARY_HW=1): pins coverage k/n with Clopper-Pearson 95 %, false alarms in sham / ctrl (want 0/40), compare
   r118e (6/7, CP 42-100 %).
STOP: canary false alarm in normal operation; a bit left flipped by the canary (JTAG); any regression vs r118e;
spurious fires / unrecoverable at idle -> evidence (live word, CAPFLAGS, canary pages, JTAG diff), diagnose; one
clearly-diagnosed fix + rebuild allowed, after reproducing it in the bench first.

## Stage 2 results, final (RTL fda3f82, 21:30-21:52, host load 19-25; archives builds/r119_*_fda3f82+dirty)
| build | mode (OOC synthesis log) | LUT | FF | BRAM | vs r118e (LUT / FF / BRAM) | WNS | worst path | canary / replicas |
|---|---|---|---|---|---|---|---|---|
| r119_test (bit 99b077d4) | TEST_MODE_G 1, S 2, G 64, CANARY_PERIOD_G 1e8, ENABLE_G 0 | 4718 | 4188 | 20.5 | +576 / +424 / 0 (4142 / 3764) | **+0.475** (r118e +0.303) | attr_r[11] -> syndr_handler/rc_abort_cnt[2]/CE | 322 FF `injector/canary_inst`; wd_rep_g 294 + 3 wd_armed_x; attr_c 26 |
| r119_prod (bit faf25434) | TEST_MODE_G 0, S 2, G 64 | 4691 | 4133 | 20.5 | +591 / +423 / 0 (4100 / 3710) | **+0.516** (+0.453) | attr_r[7] -> syndr_handler/rc_abort_cnt[0]/CE | 321 / 294 + 3 / 26 |
| r119_s4g64 (bit 30e9617b) | TEST_MODE_G 1, S 4, G 64 | 5484 | 4445 | 37.5 | (r118_s4g64 4916 / 4021) | **+0.441** | syndrome memory BRAM -> algorithm/i_err_corr_single_frame/D | 322 / 294 + 3 / 26 |
Mode verified in each OOC log (`ooc_synth_<name>.log.xz`); MANIFEST `maps: ok (payload identical ...)`; pins nets
"already connected" (5/5) after every module-reference update. Worst paths are the core's own (handler re-count),
none in the canary. The canary costs ~590 LUT / ~420 FF (CANARY_NOTES 10 estimated 450-550 LUT / ~395 FF).

## Stage 3 results
### 2 (part) list A on r119_prod (21:40-21:56, load 19.6 -> 16.9) - PASS
`S2_03_stratA_r119_prod.log`: 204 rows, **172/172 injected PASS** (single 102, colend 30, w50ecc 30, w50hclk 10),
sham 16/16, ctrl 8/8, neg_refuse 4/4, neg_masked 3/4 (row 149 0x40119F w39 b19 landed and was corrected exactly -
identical to r118_prod, T2_05: 3/4); 0 VOID, 0 JTAG recoveries; final word wd=0 drops=0 skip=0. The JTAG readback
after it (`S2_04`) is not possible on a PRODUCTION build: rb_prep needs TEST_FREEZE for the hand-off (prod ties it
to 0) - "PREP handoff=0 ... no readback", as on r118_prod; adjudication is by injector readback (exact=1 per row).
### 1 sanity on r119_test, canary OFF (21:56-22:05, load 16.9 -> 12.7) - PASS
| check | result | log |
|---|---|---|
| vl_validate (VLV_COLEND re-checked: all value 0, non-essential, unmasked on r119_test) | **26 checks, 0 BAD**, 0 JTAG recoveries | `S1_01_vl_validate_r119_test.log` |
| JTAG baseline | **0 differing bits** under the .msk | `S1_02_rb_baseline_r119_test_compare.txt` |
| idle 120 s (`pins_idle.tcl`) | **117 pin decisions, 0 alarms**, SELF_FAULT pin never 1, edge latch never empty, TTC 143-150 /s, frac1 0.498; wd_fires 0, unrec 0, sf 0, raw +0 | `S1_03_idle120_r119_test.log` |
| canary status | present 1, enabled 0, valid 0 (no target), passes 0 | `S1_04_canstat_r119_test.log` |
| **boot test** `pe_boot2.tcl 30 30 30` (CTRL held 0 for 30 s after programming) | **3/3: fires 0, unrec 0, SELF_FAULT pin 0 at every 250 ms poll** ("changes={...:0/0/0}" only); after the enable scan ~48 k frames/s, heartbeat alive, 0 fires, host canary ok | `S1_05_boot30x3_r119_test.log` |
On r118e the same procedure gave 3 fires and wd_unrecoverable at 10.9 s for any delay >= 12 s.

### Stage 1 regression log (continued)
* 1.4 results: `PASS: (j) canary_fail and SELF_FAULT 691880000000 fs after enable (bound 900000000000 fs), verdict 12
  (no quiet sweep); the canary's own 2 plants were all corrected by the scrubber - a restore-only canary passes here`
  and `PASS: (j) acknowledged: flagged again while the frame stays reported` (`.runs/fixj`, fixed RTL); the same check
  with the V_M_BUSY conclusion and the qsw gate removed: `FAIL: (j) busy capture not flagged within 4 ms of enabling
  the canary (passes 14, last verdict 1, ...)` (`sim/s14j_reverted_busy.log`). e1-e6 PASS with the quiet-sweep wait
  (`sim/s14e_fixed.log`) after the bench time-out went 300 -> 600 us (a real upset inside the window needs ~5 bench
  sweeps before a quiet one; silicon 100 ms = ~30 sweeps).
* sim/axi_tb on the 1.19c RTL: `SUMMARY canary_axi_tb: 65331 checks, 0 failed` / `ALL CHECKS PASSED` (its ICAP
  responder never lets the pre-check pass, so the window code is not reached there; the wiring is).
* run_matrix on e94b18a (bench P = 300 us): S2G64 geom0 `PASS AUDIT: 341 write-backs; 0 made a frame worse` = build.sh
  ALL CHECKS PASSED incl. sections 14 (a-j) and 15; S4G64 geom0 `PASS AUDIT: 347 write-backs; 0 worse`.
  S2G64 geom1 on fda3f82 FAILED in 14 (i): `injector-channel write is not a clean canary plant: frame idx 20 word 33
  bit 7` - a BENCH race, not an RTL fault: with the quiet-sweep wait a geom-1 window (longer sweep) outlasted the
  300 us bench period, the next cycle (`due` already pending) started at the verdict on the old target, and the bench
  had already switched its expectation. The design rule "a new target takes effect at the next cycle" holds; the
  bench period is now 600 us (>= window), (i) and e1-e6 re-run in geom 1: PASS. On silicon the window (~10 ms) is
  1 % of the period. Final matrix (S2G64 + S4G64, geom 0 + 1, RTL fda3f82, bench 9fbf9c0) started 22:11.
### 2 no regression on r119_test, canary OFF (22:05-22:32, load 12.7 -> 31 -> 16) - PASS
* last-column set 7 events x 5, plain (`S2_01_lastcol_5x7_r119_test.log`): **35/35 CORRECTED**, JTAG after 0 bits.
* list A (`S2_02_stratA_r119_test.log`, list `lists/campaign_vectors_r119_test.tcl` from this build, body cddde7ff):
  **172/172 injected PASS**, sham 16/16, ctrl 8/8, neg_refuse 4/4, neg_masked 3/4 (row 149, the same position and
  behaviour as on r119_prod and r118_prod), 0 VOID, 0 JTAG recoveries, final word wd=0 drops=0 skip=0;
  JTAG after (`S2_05`): **0 differing bits**.
### 3 canary target - PASS
`canary_pick.py` on the r119_test archive (alignment 99.24 % at +101): 0x401B81 w20 b15 (EDGE, col 55), 0x001701 w48
b15, 0x001781 w51 b15, 0x401B01 w10 b15 (33 columns have one); `--query`: value 0, non-essential, unmasked.
The first two planted 20x each plain through the AXI injector (`S3_01_canary_cand_r119_test.log`): **40/40 PASS**
(detected, corrected exact), JTAG after 0 bits (`S3_02`). Chosen: 0x401B81 w20 b15.
### 4 canary ON at idle - **STOP: the canary false-alarms in normal operation**
(`S4_01x_...` is a harness arg bug of can_idle.tcl - BIT shadowed the bitstream variable -, fixed; not a result.)
Evidence, healthy board, no injection, canary ON (`S4_10_candiag_r119_test.log`, `S4_13_candiag_001701_r119_test.log`,
`S5_01_busy_on_r119_test.log` pre-lines):
* EVERY cycle concludes **FOREIGN** (verdict 7, not counted): page 1 det=1 AND foreign=1, timed_out 0, restored 0;
  page 3 raw canary-frame events +3 per cycle; plant -> seen-clean 0.9-3.4 ms; the window closes by "clean + quiet
  sweep" (qsw works on silicon: no time-out). passes stay 0 -> no verdict toggle -> the **dead-man** raises
  canary_fail -> SELF_FAULT ~8 s after enable (S5_01: `fail 1 cause_miss 0 cause_dead 1 ... last FOREIGN passes 0
  raw 30 not_counted 10`, 3/3). Same on a second target in another column/half (0x001701 w48 b15): not placement.
* The scan's syndrome of the canary bit is what the canary expects (`S4_12_syndiag_r119_test.log`, canary off, host
  plant under HOLD: capture 0x401B83 syn 0x15CF = expected 0x15CF, 3/3), so the "foreign" event is an EXTRA
  canary-frame FRAME_ECC event with another syndrome inside the window - the host poll (ms) cannot catch it.
* Probably not caused by 1.19c, NOT proven: the foreign flag is set by a canary-frame event in S_WAIT; 1.19b closed
  the window at the first clean read, 1.19c keeps it open for one quiet sweep more. A real ECC-flagged read of the
  canary frame after it was seen clean is implausible (the verify readback is equal), so the extra event most
  likely falls between plant and correction, which 1.19b watched the same way - but an artefact event (pad frame
  attributed to the target) after "clean" would only be seen by 1.19c. 1.19b was never run on silicon
  (CANARY_NOTES 9). Bench model gap either way: every bench read of the canary frame carries the canary syndrome.
* Not diagnosed to one mechanism (candidates: the injector core's read-back after the plant write arriving after
  the post-operation settle; the correction episode's re-read of the frame (multi-frame read with a pad frame
  attributed to the target) - both outside the bench model). No fix made (STOP rule: one CLEARLY-diagnosed fix).
  Next step: an instrumented r119_test that latches, for the first foreign event of a window, the syndrome,
  attr_frame, sh_busy, own / scnt / clean_seen (page 3 is the natural place), 2 min of board time to read it.
Items 4 (list A with the canary ON), 5 (blind-class catch) and 6 (pins-only block with the canary ON) were NOT run
as records: with a dead-man false alarm ~8 s after every enable they would measure the false alarm, not coverage.
S5 (busy pair 0x00148C w49 0x00100010 + 0x00148E w55 0x00100010) as a side result: canary OFF 3/3 no SELF_FAULT in
6 s and skip_active never set (the pair did not drive this scrubber into a skip on silicon within 6 s), canary ON
3/3 SELF_FAULT at 1.56-1.65 s after the plant = the dead-man, not V_M_BUSY. Not evidence for or against 1.19c.

## End state (22:41)
`S6_final_rb_r119_test` (`./fl.sh rb ... r119_test`): r119_test reprogrammed, whole-device JTAG readback **0
differing bits** under the .msk, released (CTRL 0x1: scrubber running, fabric canary OFF = reset state; it must stay
off until the FOREIGN issue is fixed - enabled it raises SELF_FAULT ~8 s later through the dead-man). No xsdb /
hw_server / vivado left, `/tmp/board.lock` absent. Board time used 21:40-22:41 (~61 min of 150).

## Diagnosis and the one fix (Rev. 1.19d), 22:52-23:20
Diagnostic build `r119_diag` (archive `builds/r119_diag_dc24ec0+dirty`, rtl.diff = canary page 3 replaced by the
first foreign event of the last window: det/clean seen before it, sh_busy, its syndrome, us since the plant; RTL
reverted after the build). `S4_14_candiag3_r119_diag.log`, 4 cycles, all identical in kind:
`det_before=0 clean_before=0 sh_busy=0 syn=0x0000 at_us=72..397 | clean_lat_us=166..490` - **one event of the
target frame with ECCERROR = 1 and SYNDROME = 0, 70-400 us after the plant, before the scan's detection, handler
idle**, in every window. A zero syndrome locates nothing (single-bit: [12] = 1; double: [11:0] /= 0); it is not a
second upset of the frame. (Mechanism, not needed for the fix: the first pulse of the scan resuming after the
injector's operation, attributed to the frame the injector left in the FAR.)
Fix (`scrubber_canary.vhd`, 1.19d): in the window a target-frame event with ECCERROR = 1 and SYNDROME = 0 is ignored
(neither foreign nor clean); everything else unchanged. Reproduced in the bench first: core_tb generic `ART_G` (the
engine gives the next pulse of a frame written by the injector channel ECC = 1, syndrome 0):
unfixed RTL `FAIL: (a): 0 of 1 canary passes ... (passes 0, last verdict 7, ..., canary_fail='1')` - the silicon
signature; fixed RTL `PASS: (a) 6 canary cycles ...`. Then: full regression on 1.19d (S2G64 + S4G64 geom 0/1,
section 14 with ART_G, alg_regress) and rebuild r119d_test.

## Stage 3 again on r119d_test (1.19d: build `builds/r119d_test_458d49d+dirty`, TEST_MODE_G 1, WNS +0.460, LUT 4725 /
FF 4189): criteria (written 23:13, before the runs; same as items 1/3/4/6 above)
* JTAG baseline 0 bits. Canary target from this build's `canary_pick.py`: 0x401B01 w48 b15 (spare 0x000D81 w51 b15),
  planted 20x plain: 20/20 PASS, JTAG after 0 bits.
* Canary ON at idle 600 s: passes 600 +- 10 %, misses 0, canary_fail 0, SELF_FAULT pin 0, heartbeat alive, 0 fires,
  raw difference = canary raw difference, JTAG clean after (attach, canary off at the end).
* Pins-only block with the canary ON (`s6_sup.sh r119d_test`, R119_CANARY_HW=1, budget 35 min, N as reached): pins
  coverage k/n (CP 95 %), false alarms in sham / ctrl (want 0), BLIND fatals and whether the pins (canary) caught them.
* If time remains before 00:10: list A with the canary ON (default canary_hw 0): 172/172, rows as on r119_test.
STOP as before.
### r119d_test results (23:11-23:23, load 8.9 -> 6.9)
| check | result | log |
|---|---|---|
| JTAG baseline | 0 differing bits | `S7_01_rb_baseline_r119d_test_compare.txt` |
| canary target 0x401B01 w48 b15, 20 plain plants | **20/20 PASS** (detected, corrected exact) | `S7_02_canary_cand_r119d_test.log` |
| **canary ON, idle 600 s** | **607 passes, 0 misses (total), canary_fail 0, last PASS**, 0 pin alarms (SELF_FAULT pin 0 and heartbeat alive at every 10 s check), 0 fires, unrec 0; raw ECC difference 1821 = canary raw difference 1821 (3 events per cycle, all its own); plant -> clean 0.2-2.7 ms | `S7_03_canary_idle600_r119d_test.log` |
| JTAG after (attach, canary switched off first) | **0 differing bits** - the canary bit was restored every time | `S7_04_rb_after_idle_r119d_test_compare.txt` |
The 1.19d fix removes the silicon false alarm (r119_test: 0 passes, FOREIGN every cycle, dead-man at 8 s).
### Pins-only supervisor block, canary ON (r119d_test, 23:23-00:05, load 6-12) - `P6_sup_b001..012.log`, `P6_summary.txt`
`s6_sup.sh r119d_test` (pins_sup.tcl, R119_CANARY="0x401B01 48 15", R119_CANARY_HW=1, window 6 s, fresh board per
trial, JTAG after every block): 130 of 140 trials in the budget (94 essential, 18 sham, 18 ctrl), VOID 4 (3.1 %).
* Host verdicts: essential ALIVE_HEALED 80, **BLIND 4, DEAD 1**, ALIVE_UNHEALED 6, VOID 3.
* The 6 ALIVE_UNHEALED are a HARNESS artefact of running the canary through trials, not unhealed frames: every one
  has planted=yes healed=1 scanning=1 and only clean=0 (the raw-counter-static check at the end), and the whole-
  device JTAG readback after each of those blocks shows **0 differing bits** (P6_rb_b001..b006). Cause: the raw
  counter also counts the canary's own frame (3 events per cycle); lib.tcl `raw_static` now subtracts
  `canary raw` (e0ee75e, from block 006), but the two counters are read a few ms apart, so a canary cycle in that gap
  still leaks through (block 006 row 53; the one CTRL_FP, row 91, raw_d = 3, no pin alarm, is the same race in
  pins_sup's raw_d). Fix for the next run: read both counters back to back (or freeze-and-read), or keep
  canary_hw 0 for the clean check.
* **Pins-only coverage of the real fatals (BLIND + DEAD): 5/5 (CP 95 %: 47.8..100 %)**; with the 6 harness rows
  counted as fatal: 5/11. r118e (canary absent): 6/7 (CP 42..100 %).
* **The r118e miss class is caught**: trial 75, 0x401490 w47 b4, BLIND with **skip_active=1** and the scan moving
  (TTC 768, heartbeat alive: HB pin never alarmed) - the signature of the r118e pin miss 0x40170F w34 b5 - raised
  **SELF_FAULT at 2267 ms** (wd_fires 0, so not the watchdog; the quiet-sweep bound is 2.1 s + poll). The canary
  page was not logged by pins_sup, so the verdict (MISS_BUSY expected) is inferred, not read. The other BLIND/DEAD
  were caught by HEARTBEAT at 206-221 ms.
* False alarms: **0 pin alarms** in 80 non-fatal essential, 18 sham, 16 ctrl trials (CP 95 % upper 4.5 / 18.5 /
  20.6 %).
* The BLIND bits of this placement with the canary OFF (the discriminating half of item 5) were NOT re-run: out of
  board budget. Neither was list A with the canary ON.
Board state after the block: `P6_rb_b012` reprogrammed r119d_test, JTAG 0 differing bits, released: scrubber
running, fabric canary OFF (reset state), lock removed, no xsdb / hw_server left (00:06).

## Final regression on 1.19d (RTL 458d49d, bench e0ee75e-era core_tb with P = 600 us)
* run_matrix S2G64: geom 0 **PASS** (335 write-backs, 0 worse; = build.sh ALL CHECKS PASSED incl. 14 a-j, 15),
  geom 1 **PASS** (340, 0 worse). S4G64: geom 0 **PASS** (341, 0 worse); geom 1 still running at hand-back
  (`.runs/F2`, result -> `.runs/logs3/matrix_S4G64.txt`) - S4G64 geom 1 has not completed on any 1.19c/d RTL.
* alg_regress REF=HEAD: `SUMMARY: 48 passed, 0 failed, 4 known limitation (XFAIL), 1 skipped (RTL = HEAD)`.
* sim/axi_tb (1.19c wiring; 1.19d changes only the canary FSM classification): 65331 checks, 0 failed.
* section 14 with ART_G = true (silicon artefact model): a-f PASS; (g) fails only on "guard word changed" (the
  modelled zero-syndrome pulse REPLACES the scan's first read of the frame and reaches the handler's guard
  counters; on silicon it is an extra pulse and list A shows veto / re-count 0) - a limit of the model, misses 0,
  plants 100 = write-backs 100. ART_G stays off in the regression.
* Builds 1.19d: r119d_test (bit 9cde1411) 4725 LUT / 4189 FF / 20.5 BRAM, WNS +0.460; r119d_prod (63c93585) 4701 /
  4134 / 20.5, WNS **+0.055** (tight: placement variance, r119_prod was +0.516 on 1.19c); r119d_s4g64 (9653ebe3)
  5488 / 4446 / 37.5, WNS +0.543. Lists for r119d_test in `lists/` (`*_r119d_test.*`).

## Verdict
Boot fix: done and proven (bench discriminating, silicon 3/3 at 30 s). Quiet-sweep condition: bench-proven
(discriminating), on silicon the BLIND + skip_active class was caught by SELF_FAULT at 2.27 s in the pins block.
Canary on silicon needed 1.19d (zero-syndrome artefact); with it 607/607 passes in 10 min, 0 false pin alarms in 114
non-fatal trials. NOT yet record-ready: (1) S4G64 geom 1 on 1.19d unfinished; (2) list A with the canary ON and the
canary-OFF control of the BLIND bits not run; (3) harness: raw-counter accounting with canary_hw 1 must read the
two counters atomically before a canary-ON campaign; (4) r119d_prod WNS +0.055 - re-seed / check before a prod
record; (5) the canary page is not logged by pins_sup (verdict of trial 75 inferred).
