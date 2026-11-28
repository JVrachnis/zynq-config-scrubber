# Rev. 1.20 - watchdog blind spot (0x40169C) and hit-storm testability, 2026-11-27

Worktree `/home/jvra/Unipi/fpgaMaster-r120`, branch `fix/r120` from `integ/rev1.17` @ fbd20c8. RTL commit 7ca2450
(builds `*_7ca2450+dirty`: "+dirty" = the per-build sed on the wrapper/package and the module-reference update, as
for r119d; `rtl.diff` in each archive). No board was used; nothing outside this worktree was edited.
Inputs: `campaign/2026-11-27_followup/README.md` (steps 2 and 4) and its `wd_abs_sweep_fix.patch`.

## 1. Fix 1 - watchdog blind spot (silicon: 0x40169C w78 b4 on r119d_test, canary ON)
Mechanism (follow-up step 4, W1): scan hung with the par-calc channel holding the ICAP grant; the fabric canary's
injector request (t = 0.2-0.4 s) held the 2.68 s scan and 10.7 s ep timers; at ~16.8 s the arbiter handed over,
the torn-down pass ended with a parity_calc_done edge = progress, which restarted the 21.5 s abs timer (first
fire 38.3 s); after each soft reset ~1.3 sweeps, then the same hang; the completed sweep cleared the
consecutive-fire count, so `wd_unrecoverable` never came.

Change (rtl/v1.8/scrubber_ip.vhd, `wd_rep_g`; all state per replica / triplicated + voted as before; boot
arming (Rev. 1.19) untouched):
| part | before (1.18/1.19) | Rev. 1.20 |
|---|---|---|
| abs (8 x 2.68 s) | cleared by any pass-done edge | cleared by a completed SWEEP (`scan_wrap`) only |
| injector hold-off | holds scan + ep, bounded only by abs (21.5 s) | new per-replica `inj` timer: 1 timeout (2.68 s) of continuous request/grant without a completed sweep = fire; not cleared by a pass-done edge |
| fire-count forgiveness | first completed sweep | `wd_recover_sweeps_c` = 15 completed sweeps (~50 ms) since the end of the last soft reset; new triplicated voted `wd_swc_x` (4-bit, saturating) |
| scan / ep timers | progress = pass-done edge | unchanged (progress moved from the common clear into each of them) |

Review of the proposed patch: (1) and (2) taken; **bug fixed**: in the patch the "swc >= 15 -> count := 0"
assignment came after the fire increment in the same cycle, so the first fire after a long healthy run left the
count at 0 (escalation one fire late) - here forgiveness is evaluated first. (3) (optional in the patch) done as
the `inj` timer, not as a 100 ms grant age: JTAG `inject` holds the request ~70 ms (more under host load) and a
fire revokes the request, so 100 ms would break campaign injections; a stuck-high hold-off input with a healthy
scan does not fire (each sweep clears `inj`). Bench-only: `sim_wd_near` abs preload 600 us -> 1 ms (abs needs a
sweep now; 10 (b) holds the injector 450 us), new sim-only port `sim_wd_inj_near`.
Expected on silicon for a 0x40169C-type stall: canary ON first fire ~2.7-3.1 s (was 38.3 s), escalation at the
4th expiry (~11-13 s) instead of never; canary OFF unchanged (2.55 s scan fire, ep fires, unrecoverable ~36 s).
Behaviour changes to expect: `r118_hold.tcl` A (stuck AXI request) fires at ~2.7 s instead of ~21.5 s; a stall
that the reset clears but that recurs within 15 sweeps escalates after 3 fires.
Cost: 3 x (28-bit counter + tc) + 3 x 4-bit `wd_swc_x` = 99 FF (seen in the builds: +98/+99 FF).

## 2. Fix 2 - hit storm: counting rule reviewed and KEPT, test limit added
Silicon (follow-up step 2): 3 x 80-frame staged burst on r119d_test, no flag. An episode corrects all flagged
frames of its 64-frame group; ~51 groups; the burst is followed by a clean sweep -> <= ~51 (there <= 32)
episodes < 64. Design intent (HITSTORM_NOTES 1, FINDINGS 19.6/20.7, TRM): a scrubber that keeps WRITING and
never scans clean. **Decision: keep "writing episodes since the last clean sweep"**:
* the burst result is the rule working - a burst is legitimate load and must not raise a sticky,
  correction-inhibiting alarm;
