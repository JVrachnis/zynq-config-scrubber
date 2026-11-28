# Rev. 1.20c first light on silicon (Zybo Z7-10), 2026-11-28

Worktree `/home/jvra/Unipi/fpgaMaster-r120c`, branch `fix/r120c` (start HEAD 0c45110); builds
`builds/r120c_{test,prod,s4g64}_6d986fe+dirty` (bit sha test 59fedbcf / msk 6ea6b772); plan
`campaign/2026-11-28_rev120c/README.md` section 6. Harness = r120b_fl (`fl.sh`, `canoff.tcl`, `ctrl18.tcl`,
`wd_test_live.tcl`, `bank_pick.py` copied unchanged, HOUT = this dir) + `hs120.tcl` from r120_fl (unchanged).
PLAIN planting; the guard refuses columns 19-24; lock /tmp/board.lock = `claude-r120c-firstlight` (HLOCK_OWNER)
for the session, start 12:15. Canary only via RUN_CANARY. CTRL b18 = 0 except inside the hit-storm step.
STOP: regression vs r120b, spurious WD fire at idle / list A / canary idle, canary false alarm, any JTAG residue
(a bit left flipped), MISCORRECTED / wrong write, any golden perr (initdrops) at idle.

Lists (`mklists.sh`, same generators/seeds as r120b_fl; `lists/SHA256SUMS`): `campaign_vectors_r120c_{test,prod,
s4g64}.tcl` (204 rows each; test body aa173e2f, header bit 59fedbcf / msk 6ea6b772), `selfupset_targets_r120c_test.out`
(4678 lines, ebd alignment 99.00 % at +101), `canary_pick.log` (#1 **0x401B81 w65 b15** EDGE col 55; spares
0x000C81 w51 b15 DSP-INT col 25, 0x000D01 w51 b15, 0x401B01 w83 b15), `canary_cand_r120c_test.tcl` (10 x #1 +
10 x 0x000C81 w51 b15), `wd_candidates_r120c_test.txt` (wd_targets --n 320), `bank_pick_r120c_test.out`
(`bank_singles.txt` 48 = 3 per bottom column 40..55; `bank_pairs.txt` = the same 8 (c, subgroup) choices as r120b:
c = 0 sg0, 2 sg1, 5 sg0, 7 sg1, 10 sg0, 12 sg1, 13 sg0, 15 sg1). Inventory on r120c_test: bottom columns 0-15 again
phantom (0 essential / 0 unmasked / 0 nonzero bits). Re-checked on r120c_test (`selfupset_ebd.py --query`): the
VLV_COLEND positions, the last-column events, r118_hold's 0x401A85 w22 b5 and both canary bits are value 0 /
non-essential / unmasked.

