# Rev. 1.18 watchdog rework - integration and first light (2026-11-25)

Worktree `fpgaMaster-int`, branch `integ/rev1.17` (start HEAD 5f196c6). Board: Zybo Z7-10. PLAIN planting only.
Host note: the PC rebooted this afternoon; other jobs load it heavily (`uptime` 14:19: load 68 / 60 / 39).
JTAG-polled times are upper bounds. A block with > 5 % VOID rows is not valid (repeat once at lower load).
Each result below carries the host load at the time. Pass criteria are written BEFORE each run.

## Stage 1 - what r117d's watchdog really does

### 1.0 Observation fix (from the code, before any board run)
- r117d exposes `wd_fires` (8 bit inside) only as: live word [2:0] = `wd_fires mod 8` (`core_live(2 downto 0)`,
  scrubber_ip.vhd:1354) and CAPFLAGS b19 = parity. Nothing wider exists on r117d.
- `wd_screen.tcl` computed `wd+N` as `([live] & 0xFF)` differences. Bits [7:3] of the live word are NOT fire-count
  bits: [3] skip_active, [4] sh_busy, [5] alg req, [6] alg grant, [7] pcalc req (lib.tcl line 178 comment is stale).
  `wd+240` = 0xF0 = bits 4..7 rose (handler busy, algorithm request+grant, calculator request) with the 3-bit fire
  count UNCHANGED. A fire needs >= 2.68 s of counting (`wd_cnt` restarts at every fire), so 240 fires in 9 s is
  physically impossible: at most 3. **Last night's "wd+240 reset storm" for 0x40129B was a decode artefact**; its
  `first_fire_ms_ub=526` is the time the handler-busy bit was first seen, not a fire.
- `wd_test.tcl` read `[wdf]` = live & 7 at start and end: correct field, cannot alias in 9 s (<= 3 fires). So the
  NO_WD rows for 0x40129B were real "no fire within 9 s" - but 9 s < the 10.7 s episode limit, which is the limit
  that applies when sh_busy is high (as the 0xF0 says it was). To be settled on silicon below.
- Stage-1 method: 3-bit field sampled every ~100 ms and unwrapped (increments counted sample to sample; at most one
  fire per 2.68 s, so no wrap can be missed), window >= 17 s (max 6 fires < 8: even end-start is unambiguous),
  CAPFLAGS b19 parity and init_drops as cross-checks, live word decoded at every change.

### 1.1 Criterion (written before the run)
Per bit, n >= 5 PLAIN, window 17 s (> 1.5 x 10.7 s), fresh board each trial. Classes:
recovers (fires <= 2, scan back and stays) / fires-then-recovers-late (first fire near 10.7 s, scan back) /
reset storm (one fire per ~2.68 s or ~10.7 s, scan never back) / held off (no fire in 17 s with a hold-off term high:
which one) / silent (no fire, no hold-off term visible) / not stalled. Sham + ctrl arms must be quiet.

### 1.2 Results (r117d_test sha 079b67a3, scripts of bf7db7a = merged wd_test.tcl with WDLIVE; host load 68..97 during the run)
Sanity: `S1_01` timeline init=1 at the first sample (t=34 ms), `S1_02` vl_validate 26 checks 0 BAD, `S1_03` JTAG baseline
0 differing bits (rc 0). `S1_04_wd17s_r117d_test.log`: 21 rows, 0 VOID, 0 JTAG recoveries; sham 3/3 and ctrl 3/3 WD_QUIET.

| bit | n | stalled | fires in 17 s (3-bit field, unwrapped) | first fire (host ub) | scan back | hold-off at the stall | class |
|---|---|---|---|---|---|---|---|
| 0x400D1C w69 b11 | 5 | 0/5 | 0 | - | (never lost) | - | **not a stalling bit on its own**: detected and corrected (raw+3, frame exact) 5/5, as in last night's 5/5 |
| 0x400D1F w69 b24 | 5 | 5/5 | 0 | none in 17 s | no | **inj_grant**: live 0x05862480 = arbiter IDLE, grant register 100 (injector) with the injector request 0, calculator requesting, never granted | **held off for ever** (stuck injector grant silences the Rev. 1.17 watchdog; nothing bounds it) |
| 0x40129B w74 b13 | 5 | 5/5 | 1 | 10.60..10.65 s | no | **episode**: sh_busy=1, alg req/grant=1 with err_corr_busy, icap_busy toggling | **fires late (episode limit 10.7 s), the reset does not clear it** - same live word after the fire; next fire due at ~21.3 s (checked in S1_05) |

`S1_06_screen_check_r117d_test.log` (reworked `wd_screen.tcl`, 24 s window, load ~57): 0x40129B w74 b13 STALL, **2 fires at
10.64 s and 21.50 s** (host ub), scan never back, live word unchanged (episode), veto=2 vsticky=1 -> **slow reset storm: one
fire per episode limit, no recovery**. The ten following candidates ALIVE with raw+3, wd+0 (the reworked screen's
injection / ALIVE path works as before).

`S1_05_seq_screen_r117d_test.log` (was 0x400D1C's stall of last night a two-upset effect? last night's SCR 21 =
0x4012A0 w65 b14 ended with recount=1, SCR 22 = 0x400D1C stalled): the pair replayed 5 times on one configuration ->
0x400D1C never stalled (0/5). Side observation, NOT adjudicated: after the first 0x4012A0 w65 b14 (raw+1) every later
flip in that log shows raw+0 (no detection, scan alive ~65-74k) - including 0x40129B, which stalls 5/5 on a fresh board.
That is the BLIND self-upset signature (scan runs, detects nothing) and it was not reprogrammed in between. Last night's
single STALL of 0x400D1C (wd+3 at 2.66 s: three fires of the 2.68 s scan timer fit in 9 s, plausible as a real count
because bits 7:3 did not change) is therefore a property of the compound state left by SCR 21, not of the bit.