* a livelock never scans clean, so the count accumulates across sweeps: bench 17 (a)/(c), a livelock at ONE
  writing episode per sweep (re-scan after the write clean, next sweep dirty), flags at exactly the limit; silicon
  has flagged real self-upset loops (128 ms, 276 ms, 0.65-0.77 s, 2.24 s; FINDINGS 22);
* rejected "writes per sweep window": a one-group livelock writes ~1x per sweep -> the threshold would have to be
  ~2 and every burst of > 2 upsets would alarm; `r120_hs_sweepwin` (count cleared every sweep) misses the livelock
  in 17 (a). Counting write-backs instead of episodes: identical for a livelock, worse for bursts.
Testability: generic `hit_storm_test_limit` / port `hs_test_sel`; wrapper generic `HIT_STORM_TEST_LIMIT_G`
(default 16) selected at run time by **CTRL bit 18** (AXI slave port `HS_TEST_SEL`), gated by TEST_MODE_G in
the wrapper (production always counts to 64; the select folds away). r120_test therefore behaves exactly like a
limit-64 build unless bit 18 is written. Documented in HITSTORM_NOTES 9 and the scrubber_ip comment block.

## 3. Bench evidence (GHDL, logs in `logs/`)
New core_tb sections (production timeout via the `sim_wd_near` / `sim_wd_inj_near` preloads):
* 16 (a) hung pass + injector request pending + ONE pass-done edge at the hand-off -> abs fires at the limit:
  `PASS: section 16 (a) ... abs fired at 1000020000000 fs after the preload (not restarted)`
* 16 (b) injector session ending inside the inj bound: no fire; request held for ever behind a stall:
  `inj fired 200030000000 fs after the preload` (abs 2**31 cycles away)
* 16 (c) the board pattern: stall + request, fire, ONE sweep, same stall, x3:
  `count 1..3, wd_unrecoverable at the next expiry`
* 17 (a) livelock at one writing episode per sweep, test limit selected: `flag after 16 write-backs, 2.27 ms`
  (16 sweeps); (b) back-to-back storm, test limit: 16; (c) one-per-sweep livelock at the production limit:
  `flag after 64 write-backs, 9.2 ms`; (d) test limit, 20 spaced corrections with clean sweeps between: no flag.
* adapted: 12 (f) count still 1 after ONE sweep, 0 after 15; 13 (h) waits 15 sweeps between replicas; 10 (b)
  messages (abs preload 1 ms).

Fails with the fix removed (`sim/core_tb/evidence.sh <variant> -gSECTION_G=16|17`, scratch copies, worktree untouched):
| variant (what is put back) | result |
|---|---|
| `r120_abs_prog` abs cleared by a pass-done edge (1.19) | exit 1 `FAIL: section 16 (a): a pass-done edge at the injector hand-off restarted the absolute limit (no fire 2.3 ms after the preload ...)` |
| `r120_no_inj_bound` no inj timer (1.19) | exit 1 `FAIL: section 16 (b): an injector request held for ever behind a stall did not fire the inj bound ...` |
| `r120_first_sweep` first sweep forgives the count (1.19) | exit 1 `FAIL: section 16 (c): after fire 1 and ONE completed sweep the consecutive count is 0 (expected 1) ...` |
| `r120_hs_notest` test limit ignored (1.19) | exit 1 `FAIL: section 17 (a): flagged after 64 write-backs with the test limit selected, expected 16` |
| `r120_hs_sweepwin` rejected rule: count cleared at every sweep end | exit 1 `FAIL: section 17 (a): one-per-sweep livelock NOT flagged ... (138 write-backs in 20 ms)` |
| `none` (control) | exit 0, section 16 passed |
The older evidence.sh variants whose patterns the change moved (`wd_freeze`, `wd_inj_unbounded`,
`wd_pass_recovers`, `wd_no_consec_clear`) were re-targeted to the new text (not re-run here).

Regression (RTL 7ca2450):
| bench | result | r119d reference |
|---|---|---|
| core_tb S2G64 geom 0 (= build.sh) | **ALL CHECKS PASSED**, `AUDIT: 454 write-backs; 0 made a frame worse` | 335 / 0 (sections 16, 17 add 119) |
| core_tb S2G64 geom 1 | ALL CHECKS PASSED, 459 write-backs, 0 worse | |
| core_tb S4G64 geom 0 | ALL CHECKS PASSED, 460 write-backs, 0 worse | |
| core_tb S4G64 geom 1 | ALL CHECKS PASSED, 467 write-backs, 0 worse | had not completed on any 1.19c/d RTL |
| alg_regress (working tree = 7ca2450) | `SUMMARY: 48 passed, 0 failed, 4 known limitation (XFAIL), 1 skipped` | identical |
| sim/axi_tb (slave with the new HS_TEST_SEL port) | `SUMMARY canary_axi_tb: 65331 checks, 0 failed` / ALL CHECKS PASSED | identical |
Logs: `logs/matrix.txt`, `logs/core_tb_S{2,4}G64g{0,1}.log.xz` (full), `logs/core_tb_S2G64_geom0_passlines.txt`,
`logs/evidence.txt`, `logs/alg_regress.txt`, `logs/axi_tb.txt`.

