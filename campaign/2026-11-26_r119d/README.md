# Rev. 1.19d - closing the gaps + launch of the record run (2026-11-26)

Worktree fpgaMaster-int, branch integ/rev1.17 (start 0ae5116). Appended as it runs; every pass criterion is
written BEFORE its run; host load (`uptime`) with each block. Start of session 09:41: load 7.7 / 5.6 / 5.1.
Inputs: `campaign/2026-11-25_rev119/README.md` (1.19d, open list 1-5 at its end), CANARY_NOTES 3/6,
`campaign/2026-11-25_pins/`, `campaign/2026-11-24_r117d_run/` (driver structure reused).

## Stage 1 - harness (no board)
### 1.1 canary-aware accounting - choice
Choice: the canary keeps RUNNING through self-upset / pins trials (`::VL(canary_hw) 1`, the point is to measure
it) and the verdict layer subtracts its activity EXACTLY. Not chosen: pausing it around the injection + verdict
window (would hide the canary from exactly the trials that measure it). Record injections (list A / B, events)
keep the default `canary_hw 0` (vl_pre suspends it, vl_close resumes it), as yesterday.
Why the 1.19d subtraction (e0ee75e) still leaked: `raw_now` and `canary raw` are two JTAG register reads (3
accesses each, ms apart); a canary cycle (3 events of its frame within ~3 ms, once a second) that falls BETWEEN
them is counted in one counter and not the other -> `d(raw) - d(canary raw) = +-1..3` on a clean device ->
clean=0 (6 ALIVE_UNHEALED), raw_d=3 (1 CTRL_FP). Also `vl_sup_trial` (sup_block / selfupset_sup) had no
subtraction at all.
Fix (`vivado/lib.tcl`): `raw_snap` = consistent pair {raw canraw ok}: canary raw read before and after raw_now
must be equal (seqlock: any canary-frame event between the reads changes it -> re-read, <= 6 times; ok=0 ->
trial VOID `raw_snap_torn`); `raw_excl s0 s1` = non-canary raw events in between - exact, both counters count
the same events (1821 = 1821 in 600 s on silicon). Active whenever the canary is wanted in the session
(`::CANARY_ON`), so also around suspended canaries. Used by raw_static (vl_pre quiet0, vl_close clean),
vl_single/vl_trial raw_d, vl_event raw_d, vl_sup_trial raw_d (new), pins_sup raw_d. `healed` = readframe diff
of the trial frame (unchanged; readframe suspends the canary). dirty_count left as is (used under HOLD, where
the canary never plants).
### 1.2 logging
* `canary_brief` (pages 0 + 3): `e<en>v<valid>p<planted>f<canary_fail>c<cause_miss><cause_dead>/m<consec
  misses>/<last verdict>=<code>/n<passes>/t<misses total>/r<raw>`; `sf_source`: hs (CAPFLAGS b3 hit storm) /
  wdu (b14 wd_unrecoverable) / can (canary page 0 b4).
* VLS rows (sup_block / selfupset_sup / pins_sup): new trailing columns `can`, `sf_src` (end of observation).
* PSUP rows (pins_sup): trailing `sf_src` + `can_sf` (read when the SF pin is FIRST seen), `sf_src_end`,
  `can_end`, `raw_d`. Attribution only - the pin decision still reads only the pins.
* campaign_v3: canary brief at start and end, raw_snap retries.
### 1.3 self-test (mock: `vl_mock.tcl` now models the canary: CTRL b15/b16/b17, pages 0-3, 3 events of its
frame per 1 s cycle counted in both counters, knobs can_phase / can_miss)
* `tclsh vl_selftest.tcl`: **52 checks, 0 BAD**. Failing input for the old logic:
  `1.19d raw_static, clean device, phases 0..250 -> NOT_CLEAN, failing phases (ms enable->plant):
  {0 1 2 3 105 106 107 108 109}` (the race); the new raw_static: clean at all 251 phases (19 seqlock retries);
  negative control: a REAL dirty frame with the canary running -> NOT_CLEAN at every phase (the subtraction
  hides nothing); vl_sup_trial ctrl x31 phases CTRL_OK, inj x31 ALIVE_HEALED with canary_hw 1; MISS_BUSY x2 ->
  `e1v1p0f1c10/m2/MISS_BUSY=12/n0/t2/r6`, sf_source `can`.
* `tclsh pins_selftest.tcl`: **33 tests, 0 failed** (new: ctrl/sham/inj x21 phases each with the canary ON:
  no verdict / pin change; canary MISS_BUSY -> SF pin, `sf_src=can`, can_sf `MISS_BUSY=12`).
