# r119d unattended RECORD run (Rev. 1.19d) — plan, pass criteria, falsifiers

Written 2026-11-26 (late morning), BEFORE the steps it describes were run. Worktree `/home/jvra/Unipi/fpgaMaster-int`,
branch `integ/rev1.17`. Builds: `bitstream/r119d_test.bit` = `builds/r119d_test_458d49d+dirty/` (bit sha256 `9cde1411…`,
TEST_MODE 1, WNS +0.460) and `bitstream/r119d_prod.bit` = `builds/r119d_prod_a607a84+dirty/` (`63c93585…`, TEST_MODE 0,
WNS +0.055: met, thin; see `campaign/2026-11-26_r119d/README.md` Stage 2). Pre-run checks on r119d_test: same README,
Stage 3. Harness: `vivado/lib.tcl` with the 2026-11-26 canary-aware accounting (raw_snap / raw_excl), `hrun.sh`,
`rb_cycle.sh`, `rb_event_cycle.sh`, through `./fl.sh` (HOUT = this directory, **PLAIN planting**).

General rules (hold for every step)
- PLAIN planting only (`fl.sh` exports `RBE_PLANT=plain`; replay / capacity run `plain`). Guard on (columns 19–24 refused).
- **Fabric canary ON throughout** (`steps/common.sh`: `RUN_CANARY="0x401B01 48 15"` → `R119_CANARY` for every xsdb
  step; lib.tcl enables it after every board_up: ~1 plant/s through the injector core). Record injections use the
  default `canary_hw 0` (canary suspended from vl_pre to the end of vl_close of each trial, running in between);
  S5 runs it THROUGH the trials (`canary_hw 1`), which is what that step measures. JTAG readbacks are taken with
  the canary OFF (`fl.sh canoff` before every attach readback; `rb` / `ev` never request it).
- Rows count only with `planted=yes`. NOTLANDED (+ `landing mismatch` = injector mis-plant), REFUSED (guard), VOID
  (bench) are classes of their own. **A block with > 5 % VOID is not evidence**; S1 repeats itself once when the
  1-min load is < 12 (≤ 30 min wait); other steps flag it (ATTENTION) — the host runs other jobs (load 20–30 at
  the time of writing); `uptime` load is logged with every block.
- Guard counters (`self_fault`, veto, re-count, fbuf, `wd_fires`, init drops, hand-off time-out) expected 0 wherever
  single-bit or within-capacity events are planted.
- JTAG adjudication = whole-device readback (`rb_jtag.tcl`) vs the bitstream under the build's `.msk`
  (`rb_compare.py --expect-clean`): **0 differing unmasked bits**. Exists on `r119d_test` only.
- Lists: `lists/` (`mklists.sh`), every one generated from the build's OWN archive; headers carry the bit sha256 and
  the harness refuses a list made for another bitstream. List A here = the archived Stage-3 list A (byte-identical,
  checked); list B = `gen_vectors.py --second` (seed 20261125, no shared bit with A); prod list A from the prod
  archive; self-upset targets `selfupset_ebd.py --n 3000 --seed 20261124` (identical to the Stage-3 file);
  replay `gen_replay.py 2 --retarget` (kept 213, moved 442, dropped 0; `--audit`: plantable 655/655); capacity
  `r117b_events.py --seed 7 --S 2`; watchdog candidates `wd_targets.py --n 320` (4930 candidates near the scan /
  calculator / ICAP state flip-flops of this placement).
- Columns 19–24 (12.8 % of the scanned frames) are refused by the guard: nothing here speaks for them.

## The driver (`driver.sh`, `steps.txt`, `steps/*.sh`)
Resumable; one step = one script with its own logs, a timeout, `state/<step>.DONE|.FAILED`; a step that fails twice
is marked FAILED and the driver moves on (no human supervision is scheduled: the driver must carry the night alone).
"DONE" means *ran to completion*; PASS is decided by the criteria below (`summarise.py` → `RESULTS.md`).
Durations under the load seen today (pace ≈ Stage 3 of this morning).

