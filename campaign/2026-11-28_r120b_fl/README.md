# Rev. 1.20b first light on silicon (Zybo Z7-10), 2026-11-28

Worktree `/home/jvra/Unipi/fpgaMaster-r120b`, branch `fix/r120b` (start HEAD 2465481); builds
`builds/r120b_test_6f4c7b6+dirty` (sha ec98618b), `builds/r120b_prod_6d55815+dirty`; plan
`campaign/2026-11-28_rev120b/README.md` section 5. Harness = r120_fl (`fl.sh`, `canoff.tcl`, `ctrl18.tcl`,
`wd_test_live.tcl` copied unchanged, HOUT = this dir). PLAIN planting; guard refuses columns 19-24; lock
/tmp/board.lock = `claude-r120b-firstlight` (HLOCK_OWNER) for the session, start 05:43. Canary only via
RUN_CANARY. CTRL b18 = 0 throughout (no hit-storm step in this brief). The r120b builds do NOT contain the
golden-parity bank fix of `../fpgaMaster-bank` (6e420c0): step 5 probes the defective (8-bank) hardware.
STOP: regression vs r120, spurious WD fire at idle / list A / canary idle, canary false alarm, any JTAG residue
(a bit left flipped), MISCORRECTED.

Lists (`mklists.sh`, same generators/seeds as r120_fl; `mklists.out`, `lists/SHA256SUMS`):
`campaign_vectors_r120b_test.tcl` (204 rows, body 75448464, bit ec98618b / msk e61b758c),
`campaign_vectors_r120b_prod.tcl` (204 rows), `selfupset_targets_r120b_test.out` (4709 lines, ebd alignment
99.27 % at +101), `canary_pick.log` (#1 **0x401B01 w12 b15** CFG-INT col 54; spares 0x001581 w51 b15,
0x001B81 w48 b15, 0x401710 w0 b15), `canary_cand_r120b_test.tcl` (10 x #1 + 10 x 0x001581 w51 b15),
`wd_candidates_r120b_test.txt` (wd_targets --n 320), `bank_pick_r120b_test.out` (step 5, `bank_pick.py`).
Re-checked on r120b_test (`selfupset_ebd.py --query`): the VLV_COLEND positions and r118_hold's 0x401A85 w22 b5 are
value 0 / non-essential / unmasked (valid unchanged). The r120_test stall bits are placement-specific: 0x401820 w82
b9 is NON-essential on r120b_test (value 0) -> re-screen required (step 4 b0).

## Step 1 - sanity, r120b_test, canary OFF (criteria written before running)
S0: bitstream/r120b_{test,prod}.bit = archive bit; list headers name that bit + msk; `gen_vectors.py --verify` OK;
maps ok. S1_01 vl_validate 0 BAD. S1_02 JTAG baseline 0 differing bits. S1_03 pins_idle 120 s: 0 pin alarms,
wd_fires 0, unrec 0. S1_04 r117_idle 30 attach IDLE_QUIET (pc_moves > 0). S1_05 pe_boot2 30 30 30: fires 0,
unrec 0, PIN_SF 0. S1_06 ctrl18: CTRL 0x40001 reads back, sf 0, scan alive; back to 0x1.

## Step 2 - list A (criteria written before running)
S2_01 r120b_test list A canary OFF: injected rows all PASS (172/172, incl. a neg_masked row that lands and is
corrected exactly), SHAM_OK 16, CTRL_OK 8, REFUSED 4, NOTLANDED >= 3 of 4 neg_masked, 0 VOID, 0 FAIL, wd=0 drops=0
skip=0 in every row. S2_02 JTAG attach 0 bits. S2_03 r120b_prod list A: same counts, injector readback exact=1 per
row, wd=0. Reference r120_test / r120_prod: 172/172 (173/173 counting the landed neg_masked row).

## Step 3 - canary (criteria written before running)
S3_01 canary candidates 20/20 PASS, 0 VOID -> CAN = 0x401B01 12 15 (spare 0x001581 51 15 if #1 fails).
S3_02 `can_idle.tcl 600 CAN fresh`: passes 600 +-10 %, misses 0, canary_fail 0, SELF_FAULT 0 (pin and sf),
**wd_fires 0**, unrec 0, raw_d = can_raw_d. S3_03 canoff + JTAG attach 0 bits.

## Step 4 - watchdog, THE KEY TEST (criteria written before running)
(a) S4_01 `r118_hold.tcl 40 60` (stuck AXI injector request, 0x401A85 w22 b5 under HOLD): A = exactly ONE fire,
first fire_ms_ub ~2.7 s (<= 3.5 s; inj bound), request revoked, scan back, unrec 0, no relearn -> HOLD_OK;
B PAUSE_OK, C FREEZE_OK (0 fires).
(b0) S4_02 screen of the 320 `wd_targets` candidates of r120b_test (`wd_screen.tcl 10`, WDS_WIN 8000, canary OFF,
two halves of 160, as r120_fl s5s.sh). Protocol bit (rule fixed now, same as r120_fl): the first STALL row with
the canary-blind signature = par-calc channel granted, frames flat (live0 pc=1/1 sel=0 grant=001, holds_end
episode or repeated scan fires); the 3 further bits = first stall of the scan-driver type, and the first two of
the episode-held type (holds0 = episode); if a type is absent, the next distinct stall bits in screen order.
Screen rows are a search, not a record.
(b) S4_03 canary ON (RUN_CANARY = CAN) / S4_04 canary OFF: `wd_test_live.tcl 3 100000 <protocol bit>` (n = 3 each,
100 s window; each target also gets a sham and a ctrl row per rep). **PASS = in BOTH ON and OFF, every inj row:
first fire <= 3.5 s after the stall (host ub) AND WD_UNRECOVERABLE (unrec_end 1, SELF_FAULT pin seen).**
Escalation time is reported (expected ON ~11-15 s, OFF ~36 s; plan target 20 s ON / 40 s OFF). FAIL = ON first
fire > 3.5 s, or any WD_FIRED_NOT_RECOVERED / unrec_end 0. sham/ctrl: WD_QUIET (0 fires).
Reference r120_test: ON first fire 21.3 s, unrec ~66 s (FAIL); OFF 2.6 s / ~36 s.
(c) S4_05 the 3 other stall bits, canary ON, `wd_test_live.tcl 2 100000 <3 bits>`: PASS = every stalling inj row
WD_UNRECOVERABLE (unrec_end 1, SF pin) within 100 s; scan-driver type first fire <= 3.5 s also with the canary ON.
sham/ctrl WD_QUIET. S4_06 canoff + JTAG attach 0 bits.

## Step 5 - BANK PROBE (criteria written before running)
Suspicion (`../fpgaMaster-bank/BANK.md`, 6e420c0): Vivado sizes col/5 as 3 bits -> bank = (col/5) mod 8, so the
golden-parity slot of bottom column c+40 (c = 0..15) is shared with column c. BANK.md predicts on xc7z010: slots
end up holding P(c+40) (written last) -> correction of columns 40-55 is RIGHT; bottom columns 0-15 are phantom.
Inventory on r120b_test (`bank_pick.py`, bottom half, row 0): **columns 0-15 = phantom: 0 essential, 0 unmasked,
0 nonzero bits in every frame** -> no configuration content can be planted there (it is not a guard refusal: the
guard refuses only invalid minors / columns 19-24 / word 50); columns 40-55: 14-36 frames with essential bits each.
Targets (`lists/bank_pick_r120b_test.out`, seed 20261128): 48 singles = 3 frames with essential content per column
40..55 (2 even + 1 odd minor = both subgroups), one bit each: value 0, non-essential, unmasked, word != 50; banks
(col/5) mod 8 = 0 (40-44), 1 (45-49), 2 (50-54), 3 (55) = the banks of columns 0-19. Pairs: 8 of the 32 `P` lines
(c = 0 sg0, 2 sg1, 5 sg0, 7 sg1, 10 sg0, 12 sg1, 13 sg0, 15 sg1): a bit in phantom column c (masked) + a bit in a
content frame of column c+40, same subgroup and half, planted as ONE event.
S5_01 singles: `fl.sh ev` (rb_event_cycle full full, PLAIN): vl_event per event (pre-image injector readback,
plant, release, 6 s watch, injector restore check), then a whole-device JTAG readback of the block.
PASS = 48/48 CORRECTED, nexact = nframes in 48/48, wd_d 0, rb_compare rc 0 (0 differing bits under .msk).
ANY wrong write (MISCORRECTED / FAILED / JTAG bits outside the planted ones) = finding + STOP.
S5_02 pairs: same harness. Expected: the phantom bit does not land (BANK.md: writes there do not take), the c+40
bit is corrected exactly, frames exact (both), JTAG 0 bits. Reported per pair: verdict, nlanded / nframes,
nexact. A wrong write in the c+40 frame = aliasing harm on silicon (STOP + evidence).
S5_03 full JTAG readback after the block is part of each `ev` (rc 0 required).

## Step 6 - short three-arm self-upset block, canary ON (criteria written before running)
`s6.sh` = r120_fl s7.sh with r120b names: pins_sup PINS_ARMS 6211, N 100 (60 essential / 20 control / 10 sham /
10 ctrl), window 6 s, seed 20261128, `selfupset_targets_r120b_test.out`, canary ON (CAN, R119_CANARY_HW=1).
PASS: 0 pin / AXI alarms in sham / ctrl / control (no false alarm, no canary false alarm), every fatal caught by a
pin, no row with >= 4 WD fires without unrec, VOID <= 5 %, every post-fatal JTAG baseline and the final attach
readback 0 bits. New on r120b: DEAD rows with the canary pending behind a stall should now show a WD fire
(<= ~3.7 s) inside the 6 s window (informative, not a pass criterion).

## Results

**Step 1 result (05:47-05:54, load 3-6): PASS.** S0 OK (r120b_test ec98618b / msk e61b758c, r120b_prod f5d07fd2 /
msk bcf895f0, list checksums OK, maps ok). S1_01 vl_validate 26 checks 0 BAD. S1_02 JTAG baseline 0 differing
bits (rc 0). S1_03 pins_idle 120 s: pin_alarms 0, sf_pin 0, TTC 145.7-147.3/s, wd_fires 0, unrec 0, raw_d 0
(PINS_IDLE_OK). S1_04 r117_idle 30 attach: pc_moves 30, changes 0, IDLE_QUIET. S1_05 boot 3 x 30 s CTRL=0: fires 0,
unrec 0, PIN_SF 0, scan/canary fine after enable. S1_06 CTRL 0x40001 reads back, capf_diff 0, sf 0, back to 0x1.

**Step 2 result (05:54-06:10, load 1.4-6): PASS, identical to r120.**
| run | injected PASS | sham | ctrl | neg_refuse | neg_masked | VOID / FAIL | wd / drops | evidence |
|---|---|---|---|---|---|---|---|---|
| S2_01 r120b_test | 172/172 (single 102, colend 30, w50ecc 30, w50hclk 10) | 16/16 | 8/8 | 4/4 REFUSED | 3/4 NOTLANDED | 0 / 0 | 0 in every row; final wd=0 drops=0 skip=0 | exact=1 in 173/173; S2_02 JTAG attach 0 bits |
| S2_03 r120b_prod | 172/172 (same split) | 16/16 | 8/8 | 4/4 | 3/4 | 0 / 0 | 0; final wd=0 | injector readback exact=1 in 173/173 |
The 4th neg_masked row is again 149 `0x40119F w39 0x00080000` (landed, corrected exactly) - the known list caveat.

**Step 3 result (06:10-06:22): PASS.** S3_01 20/20 PASS (0x401B01 w12 b15 10/10, 0x001581 w51 b15 10/10) -> CAN =
0x401B01 12 15. S3_02 canary ON 600 s: passes 602, misses 0, fail 0, alarms 0, pin_sf 0, **wd_fires 0** (the
accumulating inj timer does not fire on the canary's own requests), unrec 0, sf 0, raw_d = can_raw_d = 1806.
S3_03 canoff + JTAG attach 0 bits.

**Step 4 (a) result (06:22-06:25): PASS.** S4_01 A (stuck AXI request, 0x401A85 w22 b5 under HOLD): request raised
with the scan parked (inj_req+inj_grant) -> exactly ONE fire at <= 2794 ms (host ub), inj_REVOKED, scan back at
the same poll, unrec 0, no second fire in 40 s; upset still detected after the fire (no relearn), corrected exactly
after the HOLD release (clean <= 166 ms) -> HOLD_OK. B scan_pause 60 s: 0 new fires, PAUSE_OK. C TEST_FREEZE 60 s:
0 new fires, FREEZE_OK.

**Step 4 (b0) screen result (06:25-06:33):** 320 candidates: 303 ALIVE, 9 BLIND (search only), 8 STALL rows =
8 distinct bits (`lists/wd_stall_bits_r120b_test.txt`). Types (WDLIVE decode of the first stalled poll, canary OFF):
* **arbiter stuck, par-calc request pending and never granted, frames flat** (live0 0x00096480: pc=1/0, arb=ARB,
  grant=000, scan=2): **0x40141E w64 b5** - fires 2.69/5.31/8.04 s, not back.
* episode-held from the start (holds0 = episode, live0 0xb8..): 0x40141E w65 b6, 0x400D9F w38 b1, 0x40141F w66 b28 -
  no fire in 8 s (< 10.7 s episode limit, as expected canary OFF).
* transient (one fire, scan back): 0x40159C w55 b13, 0x40159D w55 b11 (live0 0x00122400, arb IDLE sel=2);
  0x401423 w65 b25 (arbiter one-hot 111, then the INJECTOR channel holds the grant with no injector active: inj
  bound fired at <= 4.33 s, back).
* 0x400DA0 w39 b26: host scan counter 0 but `sweeps` advancing, live word normal -> an observability upset of the
  scan counter, not a stall (no fire is correct).
**The exact r120 type (par-calc channel GRANTED, pc=1/1 grant=001, frames flat) does not occur on this placement.**
Protocol bit (fallback, fixed now before running): the stall in which the canary's request is refused while
the scan is frozen = **0x40141E w64 b5** (under the Rev. 1.20 timers every canary request would clear the scan
timer, so this is the same canary-blind class; on r120b a pending, ungranted request must not affect it).
Further 3 bits for (c), canary ON, n = 2: the three episode-held bits 0x40141E w65 b6, 0x400D9F w38 b1, 0x40141F
w66 b28 (the transient bits recover by the soft reset and cannot show escalation). Expected with the canary ON:
the canary's ungranted requests accumulate `inj` -> first fire <= ~3.7 s (not the 10.7 s episode limit), unrec at
the 4th expiry. Criteria for (b) and (c) unchanged (PASS = first fire <= 3.5 s in (b) ON and OFF + WD_UNRECOVERABLE
with the SF pin; (c) WD_UNRECOVERABLE in every stalling row; sham/ctrl WD_QUIET).

**S4_03 (06:34-06:43, canary ON, 0x40141E w64 b5, n=3, 100 s): PASS.** 3/3 WD_UNRECOVERABLE: first fire 2.51-2.55 s
(fires 2.55/5.22/7.95, 2.51/5.24/7.96, 2.51/5.25/7.97 s), unrec=1 first seen 10.57-10.58 s (4th expiry), SELF_FAULT
pin seen 3/3; WDLIVE shows the canary's request pending and never granted (holds=inj_req, pc=1/0, arb=ARB,
grant=000) - it no longer resets the scan timer. sham WD_QUIET, ctrl WD_QUIET.

**S4_04 (06:43-06:52, canary OFF, same bit, n=3, 100 s): PASS.** 3/3 WD_UNRECOVERABLE: fires 2.54/5.19/7.91,
2.61/5.24/7.97, 2.61/5.25/7.98 s; unrec=1 first seen 12.06-12.13 s (host poll ~2 s grid); SF pin seen 3/3;
sham / ctrl WD_QUIET, sf_pin_seen 0.
**Step 4 (b) verdict: PASS - the Rev. 1.20b watchdog fix is confirmed on silicon for the canary-blind class:**
with the canary ON the first fire comes at 2.5 s (r120: 21.3 s) and escalation at 10.6 s (r120: ~66 s); ON and OFF
now behave the same. Caveat: on r120b_test the stall is of the "arbiter stuck, request pending, nobody granted"
form; the exact r120 form (par-calc channel holding the grant) does not occur on this placement (screen).

**Step 4 (c) result (06:52-07:14, canary ON, n=2, 100 s): PASS.**
| bit (episode-held type) | fires (s) rep 1 / rep 2 | unrec=1 first seen | verdict | SF pin | sham / ctrl |
|---|---|---|---|---|---|
| 0x40141E w65 b6 | 10.58/21.38/32.07, 10.62/21.34/32.10 | 44.6, 44.7 s | WD_UNRECOVERABLE x2 | 2/2 | WD_QUIET / WD_QUIET |
| 0x400D9F w38 b1 | 10.59/21.39/32.09, 10.59/21.39/32.09 | 44.6, 43.1 s | WD_UNRECOVERABLE x2 | 2/2 | WD_QUIET / WD_QUIET |
| 0x40141F w66 b28 | 10.58/21.38/32.05, 10.67/21.32/32.13 | 44.6, 43.2 s | WD_UNRECOVERABLE x2 | 2/2 | WD_QUIET / WD_QUIET |
My pre-run expectation (first fire <= ~3.7 s via `inj`) was wrong for this type: WDLIVE shows inj=0/0 throughout -
the canary does not raise its request while the algorithm holds an episode, so `inj` does not run and the episode
timer fires at its own limit (10.7 s), as canary OFF on r120. The pass criterion (escalation within 100 s) holds.
S4_06 canoff + JTAG attach: 0 differing bits.

**Step 5 result - BANK PROBE (07:14-07:23): PASS, no wrong write; consistent with BANK.md (aliasing latent).**
* S5_01 singles (bottom columns 40-55, 3 content frames per column, banks (col/5) mod 8 = 0..3 = the banks of
  columns 0-19, both subgroups): **48/48 CORRECTED**, planted yes / nlanded 1/1, clean 1, **nexact = nframes in
  48/48** (injector readback), wd_d 0, drops 0, sf 0, veto 0 in every event. Per column 3/3 for each of
  40..55. Whole-device JTAG readback after the block (rb_event_cycle full full): **0 differing bits in 0 frames**,
  rc 0. Corrected k/n = 48/48, frames exact 48/48, wrong writes 0.
* S5_02 pairs (phantom column c + content column c+40, same subgroup and half, one event; c = 0, 2, 5, 7, 10, 12,
  13, 15): bottom columns 0-15 hold no configuration content (inventory: 0 essential / 0 unmasked / 0 nonzero bits
  in all 552 frames), so none can be planted in the sense asked; the guard did NOT refuse them (refusal is only
  for invalid minors, columns 19-24, word 50) - the write simply does not take: **8/8 planted partial, nlanded
  1/2 (the phantom bit never landed)**, the c+40 upset detected and corrected, **nexact 2/2 in 8/8** (both
  frames equal their pre-images by injector readback, incl. the phantom frame), wd_d 0; JTAG 0 differing bits
  (the phantom frames are 100 % masked, so for them the injector readback is the evidence). Verdict string
  NOTLANDED = the harness's name for a partial plant.
* Reading: on xc7z010 the shared slots hold columns 40-55's parity (written last at golden init) and the partner
  columns cannot be upset, so no silicon-visible miscorrection follows from the 8-bank aliasing - as BANK.md
  predicts. The probe cannot exercise the harmful direction (golden parity of a real column c corrupting c+40)
  on this part; the RTL fix (fpgaMaster-bank 6e420c0) remains needed for correctness/portability.

**Step 6 result (07:23-07:46, load 0.5-0.8): PASS.** 100/100 trials in 3 blocks (pins_sup, PINS_ARMS 6211, canary
ON through the trials):
| arm | n | verdicts | pin alarms |
|---|---|---|---|
| essential | 60 | 58 ALIVE_HEALED, 2 BLIND | both fatals caught by a pin: #39 0x401309 w40 b29 SF at 1682 ms (sf_src = canary); #57 0x401914 w29 b6 HB at 198 ms |
| control (non-ess bit of a used frame) | 20 | 20 ALIVE_HEALED | 0 |
| sham | 10 | 10 SHAM_OK | 0 |
| ctrl | 10 | 10 CTRL_OK | 0 |
0 false alarms (AXI, pins or canary) in 40 control/sham/ctrl trials; 0 VOID; 0 WD fires in any row (no DEAD row
occurred, so the "canary pending behind a stall" situation did not arise here); post-fatal JTAG baselines (2) and
the final attach readback after canoff: 0 differing bits.

## End state (07:46)
Board on r120b_test (reprogrammed in step 6), fabric canary OFF (S6_canoff: e0), CTRL b18 = 0, JTAG attach 0
differing bits (S6_rb_final), no xsdb/hw_server left, /tmp/board.lock removed. rtl/ untouched. No STOP condition
was hit (no regression vs r120, no spurious fire at idle / list A / canary idle, no canary false alarm, 0 JTAG
residue, 0 MISCORRECTED, 0 wrong writes).
**Overall:** Rev. 1.20b watchdog fix confirmed on silicon - a canary-ON scan stall now fires at 2.5 s and escalates
at 10.6 s, identical to canary OFF (r120: 21.3 s / ~66 s); stuck AXI request still one fire at 2.8 s; no false
fire in 10 min canary idle, list A x2, sham/ctrl. Caveat: the exact r120 stall form (par-calc holding the grant)
does not occur on r120b_test; the confirmed stall is the arbiter-stuck/request-pending form of the same class.
Bank probe: 48/48 + 8/8 exact, no wrong write; the 8-bank aliasing is latent on xc7z010 (partner columns 0-15 are
phantom), so the probe cannot show harm here - the RTL fix is still needed. If the bank fix is merged, the r120b
builds must be rebuilt and this first light repeated on them.