* dry run `campaign_v3.tcl` on list A r119d_test with R119_CANARY_HW 0 / 1 / no canary: identical tallies
  (sham 16/16, ctrl 8/8, neg_refuse 4/4; the 36 "not as expected" rows are the mock's own limits, same 36
  without a canary), raw_snap retries 0.

## Stage 2 - prod timing (no RTL change)
Criterion (before): worst 10 setup paths of `builds/r119d_prod_a607a84+dirty/r119d_prod_routed.dcp`; act only if
they are in Rev. 1.19 logic and one safe register / directive gives >= +0.2 ns. Result (`T2_01_prod_worst10.txt`,
`_detail.rpt`): **all 10 are the core's own Rev. 1.18 path** `scrubber/attr_r_reg[2] -> masked_hit ->
syndr_handler/rc_abort_cnt_reg[0..3]/CE` (+0.055, +0.055, +0.159, +0.159) and `-> syndr_handler/sm_last_{a,b,c}`
(+0.276..+0.404); 11 logic levels (CARRY4 + 9 LUT), route 74 % of 9.57 ns. None in the canary, its injector mux or
the readback compare; it is the same structure that gave +0.516 on r119_prod (1.19c): placement variance. Evaluation
only (`T2_02_physopt_eval.txt`): post-route `phys_opt_design -directive AggressiveExplore` on a copy: **+0.055 ->
+0.055 ns, no gain**. Decision: **keep r119d_prod as built; timing is met with +0.055 ns WNS (55 ps) on the 10 ns
clock, the margin is thin and placement-dependent**; a re-seeded / re-placed prod is the remedy if a prod record
with more margin is wanted (not done: the rule allows a change only for Rev. 1.19 paths). No rebuild, no list-A
rerun needed.

## Stage 3 - board checks on r119d_test: criteria (written 09:58, before any board run today)
Build `builds/r119d_test_458d49d+dirty` (bit 9cde1411 = bitstream/r119d_test.bit, maps ok); lists from that archive
(`lists/campaign_vectors_r119d_test.tcl` body 7122ae81, `lists/selfupset_targets_r119d_test.out`, both bit_sha256
9cde1411). Fabric canary target 0x401B01 w48 b15 (yesterday's choice, 20/20). PLAIN planting; guard on; `uptime`
with each block; > 5 % VOID = block invalid (repeat once at lower load). Host load at the start: ~20 (other jobs).
1. Sanity. `vl_validate` (VLV_COLEND re-checked on THIS placement: 0x001AA3 w31 b1 is value 1 / essential on
   r119d_test -> replaced by w31 b16 = value 0, non-essential, unmasked; the other six positions OK): 0 BAD,
   negatives negative. JTAG baseline 0 differing bits. Canary ON idle 300 s (`can_idle.tcl`): passes 300 +- 10 %,
   misses 0, canary_fail 0, SELF_FAULT pin 0 and heartbeat alive at every check, raw difference = canary raw
   difference; JTAG after (attach, canary off) 0 bits.
2. List A, canary ON (R119_CANARY set), (a) default `canary_hw 0` (suspended around every record injection) and
   (b) `canary_hw 1` (canary runs through the injections; valid with the Stage-1 accounting): each 172/172
   injected PASS, sham 16/16, ctrl 8/8, neg_refuse 4/4, neg_masked 3/4 (row 149 as on every r119 build), 0 VOID,
   guard counters 0 (final word wd=0 drops=0 skip=0), canary end: canary_fail 0, misses total 0; JTAG after each
   (attach) 0 bits. Any row that differs from yesterday's canary-OFF r119_test list A (row-by-row) is a finding.
3. Blind class, discriminating half. Bits: every BLIND fatal with skip_active=1 and the heartbeat alive in
   yesterday's canary-ON pins block = only trial 75 (0x401490 w47 b4; the other BLIND/DEAD had the heartbeat stop)
   -> fewer than 3 -> re-screen: (i) the BLIND fatals of today's pins block (item 4, new seed) and (ii) 15 essential
   neighbours of trial 75's bit (w47 b0-3/5-7, w46 b3-5, w48 b4-6, 0x401491 / 0x40148E w47 b4), canary OFF,
   4 s window, `blind.tcl` (host canary after the window = blind confirmed). For each bit of the class (BLIND,
   skip_active=1, heartbeat alive): n >= 3 canary ON -> PASS = SELF_FAULT pin and canary_fail within 2.1 s + poll
   of the plant, canary page last verdict a MISS code (MISS_BUSY=12 expected; reported which), sf_src contains
   `can` and not hs / wdu; n >= 3 canary OFF -> PASS = no SELF_FAULT within 10 s while the host canary after the
   window confirms the scrubber blind. If canary OFF also alarms, the canary is not what catches it (said so).
4. Pins-only block, canary ON (`pins_sup.tcl`, R119_CANARY_HW 1, seed 20261126 = other bits than yesterday's
   20261125, N = 140 = 100 essential : 20 sham : 20 ctrl, window 6 s, fresh board per trial, JTAG after every
   block that ends on a fatal / pin alarm): coverage k/n of the real fatals (BLIND / DEAD / ALIVE_UNHEALED) with
   Clopper-Pearson 95 %, alarm source per fatal (HB / SF and sf_src), false pin alarms in non-fatal / sham / ctrl
   (want 0), harness-artefact ALIVE_UNHEALED / CTRL_FP (want 0 with the Stage-1 accounting). Compare r118e 6/7,
   r119d yesterday 5/5.
STOP: canary false alarm in normal operation, a bit left flipped (JTAG), regression vs r118e / r119d first light,
spurious watchdog fires -> stop, evidence, diagnose, report; no Stage 4.
Board budget 75 min; estimate 10 + 34 + 8 + 45 = ~97 min (two full list A runs at 15 min and 140 pins trials at
~19 s): the overrun is accepted and reported rather than cutting a required item.

(Correction: the criteria above were written at 09:52, the chain s3a started 09:53:42; "09:58" in the heading is wrong.)
**Harness mistake (10:06):** a dry test of the new driver.sh (fake steps in a temp dir) ran the driver's
`pkill -x xsdb; pkill -x hw_server` and killed `S3_05_stratA_can0` at row 20 (rc=143; rows 1-20 all as expected)
and the `S3_06` readback that followed (no .bin). Not a board result. S3_05 / S3_06 are re-run unchanged as
`S3_05b` / `S3_06b` after S3_07 / S3_08. Lesson recorded for the guide: never run driver.sh outside its run while
the board is in use (it kills JTAG tools by design).


## Stage 3 - results (written 12:15 by the resuming session; the 09:41 agent was cut off by the usage limit at 10:29)
- **List A, canary_hw 1 (S3_07)**: 173 PASS, 8 CTRL_OK, 16 SHAM_OK, 3 NOTLANDED (neg_masked), 4 REFUSED (guard); JTAG S3_08 0 bits.
  S3a.out shows `S3_07 rc=2` from `fl.sh: line 27: unexpected EOF` (fl.sh was being edited while the chain ran); the log
  itself is complete (204 rows). **List A, canary_hw 0 (S3_05b re-run)**: identical class counts; JTAG S3_06b 0 bits.
- **Pins block with canary ON (S3_09, s3b, 140 trials, load 4-8)**: essential 97 ALIVE_HEALED + 3 BLIND, ctrl 20/20 CTRL_OK,
  sham 20/20 SHAM_OK, 0 VOID, 0 false pin alarms, 0 harness ALIVE_UNHEALED. All 3 fatals caught by the pins (3/3,
  CP95 29-100 %): t51 0x40189A w46 b19 SF from the canary (MISS_BUSY=12) at 2.3 s; t86 0x40160E w17 b24 heartbeat at
  222 ms; t100 0x40148A w13 b19 SF from the hit-storm flag at 276 ms. JTAG after every BLIND block 0 bits.
- **Harness bug (blind.tcl):** the loop variable `BIT` (bit index) overwrote lib.tcl's global `BIT` (bitstream path), so
  board_up tried `fpga 19`; S3_10/11/12 failed before any trial (rc=1, 11:20). Renamed to `TBIT`; re-run as s3d.sh
  (S3_10b..S3_13b, 11:56-12:04). No board result was lost.
- **Re-screen (S3_10b, canary OFF, 15 neighbours of 0x401490 w47 b4)**: none blind (host canary captured 15/15).
- **Discriminating test (S3_11b ON 6 s / S3_12b OFF 10 s, n=3 each)**:
  - 0x401490 w47 b4 and 0x40189A w46 b19: canary ON -> SELF_FAULT from the canary (MISS_BUSY=12) at 1.74-1.87 s, 6/6;
    canary OFF -> no SELF_FAULT and no heartbeat loss in 10 s, 6/6, and the host canary confirms the scrubber is blind
    (not captured) 6/6. **The fabric canary is what catches this class** (6/6 vs 0/6).
  - 0x40148A w13 b19: canary ON -> SELF_FAULT from the hit-storm flag at 0.65-0.77 s (3/3), host canary not captured in
    2/3; canary OFF -> no alarm and the scrubber is NOT blind (host canary captured 3/3). So this bit is not a member of
    the blind class on its own; with the canary running it ends in a hit storm. Finding to explain (canary plants
    interacting with the upset), not a false alarm (an essential bit was upset).
- **Final JTAG (S3_13b)**: 0 differing bits. Stop rules: none hit. -> Stage 4 launched.