| step | what | est. duration |
|---|---|---|
| S1_stratB | list B on r119d_test, 204 rows / 172 injected, `campaign_v3.tcl … 1 1`, canary ON; JTAG (attach) | 15–25 min (+ ≤ 45 min if repeated) |
| S2_capacity | capacity A–H ×3 (`replay.tcl 2 11 1 rb plain`, whole-frame landing); JTAG: positives clean, E / G residue exact | 20–35 min |
| S3_watchdog | screen 320 candidates (`wd_screen.tcl`, ≤ 10 stalls per half), `wd_test.tcl 5 auto` on every stalling bit; JTAG | 1.3–2.5 h |
| S4_replay | beam replay S=2, events 1–300, plain, landing-checked; JTAG; 20 more `_p1` events end to end + JTAG | 1.4–2.3 h |
| S5_selfupset | three arms, 500 trials (300 essential : 100 true-control : 50 sham : 50 ctrl), 6 s window, fresh board, pins-only AND host verdict per trial, canary page logged, canary through the trials; reprogram + JTAG after every fatal / pin alarm | 3–4.5 h (budget 5 h) |
| S6_prodA | list A on r119d_prod (204 rows) — **no JTAG adjudication possible** | 15–25 min |
| S7_soak | soak on r119d_test until 08:00, ≤ 60-min blocks (`soak.tcl`, list A), canary ON; JTAG after each block | rest of the night |
| S8_final | program r119d_test, JTAG baseline, 30 s idle, `RESULTS.md`, commit | 5 min |

Critical path S1–S6 ≈ 6.8–10.5 h. Launch ≈ 12:00 → S6 done ≈ 19:00–22:30; S7 fills the time to 08:00 (27 Nov);
S8 ends ≈ 08:05–08:15.

### S1 — stratified list B (`lists/campaign_vectors_r119d_testB.tcl`)
Claim: every single-bit upset at a non-essential, unmasked position of the scanned, plantable frames is detected
within one scan pass and restored bit-exactly — with the fabric canary running on the same injector core.
Pass: every planted injected row PASS with `exact=1`; sham SHAM_OK, ctrl CTRL_OK, neg_refuse REFUSED, neg_masked
NOTLANDED (or landed-and-corrected: masked-but-real cells, as row 149 of list A); guard counters 0; JTAG after 0
bits; canary end line: canary_fail 0, misses total 0; PASS rate per stratum within the interval of list A
(Stage 3 item 2: 172/172 twice).
Falsifies: one planted row FAIL; a sham / ctrl false positive; a non-zero guard counter; any residual JTAG bit; a
canary miss / canary_fail during the block (a false alarm in normal operation); A and B disagreeing.

### S2 — capacity A–H ×3 (`lists/capacity_events_r119d_test.tcl`)
Claim: k even-multiplicity frames in distinct subgroups are corrected for k ≤ S (S = 2); the over-capacity cases E
and G are not corrected and are DECLARED (skip), never silently wrong.
Pass: A8, A16, B, C2, C4, D, F, E′, H CORRECTED 3/3 with all frames exact, veto / re-count / skip 0 (≥ 2 planted
repeats per case); E, G landed, FAILED with `skipped` ≥ 1, veto 0; JTAG after the nine positives back to back 0
bits; after E and after G the residue is EXACTLY the planted bits (`EXPECT OK`).
Falsifiers: a positive FAILED / vetoed / skipped; E or G CORRECTED; **any JTAG bit that was not planted**.

### S3 — watchdog on this placement (search + record)
Search: `wd_screen.tcl 10` over 2 × 160 candidates. Record: `wd_test.tcl 5 auto <every stalling bit>` (window =
1.5 × the longest watchdog limit; 5 inj + 1 sham + 1 ctrl per bit, fresh board, host only observes).
Classes per bit: **WD_RECOVERED** (stall, wd_fires advanced, scan alive, init 1, canary detected) /
**WD_UNRECOVERABLE** (fired, did not come back, wd_unrecoverable latched: a counted alarm, SELF_FAULT pin) /
WD_FIRED_NOT_RECOVERED / **NO_WD = a finding** (a stall the watchdog never fired on).
Pass for "a stalled scan is either restarted by the watchdog or declared unrecoverable, never silent": every stalled
trial WD_RECOVERED or WD_UNRECOVERABLE; sham / ctrl WD_QUIET; JTAG after 0 bits.
Falsifiers: any NO_WD or WD_FIRED_NOT_RECOVERED without wd_unrecoverable; a WD_FALSE_FIRE on a control; zero stalling
bits found (then the watchdog is untested on this placement — said so).

