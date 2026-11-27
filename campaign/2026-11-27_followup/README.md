# 2026-11-27 follow-up to the r119d record run

Board: Zybo Z7-10, build r119d_test (bitstream/r119d_test.bit). Harness: `fl.sh` / `canoff.tcl` copied from
campaign/2026-11-26_r119d_run/ (HOUT = this directory). PLAIN planting only. Lock /tmp/board.lock held by
the follow-up agent for the duration. Pass criteria are written before each step runs; results appended after.

## Step 1 - idle check (IDLE_NOT_QUIET in S8_02 attach mode)

Desk analysis before running: in S8_02 only CAPFLAGS (0x14) bits [18:15] changed, every sample, with values
5,1,14,10,7,3,0,12,9,5,2 (steps of +12/+13 mod 16 per ~1.02 s sample). rtl/v1.8/scrubber_wrapper.vhd:236
maps `wd_status <= pass_count_i & wd_unrec_i` onto 0x14 bits 18:14, i.e. [18:15] = completed sweeps mod 16
(Rev. 1.18 heartbeat; one sweep = 3.3 ms). r117_idle.tcl is a Rev. 1.17 script and its guard mask
`gmask 0x00FFFFF8` includes those bits, so a LIVE scan necessarily reports "changes". Hypothesis: benign
artefact of the idle script (it is the scan position/progress counter, not a fault indicator).

Pass criterion (written before running): on r119d_test, both `r117_idle.tcl 30` (normal, programs the board)
and `r117_idle.tcl 30 attach`: every reported change is confined to 0x14 bits [18:15] (mask 0x00078000),
bit 14 wd_unrecoverable = 0, sf = vsticky = veto = recount = fbuf = 0, wd_fires = 0, raw_d = 0, scan alive at
both ends. Additionally `idle_pc.tcl 30 attach` (copy of r117_idle.tcl with gmask 0x00F87FF8, i.e. [18:15]
excluded, and a check that pass_count keeps moving) must give IDLE_QUIET. Anything else = real activity -> STOP.

**Result (10:27-10:29, load 5.4-7.2): PASS - benign artefact.**
- S1a normal: changes=30/30, S1b attach: changes=29/30; every CHANGE differs from the previous only in 0x14[18:15]
  (and in the unmasked upper byte, e.g. 0x08../0x19.., which r117_idle ignores). Steps are -3 mod 16 per ~1.02 s
  sample = 309 sweeps/sample: frames_d = 30.26 M / 30.31 M in 30 s (1.0 M frames/s, ~3300 frames/sweep, 3.3 ms
  per sweep) - exactly the pass_count heartbeat. bit 14 (wd_unrecoverable) = 0, sf/vsticky/veto/recount/fbuf = 0,
  wd_fires = 0, raw_d = 0, scan alive (37-40 k frames/30 ms) at both ends, in both modes.
- S1c `idle_pc.tcl 30 attach` (mask without [18:15]): pc_moves=30, changes=0 -> **IDLE_QUIET**.
- Conclusion: the record run's S8_02 IDLE_NOT_QUIET is a stale mask in the Rev. 1.17 idle script (it predates the
  Rev. 1.18 pass_count/heartbeat field in 0x14[18:15]); not real activity. Suggested harness fix (not applied,
  vivado/ untouched): r117_idle.tcl gmask 0x00FFFFF8 -> 0x00F87FF8 and require pass_count to move (as idle_pc.tcl).

## Step 2 - deliberate hit storm (C_hitstorm, limit 64)

Code review of hitstorm.tcl / hs.sh before running (copied unchanged into this dir with C_PLAN.md):
- Top-level names (LIST NB NA REPS fh body lsha VEC vb T seenF seenC rest r far w m kind cap cls ess col res k) and
  proc names (diag pend61 gic61_on arm) do not collide with lib.tcl / pins.tcl globals (HROOT BIT PS7 IN_RECOVERY
  CTRLBASE WD VL* CANARY_* PINS) or procs; `$BIT` is read, never written. No BIT-style clobber.