## Criteria (written before running; brief step numbers)
**Step 1 - sanity, r120c_test, canary OFF.** S0: bitstream = archive bit, list headers name bit + msk,
`gen_vectors.py --verify` OK, maps ok, `gpm_guard.log` PASS (48/48/96). S1_01 vl_validate 0 BAD. S1_02 JTAG
baseline 0 differing bits. S1_03 pins_idle 120 s: 0 pin alarms, wd_fires 0, unrec 0, raw_d 0, and (new, golden
store) **init=1 and drops=0 (golden perr / initdrops) in every 30 s line**. S1_04 r117_idle 30 attach IDLE_QUIET.
S1_05 boot 3 x 30 s: fires 0, unrec 0, PIN_SF 0. S1_06 CTRL 0x40001 reads back, sf 0, back to 0x1.
**Step 2 - list A.** S2_01 r120c_test canary OFF: 172/172 injected PASS, sham 16/16, ctrl 8/8, neg_refuse 4/4,
neg_masked >= 3/4 NOTLANDED, 0 VOID / 0 FAIL, wd=0 drops=0 skip=0 in every row. S2_02 JTAG attach 0 bits. S2_03
r120c_prod: same counts, injector readback exact=1 per row, wd=0.
**Step 3 - last column 5 x 7** (r120_fl events: 0x401B88 w24 b6; pair 0x401A84+0x401B84; 0x401BA8/0x401BA9/
0x001BA8/0x001BA9 w50 b3; pair 0x401A84+0x401AA3): 35/35 CORRECTED, nexact = nframes, JTAG 0 bits (rc 0).
**Step 4 - bank probe** (r120b step 5, regenerated): S4_01 48 singles: **48/48 CORRECTED, nexact = nframes in
48/48, wd_d 0, whole-device JTAG 0 bits (rc 0)**. On 1.20c these columns use golden banks 8..11 for the first time
on silicon. S4_02 8 pairs (phantom c + content c+40, one event): the c+40 bit corrected exactly, nexact 2/2,
JTAG 0 bits; phantom bit expected not to land (as r120b). Any wrong write = STOP.
**Step 5 - canary idle.** S5_01 candidates 20/20 PASS -> CAN = 0x401B81 65 15 (spare 0x000C81 51 15). S5_02
canary ON 600 s: passes 600 +-10 %, misses 0, canary_fail 0, SELF_FAULT 0, **wd_fires 0**, unrec 0, raw_d =
can_raw_d. S5_03 canoff + JTAG attach 0 bits.
**Step 6 - watchdog key test.** S6_01 `r118_hold.tcl 40 60`: A = exactly ONE fire, first fire <= 3.5 s (r120b
2.79 s), request revoked, scan back, unrec 0 -> HOLD_OK; B PAUSE_OK, C FREEZE_OK. S6_02 screen of the 320
wd_targets (`wd_screen.tcl 10`, WDS_WIN 8000, canary OFF, 2 x 160). Protocol bit (rule fixed now, same as r120b):
the first STALL row (screen order) of the canary-blind type = par-calc channel granted with frames flat
(pc=1/1 grant=001) or, if absent, the r120b fallback = arbiter stuck with the par-calc request pending and never
granted (pc=1/0, grant=000, frames flat). S6_03 canary ON / S6_04 canary OFF: `wd_test_live.tcl 3 100000 <bit>`.
**PASS = in BOTH, every inj row first fire <= 3.5 s after the stall AND WD_UNRECOVERABLE with the SELF_FAULT pin
(unrec within 20 s ON / 40 s OFF); sham/ctrl WD_QUIET.** r120b: ON 2.51-2.55 s / 10.6 s, OFF 2.54-2.61 s / 12.1 s.
S6_05 canoff + JTAG attach 0 bits.
**Step 7 - hit storm, CTRL b18** (`hs120.tcl <list A test> 8 80 3`, canary OFF, as r120_fl step 6): ctrl 80 /
sham 80: sf 0, pin 0, 0 changed frames; below 8 frames: sf 0, 8/8 corrected; above 80 x 3: sf 1 within 3 s,
sf_src = hs, SELF_FAULT pin 1 + IRQ 61 pending, 0 WRONG, after ack all 80 clean, sf/pin 0; above64 (b18 = 0):
sf 0, 80/80 corrected. **0 wrong writes in every arm.** H0 JTAG baseline / H2 attach 0 bits.
**Step 8 - three-arm self-upset block, canary ON** (`s8.sh` = r120b s6.sh): pins_sup PINS_ARMS 6211, **N 200
(120 essential / 40 control / 20 sham / 20 ctrl)**, window 6 s, seed 20261128. PASS = 0 pin / AXI / canary
alarms in control / sham / ctrl, every fatal caught by a pin, no row with >= 4 WD fires without unrec, VOID <= 5 %,
JTAG 0 bits after every fatal block and at the end (after canoff).
**Step 9 - S4G64.** S9_01 vl_validate 0 BAD, S9_02 JTAG baseline 0 bits, S9_03 pins_idle 120 s (as S1_03 incl.
init=1 / drops=0), S9_04 list A on r120c_s4g64 canary OFF (same counts as step 2), S9_05 JTAG attach 0 bits.
**End:** reprogram r120c_test (canary not requested = OFF), JTAG baseline 0 bits, lock removed.