### 1.3 Reconciliation with last night (2026-11-24 S3)
| bit | screen row last night | test rows last night | what is true (today) | artefact? |
|---|---|---|---|---|
| 0x400D1C w69 b11 | STALL, wd+3, no recovery | 5/5 NOT_STALLED | not a stalling bit alone (0/5 last night, 0/5 + 0/5 today); the screen's stall followed a re-count abort of the previous candidate | **screen verdict = artefact of the screen's method** (candidates share one configuration); the test rows were right |
| 0x400D1F w69 b24 | STALL, wd+0 | 5/5 NO_WD (9 s) | 5/5 stall, no fire in 17 s, held off by a stuck injector GRANT | **both right**; NO_WD is real and permanent on Rev. 1.17 (not a window effect) |
| 0x40129B w74 b13 | STALL, **wd+240**, "first fire 526 ms" | 5/5 NO_WD (9 s) | 5/5 stall inside an episode; first fire at 10.6 s, second at 21.5 s, never back | **wd+240 = decode artefact** (0xF0 = four status bits; no fire had happened); **NO_WD = window artefact** (9 s < 10.7 s episode limit). True class: WD_FIRED_NOT_RECOVERED, one fire per 10.7 s |
The suspicion in the brief ("240 fires alias to 0 in the 3-bit field") is NOT what happened: there never were 240 fires.
No wider fire counter exists on r117d; none was needed (max one fire per 2.68 s).

Expectation for Rev. 1.18 from this: a 0x400D1F-type stall (stuck injector grant) fires at the absolute limit (21.5 s);
if the reset does not clear it, escalation needs 4 x 21.5 s = 86 s -> longer than `auto` (32.2 s) AND than `esc` (51.5 s).

## Stage 2 - merge and builds
- `git merge fix/wd-escalation` into `integ/rev1.17`: **no conflict** (merge commit bf7db7a; the night run had not touched
  `vivado/lib.tcl` / `wd_test.tcl`). Run-directory conventions unchanged (`fl.sh` copied here, `HOUT` = this directory).
- Block design: `update_module_reference` adds the cell pin `HEARTBEAT` next to `SELF_FAULT`. The block design has no EMIO
  GPIO, no AXI GPIO and no PL->PS interrupt enabled (`PCW_IRQ_F2P` unused): **both pins are left unconnected cell pins**
  (no PS configuration change was made). A PS supervisor needs EMIO GPIO or IRQ_F2P added - not done here.
- `vivado/r118_builds.sh` = `r117b_builds.sh` with the r118 names (sed + `mref` per configuration, mode from the OOC log).
- `vivado/wd_screen.tcl` reworked (3-bit fire field, unwrapped; window `WDS_WIN`; WDLIVE lines); `vivado/r118_idle.tcl`.
(bench and build tables: below, filled in as results arrive)

## Stage 3 - Rev. 1.18 first light: criteria (written before any r118 board run, 14:40)
Lists for the r118_test placement in `lists/` from `builds/r118_test_94e137d+dirty` (MANIFEST `maps: ok (payload identical
to r118_test.bit)`, bit sha256 ea061c07d99efca5; `.ebd` alignment 99.14 % at +101). Last-column events and the
`VLV_COLEND` positions re-checked with `selfupset_ebd.py --query` on r118_test: all value 0, non-essential, unmasked.
(`vl_validate.tcl`'s built-in 0x400DA2/0x400DA3 column-end rows are essential on this placement - they are replaced by
`VLV_COLEND` as on r117d.)
1. **Sanity** `T1_*`: init=1 in the first timeline sample; `vl_validate` 26 checks 0 BAD; JTAG baseline 0 differing bits;
   idle 360 s (`r118_idle.tcl`): wd_fires 0, wd_unrecoverable 0, self_fault 0, no guard change, raw +0, sweep counter
   moving (>= 8 distinct values of 16, both heartbeat levels, >= 80 % of 1 Hz samples differ from the one before).
   FAIL / STOP: any fire or unrec at idle (edge-based progress firing where 1.17 was silent), sweeps static.
2. **No regression** `T2_*`: last-column set (7 events x 5, plain): every planted event CORRECTED exact, counters 0,
   JTAG 0 bits after; list A on r118_test (204 rows, 172 injected): every planted row PASS, negatives negative,
   wd_d 0, wd_unrecoverable 0 at the end, JTAG 0 bits after; list A on r118_prod (own list): same without JTAG.
   Mis-plants / REFUSED / VOID are their own classes; > 5 % VOID = block not valid. STOP on any planted row not
   corrected, any fire, unrec, or residual JTAG bit.
3. **Commanded pause / injector hold** `T3_*`: (a) upset planted under HOLD_CORRECTION (detected, not corrected), then
   injector request held (CTRL request bit, no start) for 40 s with HOLD still on: expect exactly ONE fire at ~21.5 s
   after the last sweep (host ub), `inj_REVOKED` afterwards (CTRL b1 = 1, live b25 = 0), scan back, unrec 0; the planted
   upset must STILL be detected after the fire (raw counter moving / capture at its FAR); then request dropped and HOLD
   released: corrected exactly, JTAG 0 bits. STOP if the upset is no longer detected after the fire (golden re-learn,
   the 2026-09-01 hazard) or a second fire comes. (b) pause 60 s and TEST_FREEZE 60 s: no fire, scan back.
   (c) capacity set A-H once (`capacity_events_r118_test.tcl`, plain): 0 fires, unrec 0, positives CORRECTED, E/G declared.
4. **Stalling bits** `T4_*`: screen of 320 candidates (`wd_screen.tcl`, window 32.2 s), then `wd_test.tcl 5 auto` per
   stalling bit with sham + ctrl. Expected classes only: WD_RECOVERED (<= 2 fires, scan back, clean) or
   WD_UNRECOVERABLE (exactly 3 fires, b14 set, no further fire, heartbeat stopped); sham / ctrl WD_QUIET. Findings:
   NO_WD, other fire counts, false fires. Known in advance from Stage 1: a stuck-injector-grant stall escalates only
   after 4 x 21.5 s = 86 s, beyond `auto` and `esc` - such a bit will read WD_FIRED_NOT_RECOVERED (1 fire) in 32 s and
   needs a 95 s window to be judged; an episode-type stall needs 43 s (`esc`).
