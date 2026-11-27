# r117d unattended run — plan, pass criteria, falsifiers

Written 2026-11-24 evening, BEFORE the steps it describes were run. Worktree `/home/jvra/Unipi/fpgaMaster-int`,
branch `integ/rev1.17`. Builds: `bitstream/r117d_{test,prod}.bit` = `builds/r117d_*_b606a3c+dirty/` (Rev. 1.17d).
All logs of this run are in this directory. Harness: `vivado/lib.tcl` verdict layer (vl3-2026-11-24-r117),
`hrun.sh`, `rb_cycle.sh`, `rb_event_cycle.sh`, through `./fl.sh` (HOUT = this directory, **PLAIN planting**).

General rules (hold for every step)
- PLAIN planting only. `rb_event.tcl` "full" mode defaults to FROZEN unless `RBE_PLANT=plain`; `fl.sh` exports it.
  (Observation while preparing this run: every `# planting mode:` line of the first-light `C3_01*`, `C6_0*`, `D2_03`
  logs says `frozen` — the 5 "plain" mis-plants of the first-light README were planted through this frozen default.)
- A row counts for or against the scrubber only if its landing readback says `planted=yes`. Classes kept apart:
  NOTLANDED with a `landing mismatch` = **injector mis-plant**; REFUSED = guard; VOID = bench (stale AXI, JTAG
  recovery, dirty baseline). None of them is a pass or a failure of the scrubber. VOID share > 5 % of a step's rows:
  the step is not evidence (bench problem) — recorded as such.
- Guard counters: `self_fault`, veto sticky / veto count, re-count aborts, buffer abort, `wd_fires`, init drops,
  hand-off time-out. Expected 0 wherever a step plants single-bit or within-capacity events.
- JTAG adjudication = whole-device readback through the PL TAP (`rb_jtag.tcl`), compared with the bitstream under
  the build's `.msk` (`rb_compare.py --expect-clean`): **0 differing unmasked bits**. It needs the TEST_FREEZE
  hand-off, so it exists on `r117d_test` only.
- Columns 19–24 (12.8 % of the scanned frames) are refused by the injector guard: nothing here speaks for them.

## Step 1 — board up (logs `P1_*`)
Pass: `P1_01` init = 1 at the first sample of `r117_timeline.tcl` (host poll, ≤ ~20 ms nominal), `wd_fires` 0 for 9 s;
`P1_02` `VL_VALIDATE: 26 checks, 0 BAD` (negative controls negative: guard REFUSED, masked / phantom NOTLANDED,
sham / ctrl OK, HOLD kept FAIL, paused scan FAIL, stale / dirty VOID; row-end captures as measured);
`P1_03` JTAG baseline 0 differing unmasked bits; `P1_04` 120 s idle `IDLE_QUIET` (recovery word unchanged,
self_fault / veto / re-count / fbuf 0, raw +0). Any miss: stop, no record runs.