## 4. Builds (11:52-12:07, `vivado/r120_builds.sh` = r119_builds.sh with r120 names; `r120_build.tcl` = r117_build.tcl
plus `set_param general.maxThreads 2` as a tcl.pre hook on every synth/impl step, `launch_runs -jobs 2`, Vivado
under nice 19; one build at a time; archives by `archive_build.sh` exactly as r119d)
| build | mode (OOC synthesis log) | LUT | FF | BRAM | vs r119d (LUT / FF) | WNS | worst path |
|---|---|---|---|---|---|---|---|
| r120_prod (payload c3f4ab48) | TEST_MODE_G 0, S 2, G 64, HIT_STORM 64 / TEST 16 (select tied 0) | 4763 | 4232 | 20.5 | +62 / +98 (4701 / 4134) | **+0.904** | syndr_handler/mem_module BRAM -> algorithm/uncorr_frames_in_subgr_reg/D |
| r120_s4g64 (6e9f966c) | TEST_MODE_G 1, S 4, G 64 | 5531 | 4545 | 37.5 | +43 / +99 (5488 / 4446) | +0.546 | syndr_handler/mem_module BRAM -> algorithm/FSM_hamming2_current_state_reg/D |
| r120_test (ffc495ed) | TEST_MODE_G 1, S 2, G 64 | 4787 | 4288 | 20.5 | +62 / +99 (4725 / 4189) | +0.163 | syndr_handler/mem_module BRAM -> algorithm/uncorr_frames_in_subgr_reg/D |
* prod WNS +0.904 >= +0.2: the ExtraTimingOpt re-placement (thesis-extras/prod-timing) was NOT needed. r120_test
  +0.163 is positive (no requirement for the test build; r119d_test had +0.460 - placement variance, worst path in
  the handler/algorithm, not in the watchdog).
* Netlist check (r120_prod .ll): `wd_rep_g[0..2].inj_cnt` 28 bits + `inj_tc` per replica, `wd_swc_x[0..2]` 4 bits
  each, `wd_consec_x`/`wd_hold_x`/`wd_armed_x` x3 as before - nothing optimised away.
* Mode lines: `logs/r120_builds.log`; maps `ok (payload identical to <name>.bit)` in all three MANIFESTs.
Archives (bit, routed.dcp, .ll.xz, .ebd.xz, .msk, timing/utilization reports, rtl.diff, MANIFEST):
`builds/r120_prod_7ca2450+dirty/`, `builds/r120_s4g64_7ca2450+dirty/`, `builds/r120_test_7ca2450+dirty/`;
bitstreams `bitstream/r120_{test,prod,s4g64}.bit`. List A / canary candidates must be regenerated from these
archives (new placement). Note: 0x40169C w78 b4 is essential in r120_test too, but its value is 0 there (1 in
r119d_test): it is NOT the same logic in this placement (`selfupset_ebd.py --query`).

## 5. Board first-light plan (not run; criteria fixed here before any r120 board run)
Usual rules: PLAIN planting only, guard refuses columns 19-24, `uptime` per block, > 5 % VOID = block invalid,
lock/board ownership per the board agent. CTRL bit 18 = 0 everywhere except step 6.
1. **Sanity, r120_test, canary OFF.** S0 hashes (bit = archive, list headers = build); `vl_validate` 0 BAD; JTAG
   baseline 0 bits; idle 120 s (`pins_idle.tcl`) 0 pin alarms, wd_fires 0, unrec 0, raw +0; `idle_pc.tcl 30 attach`
   IDLE_QUIET (the gmask without 0x14[18:15]); boot test `pe_boot2.tcl 30 30 30`: fires 0, unrec 0, pin 0;
   CTRL write 0x40001 reads back 0x40001 and changes nothing else (sf 0, scan alive), then CTRL 0x1.
2. **List A on r120_test and on r120_prod** (lists regenerated from each archive): every injected row PASS
   (expect 172/172), sham/ctrl all OK, neg_refuse 4/4, neg_masked >= 3/4, 0 VOID, final wd=0 drops=0 skip=0; JTAG
   attach after test 0 bits (prod: injector readback exact=1 per row).