5. **Self-upset block** `T5_*` (if time): 100 trials essential arm, supervisor script; per fatal: was b14 (unrec) /
   b3 (self_fault) up, was the heartbeat (sweep counter) static, and when, relative to the host supervisor's alarm.


## Stage 3 results

### T1 sanity on r118_test (bit sha256 ea061c07, 14:39-14:48, host load 51 falling to 18) - **PASS**
| item | criterion | result | evidence |
|---|---|---|---|
| initialisation | init=1 in the first timeline sample | init=1 at t=7 ms (first sample), scan running, CAPFLAGS 18:15 moving | `T1_01_timeline_r118_test.log` |
| vl_validate | 26 checks, 0 BAD | **26 checks, 0 BAD**, 0 JTAG recoveries | `T1_02_vl_validate_r118_test.log` |
| JTAG baseline | 0 differing bits | **0 differing bits in 0 frames**, rc 0 | `T1_03_rb_baseline_r118_test_compare.txt` |
| idle 360 s | 0 fires, unrec 0, sf 0, sweeps moving | **IDLE_QUIET**: 356 samples, 0 changes, wd_fires 0, unrec 0, raw +0; sweep counter: 16 of 16 values seen, 356/356 samples differ from the one before, heartbeat bit 188 x 0 / 168 x 1 | `T1_04_idle360_r118_test.log` |

Edge-based progress does not fire at idle where Rev. 1.17 stayed silent (WD_NOTES open doubt 2: closed for the idle case).


## Stage 2 results (benches and builds)

Benches on the merged tree (run with `nice`, host load 50-97):
- `sim/core_tb/build.sh`: `==== CORE CLOSED-LOOP TB: ALL CHECKS PASSED ====`, `AUDIT: 152 write-backs; 0 made a frame worse
  (0 of them in 0 XFAIL check(s)); 0 changed nothing; XPASS: 0` (as WD_NOTES 11; sections 9-13 ran, (h) PASS).
- `sim/alg_regress/run.sh` with `REF=HEAD` (the merged tree as committed; the working tree was being sed-configured by
  the builds at that time): `SUMMARY: 48 passed, 0 failed, 4 known limitation (XFAIL), 1 skipped (RTL = HEAD)`; per-write
  audit `129 frame writes audited; 6 made a frame worse (i3:1, k2:1, k4:1, k5:1, j2:2); outside the documented exceptions: 0`
  - the same line as WD_NOTES 11 / `results/after_fix.txt`.

Builds (`vivado/r118_builds.sh`, RTL = merge bf7db7a, prod / s4g64 by sed + `mref`; the archive labels carry the HEAD at
archive time, 94e137d / 628c9b1 = later commits of scripts and notes only - `rtl/` is identical to bf7db7a in all three;
`rtl.diff` in each archive shows the sed). Mode from the out-of-context synthesis log of each build.

| build | mode (synthesis log) | LUT | FF | BRAM | vs r117d (LUT / FF / BRAM) | WNS | worst path | watchdog replicas in the routed netlist (`.ll` of the archive) |
|---|---|---|---|---|---|---|---|---|
| `r118_test` (sha256 ea061c07) | `TEST_MODE_G bound to: 1`, S 2, G 64 | 4150 | 3764 | 20.5 | +172 / +259 / 0 (3978 / 3505 / 20.5) | **+0.168** | `attr_r_reg[5]` -> `syndr_handler/sm_last_c_reg[2]/D` (Rev. 1.17 re-count logic, not the watchdog) | 330 FF: 3 x 28 `scan_cnt`, 3 x 28 `ep_cnt`, 3 x 28 `abs_cnt`, 3 x 4 `ep_n`, 3 x 4 `abs_n`, 3 each of `scan_tc`, `ep_btc`, `ep_tc`, `abs_btc`, `abs_tc`, `pcd_d`, `wd_fire_x`, `wd_rst_x`, `wd_unrec_x`, 3 x 4 `wd_consec_x`, 3 x 5 `wd_hold_x`; + `wd_inhibit`, `wd_rst_d`, `inj_revoke`, 4 `pass_count` |
| `r118_prod` | `TEST_MODE_G bound to: 0`, S 2, G 64 | 4105 | 3710 | 20.5 | +192 / +271 / 0 (3913 / 3439 / 20.5) | **+0.564** | syndrome memory BRAM -> `algorithm/syndrome_scan_match_reg/D` | same 330 |
| `r118_s4g64` | `TEST_MODE_G bound to: 1`, core `subgroups_per_group bound to: 4` (x8), G 64 | 4916 | 4021 | 37.5 | +180 / +259 / 0 (4736 / 3762 / 37.5) | **+0.381** | `attr_r_reg[9]` -> `syndr_handler/rc_abort_cnt_reg[0]/CE` | 330 (count of `wd_rep_g.*` / `wd_*_x` nets) |

- Timing met in all three; no watchdog path among the worst paths (`grep wd_ timing_summary.rpt`: 0 hits in r118_test). No fix needed.
- Replicas: none merged or removed. The only "removed" message on a watchdog name in the three synthesis logs is
  `Unused sequential element wd_unrec_d_reg was removed` - that register feeds only a simulation `report` (inside
  `translate_off`), harmless. `wd_fires` is kept as the bits that are read (live [2:0], parity).
- Cost against the estimate of WD_NOTES 6 (+340 LUT / +270 FF): measured **+172..192 LUT, +259..271 FF**, BRAM unchanged.
- In the s4g64 log `fault_Injection` (the injector) still shows `subgroups_per_group bound to: 2`: its own generic default,
  not used by the scrubber core (all eight core modules are bound to 4). Not new in Rev. 1.18.