## Step 2 — r117d lists and repeat of the r117c record items (logs `P2_*`)
Lists (all in `lists/`, each generated from the r117d build's own archived `.ll/.ebd/.msk`, header names the bit sha256):
`campaign_vectors_r117d_test.tcl` (A), `…_testB.tcl` (B, independent, seed+1), `…_prod.tcl`, `…_prodB.tcl`
(`gen_vectors.py --n 160 --seed 20261124 --avoid-essential --second`); `selfupset_targets_r117d_test.out`
(`selfupset_ebd.py --n 3000 --seed 20261124`); `replay_events_S2_pne_r117d_test.tcl` (`gen_replay.py 2 --retarget`);
`capacity_events_r117d_test.tcl` (`r117b_events.py --seed 7 --S 2`); `wd_candidates_r117d_test.txt` (`wd_targets.py --n 320`).
- `P2_01` last-column set, 10 × 7 events, plain, `rb_event_cycle.sh full full`: single 0x401B88 w24 b6; two-frame
  event 0x401A84 w20 b3 + 0x401B84 w27 b3; singles 0x401BA8 / 0x401BA9 / 0x001BA8 / 0x001BA9 w50 b3; column-end pair
  0x401A84 + 0x401AA3 w20 b3 (the r117c `C3_01` set; all positions non-essential and unmasked on r117d by `--query`).
- `P2_02` stratified list A (204 rows, 172 injected) with `campaign_v3.tcl … 1 1`; `P2_03` JTAG readback after it (attach).
Pass (written before running): **0 wrong bits by JTAG** after `P2_01` and after `P2_02`; **every planted single
corrected, exact**; every planted two-frame event CORRECTED with all frames exact; all guard counters 0; negative
strata negative (sham / ctrl OK, neg_refuse REFUSED, neg_masked NOTLANDED or landed-and-corrected — the list's known
"masked but real cell" rows). Comparison: r117c gave 67/70 (+3 mis-plants, repaired) and 172/172.
**STOP rule: if this does not match the r117c result (a planted event not corrected, a non-zero guard counter,
any residual JTAG bit, a negative control positive), the long run is not launched.**

Note added 18:36: the first attempt of step 2 (`P2_01`, `P2_02`, `P2_03` logs) was killed by a harness mistake of
mine (see `NOTES.md`); the step was re-run unchanged, same criteria, as `P2_01b` / `P2_02b` / `P2_03b`.

## The unattended driver (`driver.sh`, `steps.txt`, `steps/*.sh`) — written before launch
One step = one script with its own logs, a timeout, a `state/<step>.DONE` / `.FAILED` marker; resumable from the first
step without a marker; a step that fails twice is marked FAILED and the driver moves on. "DONE" means *the step ran to
completion*; whether it PASSED is decided by the criteria below (`summarise.py` → `RESULTS.md`), never by the marker.
Every step that plants on `r117d_test` ends with a whole-device JTAG readback (attach, no reprogram) unless noted.
Durations: nominal (r117c first-light pace) … under the host load seen at launch (another job compiles on this PC;
the P2 pace was ~1.5× slower than first light).

| step | what | est. duration |
|---|---|---|
| S1_stratB | stratified list B (independent of A), 204 rows / 172 injected, `campaign_v3.tcl … 1 1`; JTAG | 15–25 min |
| S2_capacity | capacity cases A–H ×3 (`replay.tcl 2 11 1 rb plain`, whole-frame landing); JTAG: positives clean, E / G residue exact | 20–30 min |
| S3_watchdog | screen 320 candidate bits of this placement (`wd_screen.tcl`), `wd_test.tcl 5 9000` on every stalling bit; JTAG | 45–75 min |
| S4_replay | beam replay S=2, events 1–300, plain, whole-frame landing; JTAG; 20 more `_p1` events end to end + JTAG | 1.4–2.1 h |
| S5_selfupset | three arms, 500 trials (300 essential : 100 true-control : 50 sham : 50 ctrl), window 6000 ms, fresh board per trial; reprogram + JTAG baseline after every fatal | 2.5–4.5 h (budget 4.5 h) |
| S6_prodA | stratified list A on `r117d_prod`, 204 rows — **no JTAG adjudication possible (no TEST_FREEZE hand-off)** | 15–25 min |
| S7_soak | soak on `r117d_test` until 08:00, blocks ≤ 60 min (`soak.tcl`, list A, seed 20261124+k), JTAG after each block | rest of the night |
| S8_final | program `r117d_test`, JTAG baseline, 30 s idle, `RESULTS.md`, commit | 5 min |

Critical path S1–S6: ≈ 5.5 h nominal, ≈ 8.5 h under load. Launched 19:10:46 → S6 done between ≈ 00:45 and ≈ 04:00;
S7 fills the time to 08:00; S8 ends ≈ 08:05–08:10.

### S1 — stratified list B (`lists/campaign_vectors_r117d_testB.tcl`, sha in its header; shares no bit with list A)
Claim: every single-bit upset at a non-essential, unmasked position of the scanned, plantable frames is detected
within one scan pass and restored bit-exactly.
Pass: every planted injected row (single, colend, w50ecc, w50hclk) PASS with `exact=1`; sham SHAM_OK, ctrl CTRL_OK,
neg_refuse REFUSED, neg_masked NOTLANDED (or landed-and-corrected: masked-but-real cells, as on r117c); guard
counters 0; `hw_scan_us` ≤ one pass (≈ 3.5 ms) + 100 µs, `hw_cor_us` ≤ 100 µs; JTAG after the block 0 bits;
PASS rate per stratum within the binomial interval of list A (P2_02).
Falsifies the claim: one planted `ess=0` row FAIL (universal claim: position reported, to be re-run 10× by hand);
a sham / ctrl false positive; a non-zero guard counter on a single; any residual JTAG bit; A and B disagreeing.
Not a falsifier: NOTLANDED (injector), VOID (bench; > 5 % of rows voids the step).

### S2 — capacity A–H ×3 (`lists/capacity_events_r117d_test.tcl`: all positions unmasked, non-essential, 0 in the bitstream)
Claim: k even-multiplicity frames in distinct subgroups of a group are corrected for k ≤ S; the over-capacity cases
E and G are not corrected and are DECLARED (skip), never silently wrong.
Pass: A8, A16, B, C2, C4, D, F, E′, H: CORRECTED 3/3 with all frames exact, veto / re-count / skip 0 (a repeat that
is NOTLANDED is not a result; ≥ 2 planted repeats per case needed); E, G: landed, FAILED with `skipped` ≥ 1, veto 0;
JTAG after the nine positives run back to back: 0 bits; JTAG after E and after G (one each): the residue is
EXACTLY the planted bits (`*_expect_compare.txt`: `EXPECT OK`).
Falsifiers: a positive case FAILED, vetoed or skipped (regression against FINDINGS 14.2 / r117c C5_01); E or G
"CORRECTED"; **any JTAG bit that was not planted** (a wrong write); a FAILED case with a clean ECC view.

### S3 — watchdog on the stalled-scan bits of this placement
Search (not a record): `wd_screen.tcl 10` over 2 × 160 candidates from `wd_targets.py` (essential bits next to the
scan-driver / parity-calculator / ICAP state flip-flops). Record: `wd_test.tcl 5 9000 <every stalling bit>`: 5
injections + 1 sham + 1 ctrl per bit, fresh board each, host only observes for 9 s.
Classes per bit (all 5 inj trials agreeing, else "mixed"): **recovers** (`WD_RECOVERED`: stall seen, `wd_fires`
advanced, scan alive, init 1, canary detected) / **fires-without-recovery** (`WD_FIRED_NOT_RECOVERED`) /
**never-fires** (`NO_WD`). **The last two both count as FATAL for the thesis** (the scrubber is dead until someone
reconfigures it; the first is at least a counted alarm, the second is silent to the watchdog).
Pass for the watchdog claim "a stalled scan is restarted by the scrubber's own watchdog": every stalled trial
`WD_RECOVERED` with `back_ms_ub` ≤ 2.68 s + 0.5 s; sham / ctrl `WD_QUIET`.
Expected from r117c (311 candidates, 10 stalls: 1 recovers 5/5, 6 fire without recovery, 3 never fire): this
criterion will NOT be met for bits that keep the scan path itself broken — that is the finding to quantify:
n bits and trials per class, with intervals. Falsifiers of the weaker claim "the watchdog works where a reset can
help": a `WD_FALSE_FIRE` on a control; a bit that recovered in the screen but is `NO_WD` in the record; zero
`WD_RECOVERED` bits among the stalls (then no recovery was shown on r117d at all); `NOT_STALLED` on every trial of
every bit = targets wrong, watchdog untested (say so). JTAG after the block (the script ends with a reprogram): 0 bits.

### S4 — beam replay S=2, plain, landing-checked, up to 300 events
List: `lists/replay_events_S2_pne_r117d_test.tcl`: 655 events, `kept 240, moved 415, dropped 0`, `--audit`: plantable
655 of 655 → **excluded before the run: 0 events** (none to list). Events 1–300 are run; excluded at run time
(NOTLANDED incl. mis-plants, REFUSED, VOID) are counted and listed by `summarise.py`.
Claim: for beam events re-targeted onto plantable, non-essential positions the outcome equals the code model
(`_p1` corrected exactly, `_p0` not corrected and declared).
Pass: fully planted ≥ 95 % of 300; model agreement on planted events ≥ 99 %, every disagreement listed; **zero `_p1`
events FAILED**; zero FAILED events with `clean=1`; JTAG after the block 0 bits beyond events since the last
reprogram that legitimately failed; the 20-event `_p1` block (S4_03, no reprogram in between): JTAG 0 bits.
Falsifiers: a planted `_p1` event FAILED (model optimistic / scrubber defect), especially ECC-clean; any JTAG bit
after S4_03 that no event planted; planted share < 95 % (result then speaks for a subset — quote it).
A `_p0` event CORRECTED exactly is a model error in the safe direction (reported, not a hardware falsifier).

### S5 — three-arm supervised self-upset (`lists/selfupset_targets_r117d_test.out`, `.ebd` alignment 99.09 % at +101)
500 trials: 300 essential-bit targets, 100 true controls (non-essential bit in a frame the design uses), 50 sham
(mask-0 read-modify-write), 50 ctrl (no injector activity); 6000 ms window (≥ 5 s; > 2 × the 2.68 s watchdog period),
supervisor = heartbeat (scan rate, 60 ms) + canary (0x401A84 w20 b3 every 1 s). After every fatal trial the step
reprograms and takes a whole-device JTAG baseline (`S5_rb_b<k>`), which must be clean before the next trial counts.
Claim: an upset in the design's own essential bits is either healed or detected by the supervisor — never silent;
and the essential arm's fatal rate exceeds the control arm's (the `.ebd` selects what it claims).
Pass: sham 50/50 SHAM_OK and ctrl 50/50 CTRL_OK; control arm ≥ 98 % ALIVE_HEALED; essential arm: `ALIVE_UNHEALED` = 0,
DEAD / BLIND / ALIVE_HEALED / NOTLANDED reported with intervals and by column class; every post-fatal JTAG baseline
clean (0 bits) — i.e. a reprogram fully restores the device.
Falsifiers: any `ALIVE_UNHEALED` (alive, canaries pass, frame not restored = silent corruption); a sham / ctrl alarm
(`*_FP*`); control-arm fatal rate not distinguishable from the essential arm's; a post-fatal baseline with residual bits.
Note (limit of the method): `vl_sup_trial` ends a trial at the first missed heartbeat, so DEAD does not say whether the
watchdog would have recovered that stall — that is S3's question. DEAD bits are candidates for a later `wd_test`.
If the 4.5 h budget ends first, the step stops with the trials done (arms stay in 6:2:1:1 proportion); the count is quoted.

### S6 — stratified list A on `r117d_prod` (`lists/campaign_vectors_r117d_prod.tcl`)
Same claim / pass / falsifiers as S1, **except JTAG: the prod build has no TEST_FREEZE hand-off, so no independent
readback exists; restore evidence is the per-vector injector readback only** (the log carries a NOTE line saying so).

### S7 — soak on `r117d_test` to 08:00, blocks ≤ 60 min, JTAG after each block
Claim: no degradation over repeated injections without reprogramming (injection endurance under JTAG, not a beam soak).
Pass: every block: all `ess=0` rows PASS, controls as expected, no reprogram inside the block (longest stretch = the
block), `wd` / `drops` / `hto` 0 in the `final` line; JTAG after each block 0 bits.
Falsifiers: a FAIL on a vector that passed in earlier passes (state-dependent failure); residual JTAG bits after a
block; a watchdog fire or init drop during ordinary correction.

### S8 — end state
`r117d_test` programmed, JTAG baseline 0 bits, 30 s idle IDLE_QUIET, lock removed, no xsdb / hw_server left.

## What this run cannot show
Columns 19–24 (guard-refused); upsets during a correction (injection is serial); the prod build's memory by an
independent readback; watchdog behaviour for stalls outside the 320 screened candidates; anything about beam rates.
