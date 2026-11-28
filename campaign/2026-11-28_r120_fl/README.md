# Rev. 1.20 first light on silicon (Zybo Z7-10), 2026-11-27/28

Worktree `/home/jvra/Unipi/fpgaMaster-r120`, branch `fix/r120`; builds `builds/r120_{test,prod}_7ca2450+dirty`.
Plan and criteria: `campaign/2026-11-27_rev120/README.md` section 5 (repeated / made concrete below BEFORE each step).
Harness: `fl.sh` / `canoff.tcl` / `wd_test_live.tcl` copied from campaign/2026-11-27_followup (HOUT = this dir);
vivado/rb_cycle.sh + r117_idle.tcl fixes brought from integ 84bc756 (commit 71e70b5). PLAIN planting; guard refuses
columns 19-24; lock /tmp/board.lock = `claude-r120-firstlight` (HLOCK_OWNER) for the whole session; PC rebooted
22:28, start 23:42. Canary passed only via RUN_CANARY (fl.sh unsets R119_CANARY). CTRL bit 18 = 0 except step 6.
STOP: regression vs r119d, spurious WD fire at idle / in list A / canary idle, canary false alarm, any JTAG residue
(a bit left flipped), MISCORRECTED.

Lists (`mklists.sh`, from each archive, same generator lines/seeds as 2026-11-26_r119d_run/mklists.sh):
`campaign_vectors_r120_test.tcl` (204 rows, body fd0bab2e, header bit 25471cf8 / msk dabf20b9),
`campaign_vectors_r120_prod.tcl` (204 rows, body e28ab455, bit 6fe71875 / msk 95b3a7d3),
`selfupset_targets_r120_test.out` (3510 ess + 1170 ctrl, ebd alignment 99.26 % at +101),
`canary_pick.log` (#1 0x401B81 w18 b15 EDGE col 55; spares 0x001201 w48 b15, 0x001501 w48 b15, 0x401B01 w16 b15),
`canary_cand_r120_test.tcl` (hand-written: 10 x #1 + 10 x 0x001201 w48 b15).
Column-end / last-column positions re-checked on r120_test (`selfupset_ebd.py --query`): all value 0, non-essential,
unmasked -> the r119d VLV_COLEND string and the 7 last-column events are valid unchanged. 0x40169C w78 b4: value 0,
essential 1 (CLB) - as the r120 README says, different logic from r119d (value 1 there).

## Step 1 - sanity, r120_test, canary OFF (criteria written before running)
S0: bitstream/r120_test.bit = archive bit; list headers name that bit + msk; `gen_vectors.py --verify` OK; maps ok.
S1_01 `vl_validate` 0 BAD. S1_02 JTAG baseline 0 differing bits. S1_03 `pins_idle.tcl 120` 0 pin alarms,
wd_fires 0, unrec 0, raw +0. S1_04 `r117_idle.tcl 30 attach` (fixed mask) IDLE_QUIET with pc_moves > 0.
S1_05 `pe_boot2.tcl 30 30 30`: fires 0, unrec 0, PIN_SF 0 in every delay. S1_06 `ctrl18.tcl`: CTRL 0x40001 reads
back 0x40001, sf 0, scan alive, CAPFLAGS unchanged apart from the pass_count field; then CTRL 0x1 reads back 0x1.

## Step 2 - list A on r120_test and r120_prod; Step 3 - last column 5 x 7 (criteria written before running)
S2_01 r120_test list A (canary OFF; `campaign_v3.tcl 400 r120_testA 1 <list> 1 0`): injected rows all PASS (expect
172/172 incl. the rule "neg_masked that lands and is corrected" = acceptable), SHAM_OK 16, CTRL_OK 8, REFUSED 4
(neg_refuse), NOTLANDED >= 3 of the 4 neg_masked, 0 VOID, 0 FAIL, final wd=0 drops=0 skip=0 (no WD fire in list A).
S2_02 JTAG attach readback 0 differing bits. S2_03 r120_prod list A: same counts, injector readback exact per row
(no JTAG adjudication possible on prod), final wd=0. S3_01 last column 5 x 7 (0x401B88 w24 b6; pair 0x401A84+0x401B84;
0x401BA8/0x401BA9/0x001BA8/0x001BA9 w50 b3; pair 0x401A84+0x401AA3): 35/35 CORRECTED, frames exact, JTAG 0 bits
(rb_compare rc 0 now that rb_cycle.sh exits 0 under HLOCK_OWNER). Reference r119d_s4g64 / r119d_test: 172/172, 35/35.

## Step 4 - canary idle (criteria written before running)
S4_01 canary candidates (20 plain plants: 10 x 0x401B81 w18 b15, 10 x 0x001201 w48 b15): 20/20 PASS, 0 VOID ->
CAN = 0x401B81 18 15 (spare 0x001201 48 15). S4_02 `can_idle.tcl 120 CAN fresh`: passes 120 +-10 %, misses 0,
canary_fail 0, SELF_FAULT 0, **wd_fires 0** (the new inj bound must not fire on the canary's own requests),
raw_d = can_raw_d. S4_03 canoff + JTAG attach 0 bits.

## Step 5 - watchdog (criteria written before running)
(a) S5_01 `r118_hold.tcl 40 60` (plant 0x401A85 w22 b5 under HOLD - value 0 / non-ess / unmasked on r120_test -
stuck injector request, scan alive): A = exactly ONE fire with first fire_ms_ub <= 3500 ms (r119d: ~21.5 s),
request revoked (holds inj_REVOKED), scan back, unrec 0, no relearn -> HOLD_OK; B PAUSE_OK, C FREEZE_OK (no fire).
(b0) S5_02 screen, canary OFF, 6 s window, REPS 1: 0x40169C w78 b4 + the six record-run WD_FIRED_NOT_RECOVERED bits
that are essential on r120_test (0x40169B w78 b5, 0x40169E w78 b15, 0x4016A2 w80 b12, 0x4016A2 w81 b6,
0x4016A3 w78 b13, 0x4016A3 w79 b15; the other four are non-essential here). Purpose: which bits stall the scan on
this placement, and with which live signature (par-calc granted, frames flat = the 0x40169C type). Sham/ctrl WD_QUIET.
(b) ON/OFF protocol on the 0x40169C bit or, if it does not stall, the first screened bit with the par-calc-granted
signature: `wd_test_live.tcl 3 60000`, canary ON (RUN_CANARY = CAN) and OFF. PASS = every inj row: first fire
<= 3.5 s (ON) / <= 3 s (OFF) after the stall AND WD_UNRECOVERABLE (unrec_end 1, SELF_FAULT pin seen) - escalation
within 20 s (ON) / 40 s (OFF); FAIL = any WD_FIRED_NOT_RECOVERED without escalation in 60 s. sham/ctrl WD_QUIET.
(c) re-test 2-3 stalling record-run bits (canary OFF, REPS 1, window 100 s >= 60 s; an abs-type stall reset every
21.5 s escalates at the 4th expiry ~86 s): PASS = every stalling row ends WD_UNRECOVERABLE (or WD_RECOVERED);
FAIL = WD_FIRED_NOT_RECOVERED with unrec_end 0. canoff + JTAG attach 0 bits after.

**Step 1 result (23:45-23:53, load 1.0-1.4): PASS.** S0 OK (r120_test 25471cf8 / msk dabf20b9, r120_prod 6fe71875 /
msk 95b3a7d3, list checksums OK, maps ok). S1_01 vl_validate 26 checks 0 BAD. S1_02 JTAG baseline 0 differing bits
(rc 0, compare written - rb_cycle fix works). S1_03 pins_idle 120 s: pin_alarms 0, sf_pin 0, TTC 145.5-147.0/s,
wd_fires 0, unrec 0, raw_d 0. S1_04 r117_idle 30 attach (fixed mask): pc_moves 30, changes 0, IDLE_QUIET.
S1_05 boot 3 x 30 s CTRL=0: fires 0, unrec 0, PIN_SF 0 throughout, scan/canary fine after enable. S1_06 CTRL 0x40001
reads back 0x40001, CAPFLAGS unchanged outside pass_count, sf 0, scan 31.5 k/30 ms; back to 0x1.

## Step 6 - hit storm with the test limit (criteria written before running)
`hs120.tcl` = followup/hitstorm.tcl with a CTRL base per arm (HOLD = base|0x40) and an expected flag per arm; list =
r120_test list A `single` rows (distinct frames, distinct columns first; columns 18, 25-55 only). Canary OFF.
Arms (fresh board each), base 0x40001 (b18 -> limit 16) unless noted:
ctrl (80) / sham (80): sf 0, pin 0, pend61 0, 0 changed frames. below = 8 frames in 8 distinct columns: sf 0, 8/8
corrected, 0 wrong. above = 80 frames x3: sf 1 within 3 s, sf_src = hs only, SELF_FAULT pin 1 and IRQ 61 pending,
inhibit (SCRUB_DIAG frozen 1 s while the frame counter moves; non-vacuous since sf = 1), untouched > 0, 0 WRONG,
after ack all 80 clean, sf/pin 0, pending clears. Control arm above64 = 80 frames with base 0x1 (b18 = 0, limit 64):
sf 0, 80/80 corrected (as r119d). H0 JTAG baseline / H2 attach after: 0 bits.

## Step 7 - short three-arm self-upset block (criteria written before running)
`s7.sh`: pins_sup.tcl PINS_ARMS=6211, N 100 = 60 essential / 20 control / 10 sham / 10 ctrl, window 6 s, seed
20261128, list selfupset_targets_r120_test.out, canary ON (CAN, R119_CANARY_HW=1); a block ends on any fatal or pin
alarm -> reprogram JTAG baseline. PASS: 0 pin alarms and 0 AXI alarms in sham/ctrl/control (no false alarm, no
canary false alarm), every fatal (DEAD/BLIND/ALIVE_UNHEALED) caught by a pin (pin_first != -), no endless fire loop
(no row with >= 4 WD fires without unrec), VOID <= 5 %, every JTAG baseline after a fatal block and the final
attach readback 0 bits.

**Step 2 result (23:53-00:09, load 0.5-0.8): PASS, identical to r119d.**
| run | injected PASS | sham | ctrl | neg_refuse | neg_masked | VOID / FAIL | wd_d / final | evidence |
|---|---|---|---|---|---|---|---|---|
| S2_01 r120_test | 172/172 (single 102, colend 30, w50ecc 30, w50hclk 10) | 16/16 | 8/8 | 4/4 REFUSED | 3/4 NOTLANDED | 0 / 0 | 0 in every row; wd=0 drops=0 skip=0 | exact=1 in 173/173; S2_02 JTAG attach 0 bits |
| S2_03 r120_prod | 172/172 (same split) | 16/16 | 8/8 | 4/4 | 3/4 | 0 / 0 | 0; wd=0 drops=0 skip=0 | injector readback exact=1 in 173/173 (no JTAG on prod) |
The 4th neg_masked row is again 149 `0x40119F w39 0x00080000` (landed, corrected exactly) - same list-generation
caveat as on r119d_s4g64. Counting it: 173/173 per build, CP 95 % [0.979, 1.000] each. No WD fire in either list.

**Step 3 result (00:09-00:14): PASS.** S3_01 35/35 CORRECTED (7 events x 5), nexact = nframes in 35/35 (pairs 2/2),
wd_d 0, sf 0 in every event; rb_event_cycle rc 0 and the compare was written by the harness itself (rb_cycle fix):
**0 differing bits in 0 frames** under .msk.

**Step 4 result (00:15-00:19): PASS.** S4_01 20/20 PASS (0x401B81 w18 b15 10/10, 0x001201 w48 b15 10/10) -> CAN =
0x401B81 18 15. S4_02 canary ON 120 s: passes 121, misses 0, fail 0, pin_sf 0, **wd_fires 0**, unrec 0, sf 0,
raw_d = can_raw_d = 363. S4_03 canoff + JTAG attach 0 bits. (The task brief asked for a 10-min canary idle: see S4_04.)

**Step 5 (a) result (00:18-00:22): PASS - fix 1 (inj bound) confirmed on silicon.** S5_01 A: plant landed, request
raised with the scan parked (inj_req+inj_grant) -> exactly ONE fire at <= 2781 ms (host poll upper bound; r119d:
~21.5 s), holds inj_REVOKED, scan back at the same poll, unrec 0, no second fire in 40 s + 6 s; the upset was still
detected after the fire (dirty_est 1, no relearn) and was corrected exactly after the HOLD release -> HOLD_OK.
B scan_pause 60 s: 0 fires, PAUSE_OK. C TEST_FREEZE 60 s: 0 fires, FREEZE_OK.

**Step 5 (b0) screen result (00:22-00:26): none of the 7 bits stalls the scan on r120_test** (7/7 NOT_STALLED,
sham 7/7 + ctrl 7/7 WD_QUIET, 0 fires). As the r120 README anticipated, 0x40169C w78 b4 is different logic here,
and so are the record-run bits (placement-specific). (b1) next: the full screen of the 320 `wd_targets.py`
candidates of r120_test (`s5s.sh`, wd_screen.tcl as the r119d S3 screen, 8 s stall window, <= 10 stalls per half).
Criterion for picking the protocol bit (fixed before the screen): the first STALL row whose first stalled live word
shows the par-calc channel granted (pc=1/1, sel=0, grant=001) with frames flat = the 0x40169C type; if none, the
first stall that holds the injector/episode timers; the (c) re-test uses up to 3 further distinct stall bits
(preferably those that fired but did not come back within 8 s = the record run's WD_FIRED_NOT_RECOVERED class).
Screen rows themselves are a search, not a record; a STALL that fires is fine, a stall with NO fire in 8 s is noted.

**Step 5 (b1) screen result (00:27-00:37):** 320 candidates -> 15 distinct stall bits (6 + 9), 7 blind rows
(scrubber repaired nothing / canary: reprogrammed by the screen - search only). Stall types seen (canary OFF):
* par-calc channel granted, frames flat (live0 0x0128a780/a580, pc=1/1 sel=0 grant=001): **0x401820 w82 b9** - scan
  fire at <= 2689 ms, then the algorithm/episode channel holds (holds_end=episode, not back in 8 s) = the 0x40169C type;
  0x40181A w83 b2, 0x40181B w84 b14, 0x401821/0x401822 w84 b21: same live0 but fire every ~2.65 s (3 in 8 s).
* scan-driver type (live0 0x0009x400 etc.): 0x40129A/C/D/E, 0x40131E w59 b0 - fires at 2.6/5.3/8.0 s, not back.
* episode-held from the start (live0 0xb8../0xb9.., holds0=episode): 0x40131E w60 b6, 0x401823 w85 b29 - no fire in
  8 s (< 10.7 s episode limit; expected).
Protocol bit (rule above): **0x401820 w82 b9**. (c) bits: 0x40129C w44 b30 (scan type, repeated fires),
0x40131E w60 b6 and 0x401823 w85 b29 (episode-held). None of the record-run bits stalls on this placement.
Criteria for (b) and (c) as written above; for (c) on this placement: PASS = WD_UNRECOVERABLE (unrec_end 1, SF pin)
within the 100 s window for every stalling row.

**Step 5 (b) result (00:37-00:49): canary OFF PASS, canary ON FAIL - fix 1 does NOT close the canary blind spot.**
| run | inj rows | first fire (s, host ub) | fires (s) | escalation | sham / ctrl |
|---|---|---|---|---|---|
| S5_04 canary ON (CAN 0x401B81 18 15), 60 s | 3/3 WD_FIRED_NOT_RECOVERED | 21.29-21.33 | 21.3/32.0/53.5, 21.3/42.8/53.5, 21.3/32.0/53.5 | none in 60 s (unrec_end 0); SELF_FAULT pin seen (canary path) in 3/3 | WD_QUIET / WD_QUIET |
| S5_05 canary OFF, 60 s | 3/3 WD_UNRECOVERABLE | 2.53-2.61 | 2.6/13.3/24.0 (scan, ep, ep) | unrec=1 first seen 35.1-36.7 s | (see log) |
r119d_test reference (followup W1/W2, 0x40169C): ON 38.3 s / never; OFF 2.55 s / ~36 s. So on r120 the ON case
improved from 38.3 s to 21.3 s (= the abs limit from the stall: the abs-by-sweep change works - no hand-off restart)
but NOT to <= 3.5 s, and no escalation within 60 s.
Mechanism (WDLIVE + RTL, rtl/modules/canary/scrubber_canary.vhd S_REQ/S_GNT, canary_op_timeout 20 ms): with the
par-calc channel holding the grant, the canary's request is never granted; every 20 ms the operation times out
(op_fail -> back_off -> S_REQ), i.e. the request is DROPPED for a few cycles and raised again. The Rev. 1.20 `inj`
timer is cleared by `wd_inj = '0'` (it requires CONTINUOUS request/grant), so it restarts every 20 ms and never
reaches 2.68 s; the scan timer is CLEARED (not paused) by every request; ep is cleared by wd_inj too. Only abs is
left: 21.3 s. 166 of 186 WDLIVE polls show inj_req, 2 show `none` (the gaps), 18 episode (after the soft reset).
The bench 16 (b) held the request continuously, so it could not see this. Escalation: no completed sweep between
the fires (sweeps field constant), so the count is not forgiven any more; the 4th expiry falls after 60 s
(abs 21.5 s after each reset when the canary request returns) - checked with a 100 s window in S5_08.
Suggested RTL follow-up (not done here): let `inj` ACCUMULATE while wd_inj = 1 and clear it only on a completed
sweep (scan_wrap) / soft reset, instead of on every drop of the request; or pause rather than clear the scan
timer under wd_inj. A JTAG inject (~70 ms) or a canary op (< 1 ms after grant) is followed by sweeps, so neither
would accumulate to 2.68 s on a healthy scan.

**Step 5 (c) result (00:49-01:05): PASS - escalation now flags every stalling row (canary OFF, 100 s window).**
| bit (r120_test stall type) | fires (s) | unrec=1 first seen | verdict | sham / ctrl |
|---|---|---|---|---|
| 0x40129C w44 b30 (scan driver) | 2.5/5.2/7.9 | 11.1 s | WD_UNRECOVERABLE, SF pin seen | WD_QUIET / WD_QUIET |
| 0x40131E w60 b6 (episode-held) | 10.6/21.3/32.1 | 44.8 s | WD_UNRECOVERABLE, SF pin seen | WD_QUIET / WD_QUIET |
| 0x401823 w85 b29 (episode-held) | 10.7/21.4/32.1 | 44.6 s | WD_UNRECOVERABLE, SF pin seen | WD_QUIET / WD_QUIET |
The record-run WD_FIRED_NOT_RECOVERED bits do not stall on this placement (S5_02), so these three r120 stall
bits of the same "fired, not back" class were used. Escalation comes at the 4th expiry, as designed. S5_07 canoff +
JTAG attach: 0 differing bits.

**S4_04 / S4_05 (01:05-01:16): PASS.** Canary ON for 600 s (task brief: 10 min): 602 passes, misses 0, fail 0,
pin_sf 0, wd_fires 0, unrec 0, sf 0 in all 61 samples, raw_d = can_raw_d = 1806. S4_05 canoff + JTAG attach 0 bits.

**Fix 1 verdict (so far):** the abs-by-sweep change and the 15-sweep forgiveness work on silicon: r118_hold's
fire moved from ~21.5 s to 2.78 s, an ON-case stall gets its first fire at 21.3 s instead of 38.3 s, and every
canary-OFF stall escalates. The 2.68 s `inj` timer does NOT close the canary blind spot: the canary drops and
re-raises its request on its 20 ms op timeout, and every drop clears `inj`. The suggested RTL follow-up above
(accumulate `inj` while wd_inj = 1, clear it only on scan_wrap / soft reset; or pause, rather than clear, the scan
timer) goes to Rev. 1.20b in a separate worktree. rtl/ was not touched here. S5_08 (canary ON, 100 s) checks
whether the ON case escalates eventually.

**S5_08 (04:40-04:46, canary ON, 0x401820 w82 b9, 100 s window, n=1): WD_UNRECOVERABLE.** Fires at 21.3/32.0/53.5 s
(the same as S5_04), unrec=1 first seen at 66.1 s (the 4th expiry), sham/ctrl WD_QUIET; S5_09 JTAG attach 0 bits.
So with the canary ON the scrubber now does escalate on its own (it never did on r119d), but only after
~66 s, not within the 20 s the plan asked for. Fix 1 ON criterion stays FAIL; the cause is the inj-timer hole above.

**Step 6 result (04:45-04:53, load 1.7-2.3): PASS - fix 2 (CTRL b18 test limit) confirmed on silicon.**
| arm (CTRL base) | sf | t_sf (ms, ub) | corrected / untouched / wrong | pin / pend61 | after ack | verdict |
|---|---|---|---|---|---|---|
| ctrl 80 (0x40001) | 0 | - | 80 / 0 / 0 | 0 / 0 | clean | PASS |
| sham 80 (0x40001) | 0 | - | 80 / 0 / 0 | 0 / 0 | clean | PASS |
| below 8 in 8 columns (0x40001) | 0 | - | 8 / 0 / 0 | 0 / 0 | clean | PASS |
| above 80 x3 (0x40001) | **1, 1, 1** | 3, 3, 3 | 26/54/0, 29/51/0, 29/51/0 | **1 / 1** each | all 80 clean, sf/pin 0, pending cleared | PASS x3 |
| above64 80 (0x1, limit 64) | 0 | - | 80 / 0 / 0 | 0 / 0 | clean | PASS |
sf_src = hs only, sf_under_hold 0, 0 wrong writes in 488 planted frames. H0 baseline and H2 attach: 0 bits.
First silicon measurement of the hit-storm flag -> SELF_FAULT pin -> IRQ 61 -> ack path.
Open item (inhibit check): SCRUB_DIAG STATUS[22:17] reads 0x00 in every arm with CTRL b18 set, and 0x12 with b18 = 0
(above64, and r119d). The b18 write seems to change what this read shows (a read-mux/select overlap?), so the
"diag frozen while sf = 1" inhibit check compares two constant values here and is NOT conclusive. What still points
to an inhibit: 51-54 frames stayed untouched while the scan was moving (987 k frames/s). The AXI read map for b18
should be checked offline.

**Step 7 result (04:53-05:22, load 3-21: another job was busy on the PC, but 0 VOID rows): PASS.**
100/100 trials in 10 blocks (pins_sup, PINS_ARMS 6211, canary ON through the trials):
| arm | n | verdicts | pin alarms |
|---|---|---|---|
| essential | 60 | 51 ALIVE_HEALED, 3 DEAD, 6 BLIND | all 9 fatals caught by a pin (HB 5, SF 4), first pin 187-1996 ms |
| control (non-ess bit of a used frame) | 20 | 20 ALIVE_HEALED | 0 |
| sham | 10 | 10 SHAM_OK | 0 |
| ctrl | 10 | 10 CTRL_OK | 0 |
0 false alarms (AXI, pins or canary) in 40 non-essential/sham/ctrl trials; 0 VOID; no row with >= 4 WD fires; every
post-fatal JTAG baseline (9) and the final attach readback: 0 differing bits. SELF_FAULT sources at the end: canary
6, hit storm 1 (trial 91, 0x401686 w77 b29: a real self-upset loop flagged at the production limit 64, SF pin at
223 ms), none 2 (HB only). Note: the DEAD rows show the canary request pending behind the stall (holds=inj_req,
wd=0 within the ~9.6 s observation). This is the step-5 inj-timer hole again; the pins caught every one.

## End state (05:23)
Board on r120_test (reprogrammed for S7), fabric canary OFF (S7_canoff), CTRL b18 = 0, JTAG attach 0 differing bits
(S7_rb_final), no xsdb/hw_server left, /tmp/board.lock removed. rtl/ untouched. No STOP condition was hit
(no regression vs r119d, no spurious fire at idle / in list A / canary idle, no canary false alarm, 0 JTAG residue,
0 MISCORRECTED). Overall: fix 2 confirmed; fix 1 partially confirmed: abs-by-sweep, 15-sweep forgiveness and
escalation all work, but the 2.68 s inj bound is defeated by the canary's 20 ms op-timeout drop/re-raise, so a
canary-ON 0x40169C-type stall still takes 21.3 s to the first fire and ~66 s to escalate. Rev. 1.20b follow-up.