3. **Last column 5 x 7 (r120_test)**: 35/35 CORRECTED, frames exact; JTAG 0 bits (compare offline or with the
   rb_cycle.sh exit-status fix, follow-up step 5).
4. **Canary idle (r120_test)**: `canary_pick.py` on the r120_test archive, candidate 20/20 plain plants corrected;
   canary ON 120 s: passes 120 +-10 %, misses 0, canary_fail 0, SELF_FAULT 0, **wd_fires 0** (the new inj bound
   must not fire on the canary's own requests), raw_d = can_raw_d; JTAG attach 0 bits.
5. **Watchdog**: (a) `r118_hold.tcl` A on r120_test: stuck AXI request with the scan alive -> exactly ONE fire at
   ~2.7 s (was ~21.5 s), request revoked, scan back, unrec 0. (b) `wd_test_live.tcl` 0x40169C 78 4, 60 s window,
   REPS 3, canary ON (canary from step 4) and OFF, + sham/ctrl. If it stalls the scan: PASS = first fire <= 3.5 s
   (ON) / <= 3 s (OFF) after the stall AND wd_unrecoverable + SELF_FAULT pin within 20 s (ON) / 40 s (OFF);
   FAIL = any WD_FIRED_NOT_RECOVERED without escalation in 60 s. Because the bit is different logic here
   (value 0), if it does NOT stall: screen essential CLB bits of frames 0x40169B-0x40169D with a 6 s
   wd_test_live window (canary OFF) for the "par-calc granted, frames flat" live signature, take the first that
   reproduces it and run the ON/OFF protocol. Reference/control: the same protocol on r119d_test reproduces
   38.3 s / no escalation. Sham/ctrl WD_QUIET; JTAG 0 bits after.
6. **Hit-storm with the low test limit (r120_test)**: `hitstorm.tcl` copy with CTRLBASE 0x40001 (HOLD 0x40041,
   release 0x40001). Arms: ctrl / sham (80) -> sf 0, pin 0, pending 0; below = 8 frames in 8 distinct columns ->
   sf 0, 8/8 corrected; above = 80 frames in >= 24 distinct columns x3 -> sf 1 within 3 s, sf_src = hs only, pin 1
   and IRQ 61 pending, inhibit (SCRUB_DIAG start/done frozen while the scan moves - the check must be non-vacuous:
   only with sf = 1), corrected frames = those of the first ~16 groups, untouched > 0, 0 wrong; after ack all 80
   clean, sf/pin 0. Control: the above arm once with CTRL bit 18 = 0 -> sf 0 (limit 64, as on r119d). JTAG 0 bits.
7. **Short self-upset block (r120_test, canary ON, `pins_sup.tcl` ~40 essential + 10 sham + 10 ctrl)**: 0 false
   pin alarms in sham/ctrl, every BLIND/stall fatal caught by a pin; any WD fire must be followed by recovery or
   escalation (no endless fire loop: watch for >= 4 fires without unrec); JTAG 0 bits after every block.
STOP: false alarm at idle or in sham/ctrl, a fire during list A / canary idle, any JTAG residue, MISCORRECTED.

## 6. Files
RTL: `rtl/v1.8/scrubber_ip.vhd` (wd_rep_g, hit_storm_p, generics/ports), `rtl/v1.8/scrubber_wrapper.vhd`
(HIT_STORM_TEST_LIMIT_G, CTRL b18 gating), `rtl/modules/fault_injection/fault_Injection_axi_interface.vhd`
(HS_TEST_SEL = slv_reg3(18)). Bench: `sim/core_tb/core_tb.vhd` (sections 16, 17; 10/12/13 adapted; generic
HS_TEST_G), `sim/core_tb/evidence.sh` (r120_* variants, old patterns re-targeted). Scripts: `vivado/r120_builds.sh`,
`vivado/r120_build.sh`, `vivado/r120_build.tcl`. Notes: WD_NOTES.md 12, HITSTORM_NOTES.md 9. Vivado project: the
module reference / OOC outputs of the last (r120_test) configuration (.srcs/.gen); .xpr/.runs/.cache restored
to HEAD (the build adds the thread-limit hooks itself). TRM/FINDINGS/thesis not edited (other agents own docs/).
Harness items still open from the follow-up (not done here, vivado/ harness untouched): rb_cycle.sh exit status
under HLOCK_OWNER, r117_idle.tcl gmask, hitstorm.tcl CTRLBASE for bit 18.