### S4 — beam replay S=2, plain, landing-checked, events 1–300
Claim: for beam events re-targeted onto plantable, non-essential positions the outcome equals the code model.
Pass: fully planted ≥ 95 % of 300; model agreement ≥ 99 % of planted events, every disagreement listed; **zero `_p1`
FAILED**; zero FAILED with `clean=1`; JTAG after the block 0 bits beyond events that legitimately failed since the
last reprogram; the 20-event `_p1` block (no reprogram): JTAG 0 bits.
Falsifiers: a planted `_p1` FAILED (esp. ECC-clean); a JTAG bit no event planted; planted share < 95 %.

### S5 — three-arm supervised self-upset, both verdicts (`pins_sup.tcl`, PINS_ARMS=6211, seed 20261127)
Truth label = the host (AXI) supervisor: heartbeat = frame counter over 60 ms → DEAD; host canary (0x401A84 w20 b3)
every 1 s → BLIND; frame readback at the end → ALIVE_HEALED / ALIVE_UNHEALED. Under test, in the same trial = the
**pins-only** supervisor (HEARTBEAT pin alive, SELF_FAULT pin). Logged per trial: both verdicts, pin times, the
SELF_FAULT source (hs / wdu / can) and the fabric canary page (status, consecutive misses, last verdict code incl.
MISS_BUSY=12, passes, canary_fail) at the first SF and at the end.
Claims: (a) an upset of the design's own essential bits is healed or detected — never silent (host verdict);
(b) the two pins alone raise an alarm for every host-fatal trial, including the BLIND + skip_active class
(heartbeat moving) through the fabric canary; (c) no pin alarm without a fault.
Pass: sham 50/50 SHAM_OK and ctrl 50/50 CTRL_OK with **0 pin alarms**; control arm ≥ 98 % ALIVE_HEALED and 0 pin
alarms; essential arm: ALIVE_UNHEALED 0 (with the Stage-1 accounting no harness artefact is expected); pins-only
coverage of the host-fatal trials k/n with CP 95 % (r118e 6/7, r119d 25 Nov 5/5, Stage 3 today: see README) and
every BLIND + skip_active fatal caught by SF with source `can`; every post-fatal JTAG baseline 0 bits.
Falsifiers: any ALIVE_UNHEALED with a JTAG-confirmed residue (silent corruption); a host-fatal trial with NO pin
alarm (pins coverage < 1: the miss is listed with its live word); a pin alarm in sham / ctrl / control or a
canary_fail (sf_src `can`) on a healthy trial (canary false alarm); a post-fatal baseline with residual bits.
Not a falsifier: VOID / NOTLANDED / REFUSED (own classes); DEAD / BLIND themselves (they are results).
Limit: a trial ends its host observation at the first host alarm (+ a post-window for the slower pins), so DEAD does
not say whether the watchdog would have recovered — that is S3's question.

### S6 — stratified list A on `r119d_prod` (`lists/campaign_vectors_r119d_prod.tcl`)
As S1, **except JTAG: the prod build has no TEST_FREEZE hand-off, so no independent readback exists; restore
evidence is the per-vector injector readback only** (NOTE line in the log). Prod timing margin +0.055 ns (met).

### S7 — soak on `r119d_test` to 08:00, canary ON, blocks ≤ 60 min, JTAG after each
Claim: no degradation over repeated injections without reprogramming, with the canary running ~1 plant/s for hours.
Pass: every block all `ess=0` rows PASS, controls as expected, no reprogram inside a block, `wd` / `drops` / `hto` 0
in `final`; JTAG after each block 0 bits; no canary false alarm (canary end lines: fail 0, misses total 0).
Falsifiers: a FAIL on a vector that passed earlier; residual JTAG bits; a watchdog fire / init drop during ordinary
correction; a canary miss or canary_fail on a healthy device.

### S8 — end state
`r119d_test` programmed, JTAG baseline 0 bits, 30 s idle IDLE_QUIET, lock removed, no xsdb / hw_server left; the
board is left with the scrubber running and the fabric canary OFF (the build's reset state).

## What would falsify the record claim as a whole
Any of: a planted single / within-capacity event not restored exactly (S1, S2, S4, S6, S7); a JTAG residue nobody
planted (any step); a silent ALIVE_UNHEALED (S5); a host-fatal trial the pins never flag, in particular a BLIND +
skip_active one (S5 — the class the canary was added for); a canary false alarm on a healthy device (any step);
a NO_WD stall (S3).

## What this run cannot show
Columns 19–24 (guard-refused); upsets during a correction (injection is serial); the prod build's memory by an
independent readback; watchdog behaviour outside the 320 screened candidates; beam rates; a canary target other
than 0x401B01 w48 b15; the canary's own blind spots (CANARY_NOTES §7).