## Results
**Step 1 result (12:15-12:23, load 0.6-2.5): PASS.** S0 OK (r120c_test 59fedbcf / msk 6ea6b772, r120c_prod
bc274d9d / msk 77642fa6, r120c_s4g64 651bc6bd / msk 9d2d4445; list checksums OK, maps ok, guard PASS 48 / 48 / 96).
S1_01 vl_validate 26 checks 0 BAD. S1_02 JTAG baseline 0 differing bits (rc 0). S1_03 pins_idle 120 s: pin_alarms 0,
sf_pin 0, TTC 145.7-147.2/s, wd_fires 0, unrec 0, raw_d 0, **init=1 and drops=0 at t=0/30/60/90 and at the end**
(golden init completes, no golden perr at idle) - PINS_IDLE_OK. S1_04 r117_idle 30 attach: pc_moves 30, changes 0,
IDLE_QUIET. S1_05 boot 3 x 30 s: fires 0, unrec 0, PIN_SF 0, scan/canary fine after enable. S1_06 CTRL 0x40001
reads back, capf_diff 0, sf 0, back to 0x1 (PASS).

**Step 2 result (12:23-12:39, load 1.4-2.5): PASS, identical to r120b.**
| run | injected PASS | sham | ctrl | neg_refuse | neg_masked | VOID / FAIL | wd / drops | evidence |
|---|---|---|---|---|---|---|---|---|
| S2_01 r120c_test | 172/172 (single 102, colend 30, w50ecc 30, w50hclk 10) | 16/16 | 8/8 | 4/4 REFUSED | 3/4 NOTLANDED | 0 / 0 | wd_d 0 / drops_d 0 in every row; final wd=0 drops=0 skip=0 | exact=1 in 173/173; S2_02 JTAG attach 0 bits |
| S2_03 r120c_prod | 172/172 (same split) | 16/16 | 8/8 | 4/4 | 3/4 | 0 / 0 | 0 in every row; final wd=0 | injector readback exact=1 in 173/173 |
The 4th neg_masked row is again 149 `0x40119F w39 0x00080000` (landed, corrected exactly) - the known list caveat.

**Step 3 result (12:39-12:44): PASS.** S3_01 last column 5 x 7: **35/35 CORRECTED**, planted/landed in all,
nexact = nframes in 35/35 (25 singles 1/1, 10 pairs 2/2), wd_d 0, sf 0 in every event; whole-device JTAG readback
(rb_event_cycle full full) 0 differing bits in 0 frames, rc 0.

**Step 4 result - BANK PROBE on the fixed golden store (12:44-12:53): PASS, no wrong write.**
* S4_01 48 singles (3 content frames per bottom column 40..55, both subgroups; on 1.20c = golden banks 8..11, first
  use on silicon): **48/48 CORRECTED**, nlanded 1/1, **nexact = nframes in 48/48**, wd_d 0, sf 0, veto 0 in every
  event (3/3 in each of the 16 columns). Whole-device JTAG readback after the block: **0 differing bits in 0
  frames**, rc 0. Wrong writes 0.
* S4_02 8 pairs (phantom c + content c+40, same subgroup and half, one event; c = 0, 2, 5, 7, 10, 12, 13, 15):
  as on r120b, the phantom bit does not land (planted partial, nlanded 1/2 -> harness verdict NOTLANDED), the c+40
  upset is detected and corrected, **nexact 2/2 in 8/8** (both frames equal their pre-images by injector readback),
  wd_d 0; JTAG 0 differing bits, rc 0.
* Reading: the fixed store corrects every bottom column 40-55 exactly from its own banks; with the partner columns
  0-15 phantom on xc7z010, silicon behaviour is identical to r120b (which aliased latently) - the gate-level bench
  (rev120c README section 2) remains the evidence that the aliasing is gone.

**Step 5 result (12:53-13:05): PASS.** S5_01 20/20 PASS (0x401B81 w65 b15 10/10, 0x000C81 w51 b15 10/10) -> CAN =
0x401B81 65 15. S5_02 canary ON 600 s: passes 602, misses 0, fail 0, alarms 0, pin_sf 0, **wd_fires 0**, unrec 0,
sf 0, raw_d = can_raw_d = 1806, init=1 drops=0. S5_03 canoff + JTAG attach 0 bits.

**Step 6 (a) result (13:05-13:08): PASS.** S6_01 A (stuck AXI request, 0x401A85 w22 b5 under HOLD): exactly ONE
fire at <= 2795 ms (host ub; r120b 2794), scan back at the same poll, unrec 0 -> HOLD_OK; B scan_pause 60 s: 0 new
fires, PAUSE_OK; C TEST_FREEZE 60 s: 0 new fires, FREEZE_OK.