- GIC addresses check out (ICDISER1/ICDISPR1/ICDICPR1 bit 29 = ID 61, ICDIPTR byte 0xF8F0183D -> CPU0).
- Targets: 101 distinct list-A `single` frames, columns 18,25-55 only -> none in the guarded columns 19-24.
- List path campaign/2026-11-26_r119d/lists exists; list bit_sha256 9cde14119d5f7de0 = r119d_test.bit.
- Minor (not changed): `inject` does not read the REFUSED status; a refused plant would be counted "corrected"
  (lowers the effective N) - the corrected/untouched audit still bounds it. Column key is far>>7 (half/row/col),
  as intended by the plan.

Pass criterion (written before running) = C_PLAN table: ctrl & sham: sf 0, pin 0, pending 0, 0 changed frames;
below (24): sf 0, 24/24 corrected, 0 wrong; above (80) x3: sf 1 within 3 s, sf_src = hs only, pin 1 and pend61 1,
sf_under_hold 0, inhibit (diag frozen while frames move), corrected <= 65 and untouched > 0, 0 WRONG, after ack all
80 clean, sf/pin 0, pending clears. H0/H2 JTAG readback: 0 differing bits (H2 non-zero -> STOP).

## Step 3 - r119d_s4g64 on silicon (B_s4g64) - prepared, criteria written before running

Copied B_PLAN.md, lists/ and s4g64.sh (original kept as s4g64_orig.sh). Three fixes in the copy, all harness-side:
1. S3_01 passed `R119_CANARY="$CAN"`, but fl.sh `unset R119_CANARY` and only exports it from RUN_CANARY -> the
   canary would silently have been OFF in list A. Now `RUN_CANARY="$CAN"`.