- Archives: `builds/r118_test_94e137d+dirty`, `builds/r118_prod_628c9b1+dirty`, `builds/r118_s4g64_628c9b1+dirty`, each
  `maps: ok (payload identical to <name>.bit)`.


### T2 no regression on r118_test (14:49-15:05, host load 7..50) - **PASS, as r117d**
| item | criterion | result | evidence |
|---|---|---|---|
| last-column set, 7 events x 5, plain | every planted event CORRECTED exact, counters 0, JTAG 0 bits | **35/35 CORRECTED** (25 single-frame, 10 two-frame events, all frames exact), 0 mis-plants, 0 VOID; drops / wd / sf / veto / re-count / vsticky / fbuf all 0; **JTAG after the block: 0 differing bits** | `T2_01_lastcol_5x7_r118_test.log`, `..._compare.txt` |
| stratified list A (204 rows, 172 injected), `campaign_v3.tcl ... 1 1` | every planted row PASS, negatives negative, wd_d 0 | **172/172 injected PASS, all exact by injector readback**; SHAM_OK 16/16, CTRL_OK 8/8, REFUSED 4/4, neg_masked 3 NOTLANDED + 1 landed-and-corrected (row 149 0x40119F w39: the list's known "masked but real cell" class, PASS); **0 VOID**, 0 JTAG recoveries; drops_d / wd_d / sf / veto / re-count / vsticky / fbuf 0 in all 204 rows | `T2_02_stratA_r118_test.log` |
| JTAG after list A | 0 differing bits | **0 differing bits in 0 frames**, rc 0 | `T2_03_rb_after_stratA_r118_test_compare.txt` |
| watchdog state after list A | 0 fires, unrec 0 | wd_fires 0, unrec 0, IDLE_QUIET 20 s | `T2_04_wdinfo_after_stratA_r118_test.log` |

r117d reference: 70/70 and 172/172, JTAG 0 bits. No regression.

### T3 injector hold / pause / freeze on r118_test (15:05-, host load ~11)
`T3_01_hold_r118_test.log` (first version of `r118_hold.tcl`): the script's verdict line says
`HOLD_FAIL(not_detected_before+relearn_not_detected_after_fire)`. **That verdict is a script error, not a board result**: the
script required captures at the planted FAR itself; a detection is latched at FAR+2 (lib.tcl `vl_sup_trial`), so the count
was 0 before the hold as well as after. The measured facts of that run (the criterion's "raw counter moving"):
- planted under HOLD_CORRECTION: landed (injector readback: exactly w22 0x20), raw counter = **1 dirty frame per pass**
  (96 raw events in 315078 frames), not corrected (as commanded);
- request held 40 s (CTRL 0x43): scan parked from the first poll; **one fire, first seen at 21.6 s** (host ub; absolute
  limit 21.5 s); request revoked (CTRL still 0x43, `holds=inj_REVOKED`), scan back, **unrec 0, no second fire** in the
  remaining 18 s + 6 s;
- after the fire, request still standing: raw counter still **1 dirty frame per pass**; after dropping the request,
  HOLD still on: still 1 per pass and the frame still carries exactly the planted bit (a fresh request got the port);
- HOLD released: **clean within 209 ms (ub), frame identical to its image before the plant**; guards 0, init 1, drops 0.
- B pause 60 s: 0 fires, scan back (PAUSE_OK). C TEST_FREEZE 60 s: see the log (FREEZE verdict below).
So the golden parity was NOT re-learned with the error present. The script was corrected (detection = exactly 1 dirty
frame per pass by the raw counter; captures counted at FAR+2, informational) and the hold is repeated as `T3_05`
(new log name; T3_01 stays as it is).
Side note: during scan_pause the sweep counter reads 0 and resumes afterwards (live word 0x00091401); not followed up.

T3 results (15:05-15:16, host load 11..38) - **PASS; no sign of golden re-learn**
| item | criterion | result | evidence |
|---|---|---|---|
| (a) request held 40 s with an upset held under HOLD_CORRECTION, corrected script | one fire ~21.5 s, revoked, scan back, unrec 0, upset still detected after the fire, then corrected exactly, JTAG 0 bits | **HOLD_OK**: landed (w22 0x20), 1 dirty frame per pass + 16 captures at FAR+2 before the hold; scan parked; **exactly one fire, first seen at 21.49 s** (ub); `inj_REVOKED` with CTRL still 0x43; scan back; unrec 0; after the fire still 1 dirty frame per pass (15 captures; 18 after the request was dropped), the bit still in the frame; HOLD released -> **clean in <= 177 ms, frame exact**, guards 0; no further fire. **JTAG after: 0 differing bits** | `T3_05_hold_rerun_r118_test.log`, `T3_06_rb_after_hold_rerun_r118_test_compare.txt` |
| (a) first run (script's verdict wrong, facts identical) | as above | one fire at 21.62 s (ub), revoked, 1 dirty frame per pass before and after, corrected exactly in <= 209 ms; **JTAG after: 0 differing bits** | `T3_01_hold_r118_test.log`, `T3_02_rb_after_hold_r118_test_compare.txt` |
| (b) scan_pause 60 s (and 5 s) | no fire, scan back | **PAUSE_OK** x2: 0 fires, unrec 0, scan back | `T3_01`, `T3_05` |
| (b) TEST_FREEZE 60 s (and 5 s), core clock running | no fire, scan back | **FREEZE_OK** x2: ICAP_FREE 1, 0 fires, unrec 0, scan back | `T3_01`, `T3_05` |
| (c) capacity A-H once, plain, landing by readback | positives CORRECTED, E/G declared, 0 fires | A8, A16, B, C2, C4, D, F, E', H: **9/9 CORRECTED**; E, G: FAILED with **skip declared** (skipped 1), veto 0 - as r117d; **wd_d 0 in all 11 events**; afterwards wd_fires 0, unrec 0, IDLE_QUIET | `T3_03_capacity_r118_test.log`, `T3_04_wdinfo_after_capacity_r118_test.log` |

The fire comes 21.5 s after the request is raised (the absolute limit counts from the last completed pass), the request
is revoked, and the soft reset keeps the golden store: an upset that was present throughout stays detected and is
corrected to the bit once correction is allowed. The 2026-09-01 hazard did not reproduce (n = 2 directed runs).


### T4 watchdog on stalling bits of the r118_test placement

#### T4a screen (a search, not a record; 15:16-15:47, host load 25..60)
`T4_01` / `T4_02`: the 320 candidates of `lists/wd_candidates_r118_test.txt`, reworked `wd_screen.tcl` (fire count = live[2:0]
unwrapped, 32.2 s observation). **Method defect found while reading the rows (it is also in last night's screens):** a
candidate that leaves the scrubber BLIND (scan counter moving, often ~17x slower, nothing detected: `raw+0`) is printed
ALIVE, and every later candidate on that configuration is then a flip into a scrubber that repairs nothing - the flips
accumulate until the next stall reprograms the board. Rows affected: `T4_01` 19-21, 38-39, 79-80, 100-103, 137-160 and
`T4_02` 38-160 (in `T4_02` the watchdog fired three times over ~4 min of such rows and raised wd_unrecoverable).
Last night's `S3_01` / `S3_02` on r117d: 43 and 110 ALIVE rows with `raw+0` (110 of them slow) - **153 of 317 ALIVE rows of
last night's screen were not valid screen rows**; the "320 candidates screened" of 2026-11-24 was really about 165.
Fix (commit 6437bf8): after an undetected flip or a slow scan the screen plants the canary; not detected -> row
`BLIND`, heartbeat sample and `wdinfo` printed, board reprogrammed. `T4_03_wd_rescreen_r118_test.log` repeats the 155
affected candidates with that check: 138 ALIVE, 7 STALL, 10 BLIND. Valid rows in total: 165 + 155 = **320 candidates**.

Stalls on valid rows (one flip on a clean, working scrubber), n = 1 each, 32.2 s observation:
| bit | hold-off at the stall | fires (host ub, s) | scan back | unrec at 32 s | class by the screen |
|---|---|---|---|---|---|
| 0x401322 w62 b1 | none | 2.6 | yes | 0 | recovered (scan timer) |
| 0x40131F w62 b25 | none | 2.6 | yes | 0 | recovered (scan timer) |
| 0x4011A2 w53 b8 | inj_req + inj_grant (live 0x0786a480, as a commanded hold) | 21.4 | yes | 0 | recovered at the absolute limit (stuck injector lines - the Rev. 1.17 silent class) |
| 0x40141D w79 b30 | none | 2.6 / 5.4 / 8.0 | no | **1** | unrecoverable: 3 fires, flag, no fire in the remaining 22 s |
| 0x40131D w61 b25 | none | 2.7 / 5.3 / 7.9 | no | **1** | unrecoverable |
| 0x400D9E w51 b17 | none | 2.7 / 5.3 / 8.0 | no (alive for one poll at 2.5 s) | **1** | unrecoverable |
| 0x40149B w79 b13 | none | 2.6 / 5.3 / 8.0 | no | **1** | unrecoverable |
| 0x4014A0 w79 b17 | none | 2.6 / 5.3 / 7.9 | no | **1** | unrecoverable |
| 0x40149B w80 b15 | none | 2.7 / 5.4 / 8.1 | no | **1** | unrecoverable |
| 0x40141F w79 b27 | none | 2.6 / 5.3 / 8.0 | no | **1** | unrecoverable |
| 0x40149B w79 b5 | episode (live 0xb9519670) | 10.7 / 21.4 / 32.2 | no | 0 (flag due at ~43 s) | episode hang the reset does not clear: 3 fires at the episode limit; escalation outside the window |
| 0x40149E w80 b15 | episode (live 0xb9519470) | 10.6 / 21.4 / 32.2 | no | 0 | same |
| 0x40119D w54 b16 | episode (live 0x00045690) | 10.7 / 21.4 / 32.2 | no | 0 | same |
| **0x40131C w60 b15** | **none** (live 0x013ca780: scan state RUN, calculator granted, icap busy) | **none in 32.2 s** | no | 0 | **NO fire** - finding candidate, see T4b |

Stall rows on a configuration already degraded by an earlier blinding flip (NOT single-upset results; two of them are
re-tested alone in T4b): `T4_01` row 21 0x40121E w55 b16 (AXI interface dead: `axi={far_wr ctrl_rb us_stuck}`, every
read-back value of that row is void), row 39 0x401223 w55 b18 (episode, one fire at 10.7 s, back), row 103 0x40149B w79
b22 (one fire at 17.9 s, not back).

BLIND rows of `T4_03` (canary not detected after the flip; one flip on a clean scrubber): 0x40121A w55 b23, 0x40121F w55 b0,
0x401322 w63 b30, 0x400DA0 w51 b29, 0x400DA1 w51 b9, 0x400DA2 w53 b8, 0x40119C w53 b6, 0x40119B w54 b3, 0x40121E w55 b4,
0x40119F w54 b5. Scan counter 2k-6k per 60 ms in 7 of them (normal ~65k), ~37k in 2, normal in 1 (0x40119B: injector
grant stuck - there the canary may have failed in the injector, not in the scrubber). **Heartbeat at that moment: the
sweep counter did not move within a sample of 24 fast reads in 8 of 10** (1 distinct value; the sample lasts ~20 ms, a
healthy scan shows ~6 values in it - `HBREF` lines of T5 - so this means stopped or at least several times slower:
at the ~17x lower frame rate seen, a sweep takes ~50 ms), moving in 2 (11 and 6 distinct values);
wd_fires 0 and wd_unrecoverable 0 in all 10 at the time of the row (2-4 s after the flip).
That is: on this placement the watchdog does not see a blind-but-moving scrubber within seconds (passes still complete);
the heartbeat stops in most of them, so a rate-checking PS supervisor would see 8 of these 10 at once (n = 10, screen rows).

`T4_04_wd_rescreen_h2_1_37_r118_test.log`: in `T4_02` one fire had happened somewhere in rows 1-34 (row 35's count started
at 1) although every row printed wd+0. The 37 candidates again with the absolute count in each row: 36 ALIVE, all
`wd_abs=0`; 0x400D9E stalls again (3 fires from 0, flag). **The stray fire did not reproduce** (1 unexplained fire in
~2 min of single flips into scrubber-control logic, each repaired within 1.5 s; not seen in 37 + 138 further ALIVE rows).

#### T4b `wd_test.tcl 5 auto` (window 32.2 s) on six bits, sham + ctrl each (`T4_05_wd_test_auto_r118_test.log`, 15:45-16:13, host load 18..30)
Criterion (written before): only WD_RECOVERED (<= 2 fires, scan back, clean) or WD_UNRECOVERABLE (exactly 3 fires, b14,
no further fire, heartbeat stopped); sham / ctrl WD_QUIET.
| bit | inj n | result | fires, host ub (ms) | hold-off | sham / ctrl | class |
|---|---|---|---|---|---|---|
| 0x401322 w62 b1 | 5 | 1 WD_RECOVERED, 4 NOT_STALLED (flip repaired before it stalls anything) | 2624 | none | QUIET / QUIET | recovers, one fire of the scan timer; scan, init, canary back, frame exact |
| 0x40141D w79 b30 | 5 | **5/5 WD_UNRECOVERABLE** | 2523..2612 / 5189..5281 / 7869..7971 | none | QUIET / QUIET | exactly 3 fires, b14 set, no fire in the following 24 s, sweep counter static from the first stalled poll to the end, init 1 |
| 0x401223 w55 b18 | 5 | 5/5 NOT_STALLED (corrected, exact) | - | - | QUIET / QUIET | not a stalling bit alone (its screen row was on a blinded configuration) |
| 0x4011A2 w53 b8 | 5 | **5/5 WD_RECOVERED** | 21249..21317 | inj_req + inj_grant | QUIET / QUIET | **the Rev. 1.17 silent class (stuck injector lines) now fires at the absolute limit and comes back**: scan, init, canary back, frame exact |
| 0x40149B w79 b22 | 5 | **5/5 WD_UNRECOVERABLE** | 2517..2567 / 5183..5289 / 7881..7933 | none | QUIET / QUIET | exactly 3 fires, b14 (its odd screen row - one fire at 17.9 s - was on a blinded configuration) |
| 0x40131C w60 b15 | 5 | **5/5 NO_WD** | none in 32.2 s | none | QUIET / QUIET | see below: the scan is NOT stalled |

42 rows, 0 VOID. No false fire in 6 sham + 6 ctrl trials (each 32 s).

**0x40131C w60 b15, the NO_WD rows - a real miss (corrected after `T6_02`):** the host calls a trial "stalled" when the
frame counter (debug word 2) stops. In these five trials the live word is the healthy one (0x0128a780, calculator /
arbiter cycling) and **the sweep counter keeps moving** (WDLIVE lines of trial 36: sweeps 7, 8, 10, 9, 15, 6), unrec 0,
raw +3 (the flip was seen once). `T6_02_probe_40131C_r118_test.log` (one flip on a fresh board): frame counter 0,
heartbeat sample 7 values in 29 ms (healthy: 6 in 24 ms before the flip), live word healthy, wd_fires 0 - and **the
canary is not detected (0/0, again 0 four seconds later) and the injector's readback of the frame returns garbage in
every word**. So the configuration port delivers no frames any more, to the scan or to the injector, while the scan
state machine keeps cycling: pass-done pulses clear the watchdog timers, `scan_wrap` keeps the sweep counter and the
HEARTBEAT pin toggling. **The scrubber is blind and the watchdog, wd_unrecoverable, SELF_FAULT and HEARTBEAT all say
"healthy"** (5/5 + 1). WD_NOTES 4 lists "pass-done keeps pulsing while the scan goes nowhere" as not covered by the
timers and relies on the heartbeat for it; on this bit the heartbeat does not stop either. Both progress signals are
taken from the scan state machine, not from frames actually read. The host sees it (frame counter, canary).
This is the one result of T4 outside the expected classes: **NO_WD on a blind scrubber, n = 5/5, one bit of 320
screened** (the screen can find such bits only as STALL rows, i.e. through the frame counter).

`T4_06_wd_test_esc_r118_test.log` (`wd_test.tcl 5 esc`, window 51.5 s, 16:13-16:20, load ~19): the episode-type bit
0x40149B w79 b5 (same live word as r117d's 0x40129B): **5/5 WD_UNRECOVERABLE**, exactly 3 fires at 10554..10627 /
21275..21369 / 32036..32131 ms (one per episode limit), b14 set at the end of the window (due ~43 s after the stall), no
4th fire; sham and ctrl WD_QUIET. On r117d this class fired every 10.7 s for ever.
`T4_07_rb_after_wd_r118_test_compare.txt` (after the final reprogram of the test script): 0 differing bits.

T4 summary against the criterion:
- Only the expected classes on real stalls: WD_RECOVERED 6/6 trials that stalled on two bits (one fire each: scan
  timer 2.6 s; absolute limit 21.3 s), WD_UNRECOVERABLE 15/15 on three bits (exactly 3 fires each, never a 4th).
- **0 false fires** in 7 sham + 7 ctrl trials (32-52 s each) and none in the 35 last-column events, 204 list-A rows,
  11 capacity events, 360 s idle.
- **NO_WD 5/5 on 0x40131C: finding** - the configuration port delivers no frames, the scan state machine keeps cycling,
  watchdog and heartbeat stay "healthy" (see above and T6).
- Time from stall to flag: by design 4 x 2.684 s = 10.7 s (scan-loop hang), 4 x 10.7 = 43 s (episode hang). Measured
  upper bounds: third fire seen at 7.9-8.0 s / 32.0-32.1 s; flag time itself in T6 (`r118_ack.tcl`) and T5 (PINOBS).
- Not tested with n = 5: the other unrecoverable bits of the screen (0x40131D, 0x400D9E, 0x40149B b13, 0x4014A0,
  0x40149B w80, 0x40141F: same signature, n = 1 each, 0x400D9E n = 2), 0x40131F (recovered, n = 1), the two other
  episode-type bits (n = 1, 32 s window: 3 fires, flag not yet due). Board time.
- Findings: (1) the screen's BLIND hole (fixed; last night's screen affected); (2) one stray fire in `T4_02` rows 1-34,
  not reproduced; (3) 10 of 155 re-screened candidates leave the scrubber blind with the watchdog quiet - the
  heartbeat is still in 8 of them.


### T2 (continued) list A on r118_prod (16:20-16:30, host load 18..34) - **PASS, as r117d_prod**
`T2_05_stratA_r118_prod.log` (list `lists/campaign_vectors_r118_prod.tcl`, generated from the r118_prod archive; no JTAG
adjudication possible on a production build): 204 rows, **172/172 injected PASS, exact by injector readback**, SHAM_OK
16/16, CTRL_OK 8/8, REFUSED 4/4, neg_masked 3 NOTLANDED + 1 landed-and-corrected (row 149, the same position as on the
test build); **0 VOID**, 0 JTAG recoveries; drops_d / wd_d / sf / veto / re-count / vsticky / fbuf 0 in all 204 rows.
`T2_06_wdinfo_after_stratA_r118_prod.log`: wd_fires 0, unrec 0, IDLE_QUIET, sweep counter moving.


### T5 supervised self-upset block on r118_test, essential arm (16:30-16:59, host load 5..34)
`T5_sup_b001..b009.log` (`sup118_block.tcl`, list `lists/selfupset_targets_r118_test.out` built for bit sha256 ea061c07 -
the script refuses another bitstream; window 6000 ms; fresh board before every trial; arms 8 essential : 1 sham : 1 ctrl).
125 trials, 0 VOID: **essential n = 101: 93 ALIVE_HEALED, 7 BLIND, 1 DEAD**; sham 12/12 SHAM_OK; ctrl 12/12 CTRL_OK.
Fatal 8/101 = 7.9 % (Clopper-Pearson 95 %: 3.5..15.0 %); r117d last night 40/296 = 13.5 % (9.8..17.9 %) - the intervals
overlap; different placement, different sample; no claim of a difference. Not done (board time): the JTAG baseline
after every fatal of last night's procedure (every trial starts with a reprogram; one readback at the end:
`T5_rb_final`).

What a PS supervisor would have seen that reads ONLY the pins SELF_FAULT (= CAPFLAGS b3 hit-storm OR b14
wd_unrecoverable) and HEARTBEAT (= CAPFLAGS b15, LSB of the sweep counter), per fatal (`PINOBS` lines; "heartbeat
stopped" = 1 value in 25 reads over ~0.55 s; a healthy board gives ~6 values in 20 ms, `HBREF` lines):
| trial | bit | host verdict, alarm (ms ub) | heartbeat at the host alarm | SELF_FAULT | watchdog | caught by the pins? |
|---|---|---|---|---|---|---|
| 9 | 0x401620 w13 b19 | BLIND 3295 | moving (4 values in 12 ms; 0.5 s sample not yet in the script) | 0 | 0 fires | **no** (live word b3 skip_active = 1) |
| 54 | 0x40190B w26 b7 | BLIND 1596 | **stopped** (frame counter at full rate: the scan runs but no sweep completes) | 0 | 0 fires in 3 s | yes - HEARTBEAT |
| 92 | 0x401304 w27 b25 | BLIND 5311 | moving (15 values) | 0 | 0 fires | **no** (skip_active = 1) |
| 98 | 0x40160A w62 b9 | BLIND 3158 | **stopped** | 0 | 0 fires in 3 s | yes - HEARTBEAT |
| 107 | 0x401213 w79 b25 | DEAD 159 | **stopped** | **b14 at <= 10.82 s** | 3 fires at 2.76 / 5.35 / 8.10 s, then the flag; no 4th fire | yes - HEARTBEAT at once, SELF_FAULT 10.8 s after the upset |
| 111 | 0x40158F w39 b10 | BLIND 2840 | **stopped** | 0 | 0 fires in 3 s | yes - HEARTBEAT |
| 114 | 0x401103 w50 b25 | BLIND 2985 | moving (12 values) | **b3 (hit storm) already set at the host alarm** | 0 fires | yes - SELF_FAULT, before or with the host alarm (<= 2.99 s) |
| 121 | 0x400D87 w32 b14 | BLIND 2990 | moving (13 values) | 0 | 0 fires | **no** (skip_active = 1) |

- **Pins-only coverage of the fatals: k/n = 5/8 = 62.5 % (Clopper-Pearson 95 %: 24.5..91.5 %).** By pin: HEARTBEAT
  stopped 4/8 (15.7..84.3 %), SELF_FAULT 2/8 (3.2..65.1 %; one by wd_unrecoverable, one by the hit-storm detector);
  one fatal shows both. n = 8 is small: the interval is the result, not the point value.
- Raised BEFORE the host supervisor's alarm: SELF_FAULT 1/8 (trial 114; the host's canary runs once a second, so
  "before or at"); wd_unrecoverable 0/8 - it cannot be: the host sees a dead scan within ~0.2 s, the flag needs
  4 x 2.68 s. The heartbeat had stopped by the time of the host alarm in 4/8.
- How fast: a stopped heartbeat is visible within one sweep period (3.3 ms) plus the supervisor's rate window; this
  bench cannot time it better than "stopped at the first sample after the host alarm" (0.16..3.2 s after the upset;
  the BLIND alarms are paced by the 1 s canary). SELF_FAULT: 10.8 s (unrecoverable, ub) and <= 3.0 s (hit storm).
- **The 3 of 8 the pins do not show are all "BLIND with skip_active = 1"**: the scrubber has marked a column and
  skips it (live word b3), sweeps complete, nothing is flagged on a pin. The watchdog cannot see this by design (the
  scan progresses). If the PS supervisor is to cover it, skip_active (or "skip in force for longer than X") has to
  reach a pin or SELF_FAULT - an RTL decision, not made here.
- Fires in the 93 healed essential, 12 sham and 12 ctrl trials: not recorded per trial (the VLS row has no fire column).
  A fire needs 2.68 s without a completed pass, which the host's scan check (every ~0.1 s) would have called DEAD first;
  there is one DEAD in the block and it is the trial with the fires. `T5_rb_final_r118_test_compare.txt`: 0 differing bits.
- Screen rows agree in kind: of the 10 BLIND rows of `T4_03` the heartbeat was still in 8.


### T6 directed leftovers and final board state (16:59-17:02, host load ~11..16)
- `T6_01_ack_r118_test.log` (`r118_ack.tcl` on 0x40141D w79 b30) - **ACK_OK**: fires at 2.66 / 5.32 / 7.95 s, **flag first
  seen at 10.66 s** (ub; design 10.74 s), still set and no further fire to 20 s, sweep counter one value throughout
  (heartbeat stopped), init 1, init_drops 0 (no golden re-init), SELF_FAULT b3 0. Acknowledge (CTRL b14): flag 0 at the
  next read; **re-armed**: three more fires at 2.69 / 5.36 / 8.06 s after the ack, flag again at 10.72 s.
- `T6_02_probe_40131C_r118_test.log`: see T4b (blind with every indicator healthy).
- `T6_03_rb_final_r118_test_compare.txt`: board reprogrammed with **`bitstream/r118_test.bit`** (sha256 ea061c07...),
  whole-device JTAG readback **0 differing bits in 0 frames**, rc 0. `T6_04_idle_final_r118_test.log`: IDLE_QUIET 30 s,
  wd_fires 0, unrec 0, sweep counter moving. `/tmp/board.lock` absent; no xsdb / hw_server / vivado left running.
  **Board left on r118_test, JTAG-verified clean, scrubber running.**

Stage 3 board time: 14:39-17:02 (2 h 23 min). No block had a VOID row (limit 5 %); host load during the record blocks
5..50, falling through the afternoon (per block above).

## Verdicts
| stage-3 item | criterion met? | numbers |
|---|---|---|
| 1 sanity + idle | yes | vl_validate 26/0 BAD; JTAG 0 bits; idle 360 s: 0 fires, unrec 0, sweeps moving |
| 2 no regression | yes | last column 35/35; list A 172/172 on r118_test (JTAG 0 bits) and 172/172 on r118_prod; counters 0; 0 VOID |
| 3 hold / pause | yes | 40 s injector hold: exactly one fire at 21.5 s (n = 2), revoked, golden kept (upset still detected, corrected exactly, JTAG 0 bits); pause and freeze 60 s quiet; capacity A-H 9/9 + E/G declared, 0 fires |
| 4 stalling bits | yes for real stalls; **one finding outside the classes** | 320 valid screen candidates; WD_RECOVERED 6/6 stalled trials (2 bits), WD_UNRECOVERABLE 15/15 (3 bits, exactly 3 fires, flag at <= 10.7 s resp. by 51.5 s), ack re-arms; 0 false fires in 14 controls; **0x40131C NO_WD 5/5 with a blind scrubber and a running heartbeat** |
| 5 self-upset, pins-only coverage | measured | fatal 8/101; SELF_FAULT / HEARTBEAT would have shown **5/8 (24.5..91.5 %)**; misses = BLIND with skip_active |

STOP rule: no spurious fire at idle or in any sham / ctrl / list / event block, no wd_unrecoverable at idle or during
list A, no regression against r117d, no sign of golden re-learn. Record runs were not stopped.

Findings to carry (none is a regression against r117d):
1. **0x40131C w60 b15**: configuration port dead, scan state machine cycling - watchdog silent, heartbeat toggling,
   SELF_FAULT 0 (5/5 + probe). Progress and heartbeat should be derived from frames actually read (the diag frame
   counter is such a signal). Rev. 1.17 has the same progress definition; not tested there.
2. **BLIND with skip_active** (3 of 8 fatals) is invisible on the pins.
3. One stray watchdog fire in `T4_02` rows 1-34 (single flips into scrubber-control logic, repaired), not reproduced in
   `T4_04`; cause unknown. A flip in one of the single final voters or in `wd_rst` routing would do it (WD_NOTES 4).
4. `wd_screen.tcl` screened a blind scrubber without noticing (fixed today); last night's r117d screen: ~153 rows void.
5. HEARTBEAT and SELF_FAULT are unconnected cell pins in the block design: today they are observable on AXI only.
6. Escalation latency by class: 10.7 s (scan loop), 43 s (episode), a stuck-injector stall the reset does not clear
   would need 86 s (none found: 0x4011A2 recovers at the first fire).
7. During scan_pause the sweep counter reads 0 (T3_01); not followed up.

Not done: `r118_s4g64` on the board (built and archived only); list B, replay, soak on r118; `wd_test` n = 5 on eight
further screen bits; per-fatal JTAG baselines in T5.

**Is Rev. 1.18 fit to become the record build?** Yes, on today's evidence: corrections are unchanged against r117d
on the same tests (JTAG-adjudicated), the watchdog is quiet when it should be, and each of the three r117d watchdog
behaviours of Stage 1 is replaced by a bounded one (stuck injector lines: one fire at 21.5 s and recovery; reset storms:
three fires and a latched flag). Conditions: the record runs proper (list B, replay, soak, self-upset 500) have to be
repeated on r118 before thesis numbers are quoted from it; timing margin on `r118_test` is +0.17 ns; the thesis must
not claim that HEARTBEAT + SELF_FAULT cover every fatal (5/8 here, and finding 1).