**Step 6 (b0) screen result (13:08-13:16):** 320 candidates: 301 ALIVE, 11 BLIND (search only), 8 STALL rows = 8
distinct bits (`lists/wd_stall_bits_r120c_test.txt`). Types (WDLIVE decode of the first stalled poll, canary OFF):
* **scan frozen, arbiter IDLE, no channel requesting or granted (pc=0/0, grant=000), frames flat, no episode held**,
  fires 2.59-2.70 / 5.3 / 8.05 s, not back: **0x40141E w40 b4** (row 33, first in screen order; live0 0x00092400,
  scan=2), 0x40141E w41 b24, 0x40141A w40 b11 (same live0), 0x40141D w41 b27 (scan=1), 0x40141E w41 b0 (scan=0).
* episode-held from the start (holds0 = episode, alg=1/0): 0x40141D w45 b27, 0x401423 w41 b27, 0x40141E w47 b26 -
  no fire in 8 s (< 10.7 s episode limit, as expected canary OFF; r120b had the same type).
**Neither the r120 type (par-calc GRANTED, frames flat) nor the r120b fallback (par-calc request pending, never
granted) occurs on this placement.** Protocol bit (rule fixed now, before running, as the same rule's next step):
the first STALL row in which the scan is frozen with no episode held and the canary is free to raise its request
(= the class the Rev. 1.20 timers were blind to when the canary was active) = **0x40141E w40 b4**. Criteria for
S6_03 / S6_04 unchanged (first fire <= 3.5 s in ON and OFF + WD_UNRECOVERABLE with the SF pin within 20 s ON /
40 s OFF; sham/ctrl WD_QUIET). WDLIVE will show whether the canary's request is granted during the stall.

**S6_03 (13:17-13:27, canary ON, 0x40141E w40 b4, n=3, 100 s): PASS.** 3/3 WD_UNRECOVERABLE: fires 2.56/5.24/7.89,
2.52/5.28/7.93, 2.53/5.28/7.93 s (first fire 2.52-2.56 s); unrec=1 first seen 12.18-12.21 s (host poll ~2 s grid);
SF pin seen 3/3 - already at 2.01-2.08 s, before the first WD fire (the canary's own miss on the frozen scan raises
SELF_FAULT: the canary is not blind here, it alarms first). WDLIVE: inj=0/0 throughout (the canary never holds the
injector channel during the stall), arbiter IDLE/ARB with grant=000, frames flat apart from 4-26 at the first polls.
sham WD_QUIET, ctrl WD_QUIET (sf_pin_seen 0).
**S6_04 (13:27-13:36, canary OFF, same bit, n=3, 100 s): PASS.** 3/3 WD_UNRECOVERABLE: fires 2.56/5.28/7.98,
2.53/5.22/7.91, 2.53/5.22/7.90 s; unrec=1 first seen 11.32-12.42 s, SF pin first seen with unrec (11.3-12.4 s), 3/3;
sham / ctrl WD_QUIET, sf_pin_seen 0.
**Step 6 (b) verdict: PASS, same as r120b** (r120b: ON 2.51-2.55 s / 10.6 s, OFF 2.54-2.61 s / 12.1 s). Caveat: the
stall form on r120c_test is "scan frozen, nothing requesting"; neither the r120 nor the r120b form occurs here.

**Step 7 result - hit storm, CTRL b18 (13:36-13:44): PASS (HITSTORM ALL PASS), as r120_fl.**
| arm (CTRL base) | sf | t_sf (ms, ub) | corrected / untouched / wrong | pin / pend61 | after ack | verdict |
|---|---|---|---|---|---|---|
| ctrl 80 (0x40001) | 0 | - | 80 / 0 / 0 | 0 / 0 | clean | PASS |
| sham 80 (0x40001) | 0 | - | 80 / 0 / 0 | 0 / 0 | clean | PASS |
| below 8 (0x40001) | 0 | - | 8 / 0 / 0 | 0 / 0 | clean | PASS |
| above 80 x3 (0x40001) | **1, 1, 1** | 3, 3, 2 | 27/53/0 x3 | **1 / 1** each | all 80 clean, sf/pin 0, pending cleared | PASS x3 |
| above64 80 (0x1, limit 64) | 0 | - | 80 / 0 / 0 | 0 / 0 | clean | PASS |
sf_src = hs only, sf_under_hold 0, **0 wrong writes in 488 planted frames**. H0 baseline and H2 attach: 0 bits.

**Step 8 result (13:44-14:32, load 0.9-1.7): PASS.** 200/200 trials in 10 blocks (pins_sup, PINS_ARMS 6211, canary
ON through the trials):
| arm | n | verdicts | pin alarms |
|---|---|---|---|
| essential | 120 | 110 ALIVE_HEALED, 6 DEAD, 4 BLIND | **10/10 fatals caught by a pin**: HB 8 (186-197 ms), SF 2 (#15 0x401102 w50 b25 DEAD, SF 1006 ms; #135 0x401213 w58 b10 BLIND, SF 1693 ms; both sf_src = canary) |
| control (non-ess bit of a used frame) | 40 | 40 ALIVE_HEALED | 0 |
| sham | 20 | 20 SHAM_OK | 0 |
| ctrl | 20 | 20 CTRL_OK | 0 |
0 false alarms (AXI, pins or canary) in 80 control/sham/ctrl trials; 0 VOID; WD fires only in two DEAD rows
(#47 0x40179A w9 b30, #121 0x400D00 w6 b30: 3 fires each inside the 9.6 s observation, already caught by HB at
191/193 ms and SF (canary) at 8.0 s) - no row with >= 4 fires without unrec. Post-fatal JTAG baselines (10) and
the final attach readback after canoff: 0 differing bits.

**Step 9 result - S4G64 (14:32-14:45): PASS with one list-level deviation.** S9_01 vl_validate 26 checks 0 BAD.
S9_02 JTAG baseline 0 bits. S9_03 pins_idle 120 s: pin_alarms 0, wd_fires 0, unrec 0, raw_d 0, init=1 / drops=0 in
every line (golden init of the 96-bank store completes, no perr) - PINS_IDLE_OK. S9_04 list A canary OFF: **172/172
injected PASS** (single 102, colend 30, w50ecc 30, w50hclk 10), sham 16/16, ctrl 8/8, neg_refuse 4/4, 0 VOID / 0
FAIL, exact=1 in 174/174 landed rows, wd_d 0 / drops_d 0 in every row, final wd=0. **neg_masked: 2/4 NOTLANDED**
(criterion said >= 3/4): rows 61 `0x40119F w39 0x00080000` (the known caveat row, also landed on test/prod) and
108 `0x00141F w32 0x10000000` (CLB, a masked bit that is writable on this placement) landed and were **corrected
exactly** (clean, exact=1). This is the r120_fl rule "a neg_masked row that lands and is corrected exactly =
acceptable"; it is a property of the list (masked-but-writable bits), not a scrubber fault. S9_05 JTAG attach 0 bits.

## End state (14:45)
Board reprogrammed with r120c_test (END_rb_baseline: 0 differing bits, rc 0), fabric canary OFF (not requested;
S8_canoff before), CTRL b18 = 0, no xsdb/hw_server left, /tmp/board.lock removed. rtl/ untouched. No STOP condition
was hit: no regression vs r120b, no spurious WD fire at idle / list A / canary idle, no canary false alarm, 0 JTAG
residue in 23 whole-device readbacks, 0 MISCORRECTED, 0 wrong writes, 0 golden perr.

**Overall:** Rev. 1.20c reproduces every r120b first-light result on silicon (list A 172/172 on test, prod and
s4g64; last column 35/35; bank probe 48/48 + 8/8 exact; canary idle 600 s 0 misses / 0 fires; stuck AXI request
one fire at 2.8 s; scan stall first fire 2.52-2.56 s ON and OFF, unrec 11.3-12.4 s with the SF pin; hit storm flags at
80 frames, not at 8, 0 wrong writes; 200-trial three-arm block 10/10 fatals by pin, 0 false alarms in 80), now with
the golden store at its intended 12 banks per set (48 / 96 RAMB18) and fewer LUT/FF than r120b. Caveats: the
canary-blind stall forms of r120 / r120b do not occur on this placement (the tested stall is "scan frozen, nothing
requesting"); bottom columns 0-15 are phantom on xc7z010, so silicon cannot show the old aliasing harm - the
gate-level bench is the evidence for the bank fix.