2. S2_01 `fl.sh ev` -> rb_event_cycle.sh -> rb_cycle.sh, whose last line `[ -z "${HLOCK_OWNER:-}" ] && rm -f $LOCK`
   returns 1 whenever HLOCK_OWNER is set; rb_event_cycle.sh then `|| exit 2` before rb_compare (this is exactly the
   record run's S2_04/S4_03 rc=2, see step 5). The copy runs rb_compare --expect-clean itself when no compare exists.
3. canoff before the S3_02 attach readback (S3_01 leaves the fabric canary on; fl.sh convention).
Pass criteria = B_PLAN table: S0 all hashes equal; S1_01 0 BAD; S1_02 0 bits; S1_03 >= 10/10 for the canary used
(CAN = 0x401B81 26 15); S1_04 passes 120 +-10 %, misses 0, canary_fail 0, SELF_FAULT 0; S1_05 0 bits; S2_01 every
event CORRECTED, frames exact, JTAG 0 bits (0x401B88 w24 b6 5/5, pair 0x401A84+0x401B84 5/5); S3_01 injected
172/172 PASS, sham 16/16, ctrl 8/8, neg_refuse 4/4, neg_masked >= 3/4, VOID <= 5 %, wd=0 drops=0 skip=0, canary
misses 0; S3_02 0 bits. Any JTAG residue / MISCORRECTED -> STOP.

## Step 4 - watchdog blind spot 0x40169C w78 b4 - desk analysis and criteria (written before the board run)

Record-run evidence (S3_03_wd_test, window 32.2 s, canary ON = RUN_CANARY 0x401B01 48 15):
- trials 43-47 (5/5 NO_WD): stall at t=0 with live 0x0128a780 = par-calc channel GRANTED (sel=0, grant=001, pc=1/1)
  and frames_ctr not moving; at ~0.4-0.55 s inj_req=1 (the fabric canary asking for the port); at 12.5-16.8 s the
  arbiter hands the port to the injector channel (sel=2, grant=100, inj=1/1, pc=1/0) and it stays so to the end.
  wd_fires 0, unrec 0, sweeps frozen. canary_end 0 (scan dead), no SELF_FAULT; pins were not logged.
- RTL (rtl/v1.8/scrubber_ip.vhd wd_rep_g): scan timer held by episode/injector, ep timer held by wd_inj, abs timer
  (8 x 2.684 = 21.47 s) cleared only by raw reset / soft reset / unrec / PROGRESS (rising edge of parity_calc_done) /
  enable=0 / test_freeze / not armed. With the injector channel requesting/granted for the rest of the window, only
  abs can fire, at (time of the LAST progress edge) + 21.47 s.
- Hypothesis H1: when the par-calc channel finally lets go of the port (12.5-16.8 s) its pass ends with a
  parity_calc_done edge -> abs restarts -> fire due at 34-38 s, i.e. AFTER the 32.2 s window: "NO_WD" would be a
  window artefact plus a ~2x stretched absolute bound. H2: a hold that clears abs (progress edges repeating, enable
  or test_freeze seen low/high by the core) -> never fires (real blind spot).
- Escalation check (50 WD_FIRED_NOT_RECOVERED rows): unrec_end = 0 in 50/50. Fires at ~21.3 s (abs; 45 rows,
  2 of them also at ~32 s) or 10.6/21.3/32.1 s (ep; 5 rows). With max_fires = 3 the escalation happens at the 4th
  expiry: abs-type >= 85.9 s, ep-type ~42.9 s - beyond 32.2 s, so wd_unrecoverable could not have been raised in
  that window. Not a failure; also not evidence that escalation works (needs window "esc" 51.5 s for ep-type, and
  ~95 s for abs-type stalls).
Run: wd_test_live.tcl (copy of wd_test.tcl + pins/TTC heartbeat count, CTRL, capf, frames delta, diag on every
WDLIVE line; a line on each live change and every 2 s), target 0x40169C 78 4, REPS 3 (+ sham + ctrl), window 60 s,
canary ON as in S3 (RUN_CANARY 0x401B01 48 15), then again with the canary OFF (REPS 3) to see whether the
canary's port request is part of the mechanism. Then canoff + JTAG attach.
Pass/decision criterion: H1 confirmed if every inj trial shows a fire (wd_fires +1) between 30 and 45 s and a
progress event (diag/frames movement or live change) at the hand-off time; H2 if no fire within 60 s. Either way:
0 JTAG residue after; sham/ctrl WD_QUIET; board recovers by reprogram (else STOP).

## Step 2 result (10:30-10:47, load 4.8-9.3): detector NOT triggered by the burst method - plan premise false

| arm | sf | corrected / untouched / wrong | after ack clean | pin / pend61 | verdict (script) |
|---|---|---|---|---|---|
| ctrl (80) | 0 | 80 / 0 / 0 (unchanged) | 1 | 0 / 0 | PASS |
| sham (80) | 0 | 80 / 0 / 0 | 1 | 0 / 0 | PASS |
| below (24) | 0 | 24 / 0 / 0 | 1 | 0 / 0 | PASS |
| above (80) x3 | **0, 0, 0** | 80 / 0 / 0 each | 1 | 0 / 0 | FAIL (no flag) x3 |
H0 baseline and H2 attach readback: 0 differing bits under .msk. Final word wd=0 drops=0 skip=0, scan alive.
- No wrong write in 264 planted frames (0/264), no false flag in ctrl/sham/below, no SELF_FAULT, IRQ 61 never pending,
  board recovered every arm. Flag latency / pin / IRQ / ack path therefore still NOT measured on silicon.
- Why: hit_storm_p counts writing correction EPISODES, and an episode is per GROUP (ep_group; G = 64 frames,
  scrubber_ip_pkg max_frames_per_group_c), correcting every flagged frame of that group at once. The scan covers
  3251 type-0 frames = ~51 groups, so one burst can cost at most ~51 writing episodes before the device is clean
  (80 frames in <= 50 distinct columns here -> fewer still). The C_PLAN assumption ">= 1 writing episode per planted
  frame" is wrong for G64; no single-shot burst of any size can reach 64 on this build. A storm on silicon needs
  REPEATED writes without a clean pass (the loop-type self-upset, or re-planting under the scan), or a test build
  with a lower HIT_STORM_LIMIT_G (e.g. 16). This is a test-design finding, not a detector regression.
- Minor: the script's inhibit check `diag1 == diag2` is vacuous when sf = 0 (diag 0x12 static in every arm).

## Step 5 - offline JTAG re-adjudication of S2_04 / S4_03 (host only; done early while the board ran step 2)

Note: the criterion below was fixed when the cause was found and before the comparison was run, but it was not
written into this file first (written here afterwards; the comparisons are deterministic and offline).
Criterion: `rb_compare.py <bin> --bit bitstream/r119d_test.bit --msk builds/r119d_test_458d49d+dirty/r119d_test.msk
--expect-clean` (the mode rb_event_cycle.sh uses for `full`) -> 0 differing bits = clean.
Cause of rc=2 (no _compare.txt was ever written): NOT rb_compare usage and NOT a missing expect file. The driver
exports HLOCK_OWNER; vivado/rb_cycle.sh ends with `[ -z "${HLOCK_OWNER:-}" ] && rm -f $LOCK`, which evaluates to
status 1 when HLOCK_OWNER is set, so rb_cycle.sh exits 1 after a successful readback; rb_event_cycle.sh
(`... rb_cycle.sh ... || exit 2`) then exits 2 before rb_compare. `fl.sh rb` is unaffected (it ignores rb_cycle's
status). Every `fl.sh ev` step run under a lock owner is affected. Fix (not applied, vivado/ untouched): end
rb_cycle.sh with `[ -z "${HLOCK_OWNER:-}" ] && rm -f $LOCK; exit 0` (or `if ...; then rm; fi`), same pattern
in any other script ending that way. The logs themselves show every event CORRECTED and `PREP handoff=1`, `RB done`.
**Result: S2_04_cap_pos_jtag: 0 differing bits in 0 frames (rc 0); S4_03_replay_jtag20: 0 differing bits in 0 frames
(rc 0)**; alignment 100 % at pad 101, bit sha 9cde1411. Files: S5_S2_04_cap_pos_jtag_r119d_test_compare_offline.txt,
S5_S4_03_replay_jtag20_r119d_test_compare_offline.txt.

## Step 3 result (10:49-11:15, load 3.6-5.6): PASS on every criterion

| step | result |
|---|---|
| S0 | bit 9653ebe3 = archive, list headers bit+msk ca4f09b1, body checksum OK, maps ok |
| S1_01 vl_validate | 26 checks, 0 BAD |
| S1_02 JTAG baseline | 0 differing bits |
| S1_03 canary candidates | 20/20 PASS (0x401B81 w26 b15 10/10, 0x401B01 w48 b15 10/10) -> CAN = 0x401B81 26 15 |
| S1_04 canary idle 120 s | passes 122 (120 +-10 %), misses 0, fail 0, SELF_FAULT 0, wd_fires 0, raw_d = can_raw_d = 366 |
| S1_05 JTAG attach | 0 differing bits |
| S2_01 last-column 5 x 7 | 35/35 CORRECTED (0x401B88 w24 b6 5/5; pair 0x401A84+0x401B84 5/5, 2/2 frames exact each); rb_event_cycle rc=2 again (rb_cycle/HLOCK_OWNER bug, step 5) -> offline compare: 0 differing bits |
| S3_01 list A, canary ON | 204 rows: injected 172/172 PASS (single 102, colend 30, w50ecc 30, w50hclk 10), sham 16/16, ctrl 8/8, neg_refuse 4/4 REFUSED, neg_masked 3/4 NOTLANDED; 0 VOID, 0 jtag recoveries; final wd=0 drops=0 skip=0; canary m0, 81 passes |
| S3_02 canoff + JTAG attach | 0 differing bits |
- k/n = **172/172, Clopper-Pearson 95 % [0.979, 1.000]** (one-sided 95 % lower bound 0.983).
- Named non-negative row: 149 `0x40119F w39 0x00080000` neg_masked -> landed and was corrected exactly (PASS,
  ess 0): the "masked" expectation for that bit does not hold on this placement (list-generation issue, not a
  scrubber failure). Counting it, 173/173 corrected, CP 95 % [0.979, 1.000].
- No regression vs r117c_s4g64 C3_01 (last-column set 10/10 there; 35/35 + 0 JTAG bits here).

## Step 4 result (11:16-11:28, load 5.1-6.9): mechanism found - "NO_WD" = canary hold-off + hand-off progress edge

W1 canary ON (as the record S3), 60 s window, n=3: **WD_FIRED_NOT_RECOVERED 3/3**, fires at 38.31/59.80, 38.26/59.76,
38.28/59.82 s; unrec 0; sham/ctrl WD_QUIET. W2 canary OFF, n=3: **WD_UNRECOVERABLE 3/3**, fires at 2.55/13.32/24.07,
2.60/13.34/24.06, 2.52/13.26/23.99 s (scan limit, then two episode limits), wd_unrecoverable + SELF_FAULT pin at
~36.2-36.6 s (4th expiry = 24.0 + 10.7 + poll); sham/ctrl WD_QUIET. W3 canoff + W4 JTAG attach: 0 differing bits.
Timeline with the canary ON (all 3 trials alike, WDLIVE lines in W1_*.log):
- t~0: scan stalls with the par-calc channel holding the ICAP grant (live 0x0128a780, sel=0, grant=001), frames_ctr
  flat (4 frames / 2 s), pass_count frozen, HEARTBEAT pin stops (TTC count 0 for the whole stall).
- t=0.17-0.42 s: the fabric canary raises the injector-channel request (inj_req=1). wd_inj = 1 holds the 2.68 s scan
  timer and the 10.7 s ep timer for the rest of the trial - this is why nothing fires at 2.6 s as it does with the
  canary off.
- t=8.4-8.8 s: SELF_FAULT pin goes high (canary miss path; CAPFLAGS b3 and b14 still 0).
- t<=16.76-16.83 s: the arbiter hands the port to the injector channel (sel=2, grant=100, inj=1/1, pc 1/1 -> 1/0).
- first fire at hand-off + 21.47 s (abs limit) = 38.3 s => the abs timer was restarted at the hand-off: tearing down
  the hung par-calc pass produces a parity_calc_done rising edge, which the watchdog takes as PROGRESS (prog clears
  all three timers, scrubber_ip.vhd wd_p). In the record run (hand-off 12.5-16.8 s) that put the fire at 34-38 s,
  after the 32.2 s window -> "NO_WD". H1 confirmed; the watchdog is not dead, its absolute bound is ~1.8x stretched.
- after each fire the soft reset lets the scan run ~1.3 sweeps (frames_d 4171, sweeps +1, TTC +1), then the same
  hang; the canary re-requests, so only abs runs -> fire every 21.5 s. The completed sweep clears the
  consecutive-fire count (`if scan_wrap = '1' then consec_n := 0`), so **escalation can never happen**: no
  wd_unrecoverable, CAPFLAGS b14 stays 0, for as long as it runs. With the canary OFF there is no completed sweep
  between fires and the escalation works (W2).
Would the PS supervisor have caught it? Yes, by two independent signals: HEARTBEAT pin dead from t~0 (pins.tcl
criterion: 100 ms without both levels) and SELF_FAULT pin high from ~8.5 s (canary). The record S3 had the same
canary on (canary_end 0), pins not logged there. The scrubber's OWN escalation is what fails.
Escalation check on the record S3's 50 WD_FIRED_NOT_RECOVERED rows: unrec_end 0 in 50/50 - inconclusive by window
(4th expiry >= 42.9 s), and by W1 most likely structurally blocked as well whenever a sweep completes between fires.
Proposed RTL fix (wd_abs_sweep_fix.patch, not applied/built): (1) abs timer cleared only by scan_wrap (a completed
sweep, 3.3 ms), not by a pass-done edge; (2) clear the consecutive-fire count only after wd_recover_sweeps_c (15)
sweeps since the last soft reset, in triplicated voted state like wd_consec_x. Optional (3): bound the injector
hold-off per grant (e.g. 100 ms grant age) so a canary request cannot hold the scan/ep timers for 20 s. Effect on
0x40169C: first fire <= 21.5 s from the stall, wd_unrecoverable at the 4th expiry (~86 s) instead of never.

## End state (11:29)
Board on r119d_test (reprogrammed by wd_test_live's final board_up), fabric canary off (W3 CTRL=0x1), JTAG attach
0 differing bits (W4), /tmp/board.lock removed, no xsdb left running. No STOP condition hit. vivado/, rtl/, docs/
untouched; nothing committed. Harness fixes suggested (not applied): rb_cycle.sh exit status, r117_idle.tcl gmask.
