# r120c unattended RECORD run (Rev. 1.20c) — plan, pass criteria, falsifiers

Written 2026-11-28 ~15:00, BEFORE the steps it describes were run (template: `campaign/2026-11-26_r119d_run/`, its
PLAN / driver / steps, adapted). Worktree `/home/jvra/Unipi/fpgaMaster-int`, branch `integ/rev1.17` (= main,
contains Rev. 1.20c, merge 846389a). Builds (all `6d986fe+dirty`, archives with `.msk/.ebd/.ll` in `builds/`):
`bitstream/r120c_test.bit` (sha256 `59fedbcf…`, msk `6ea6b772…`, TEST_MODE 1), `bitstream/r120c_prod.bit`
(`bc274d9d…`, TEST_MODE 0), `bitstream/r120c_s4g64.bit` (`651bc6bd…`, 96-bank golden store, TEST_MODE 1);
`mklists.sh` checks bitstream/ = archive before generating. Pre-run evidence: first light
`campaign/2026-11-28_r120c_fl/README.md` (all 9 steps PASS, 12:15–14:45 today). Harness: `vivado/lib.tcl`,
`hrun.sh`, `rb_cycle.sh` (exit-status fix in), `rb_event_cycle.sh`, `r117_idle.tcl` (mask fix in), through `./fl.sh`
(= first-light fl.sh, HOUT = this directory, **PLAIN planting**); `wd_test_live.tcl` = the first-light copy of
`wd_test.tcl` + pins / WDLIVE.

General rules (hold for every step)
- PLAIN planting only (`fl.sh` exports `RBE_PLANT=plain`; replay / capacity run `plain`). Guard on (columns 19–24 refused).
- **Fabric canary ON throughout** (`steps/common.sh`: `RUN_CANARY="0x401B81 65 15"` = canary_pick #1 for r120c_test,
  first-light step 5: 10/10 plants, 600 s idle 0 misses / 0 WD fires). `fl.sh` unsets `R119_CANARY`, so RUN_CANARY
  is the only way in. Record injections use the default `canary_hw 0` (canary suspended vl_pre..vl_close of each
  trial); S5 runs it THROUGH the trials (`R119_CANARY_HW=1`). JTAG readbacks are taken with the canary OFF
  (`fl.sh canoff` before every attach readback; `rb` / `ev` never request it).
- Rows count only with `planted=yes`. NOTLANDED (+ `landing mismatch` = injector mis-plant), REFUSED (guard), VOID
  (bench) are classes of their own. **A block with > 5 % VOID is not evidence**; S1 repeats itself once at load < 12;
  other steps flag it (ATTENTION). Load is logged with every block.
- Guard counters (`self_fault`, veto, re-count, fbuf, `wd_fires`, init drops, hand-off time-out) expected 0 wherever
  single-bit or within-capacity events are planted. Golden store: `drops=0` in `final` lines.
- JTAG adjudication = whole-device readback vs the bitstream under the build's `.msk` (`rb_compare.py
  --expect-clean`): **0 differing unmasked bits**. Possible on `r120c_test` and `r120c_s4g64`, not on `r120c_prod`.
- Lists (`lists/`, `mklists.sh`, `SHA256SUMS`), every one from the build's OWN archive, headers carry bit / msk sha
  (bitstream-match check): list A test / prod / s4g64 (seed 20261124, **byte-identical to the first-light lists**,
  checked by mklists); list B = `gen_vectors.py --second` (seed 20261125; 204 rows, 0 of 180 positions shared with A,
  checked); selfupset targets `selfupset_ebd.py --n 3000 --seed 20261124` (identical to first light); replay
  `gen_replay.py 2 --retarget` (kept 229, moved 426, dropped 0; `--audit` plantable 655/655); capacity
  `r117b_events.py --seed 7 --S 2`; watchdog candidates `wd_targets.py --n 320` (identical to first light).
- Columns 19–24 are refused by the guard: nothing here speaks for them. Bottom columns 0–15 are phantom on xc7z010.

## The driver (`driver.sh`, `steps.txt`, `steps/*.sh`)
Resumable; one step = one script with its own logs, a timeout, `state/<step>.DONE|.FAILED`; a step that fails twice
is FAILED and the driver moves on. "DONE" = *ran to completion*; PASS is decided by the criteria below
(`summarise.py` → `RESULTS.md`). Lock `/tmp/board.lock` = `r120c_run`. Durations from the r119d run (same host) and
today's first light (load 1–2.5).

| step | what | est. duration |
|---|---|---|
| S1_stratB | list B on r120c_test, 204 rows / 172 injected, `campaign_v3.tcl … 1 1`, canary ON; JTAG (attach) | 13–25 min |
| S2_capacity | capacity A–H ×3 (`replay.tcl 2 11 1 rb plain`, whole-frame landing); JTAG: 9 positives clean, E / G residue exact | 17–35 min |
| S3_watchdog | screen 320 (`wd_screen.tcl 10`); `wd_test_live.tcl 5 65000` on every stalling bit; JTAG | 1.5–2.5 h |
| S4_replay | replay S=2, events 1–300, plain, landing-checked; JTAG; 20 more `_p1` end to end + JTAG | 1.5–2.3 h |
| S5_selfupset | 500 trials (300 essential : 100 true-control : 50 sham : 50 ctrl), 6 s window, seed 20261129, pins + host verdict, canary page, canary through trials; reprogram + JTAG after every fatal | 2.3–4 h (budget 5 h) |
| S6_prodA | list A on r120c_prod (204 rows) — no JTAG possible | 12–25 min |
| S6b_s4g64A | list A on r120c_s4g64 (204 rows), canary ON; JTAG (attach) | 12–25 min |
| S7_soak | soak on r120c_test until **08:00 2026-11-29**, ≤ 60-min blocks (`soak.tcl`, list A), canary ON; JTAG after each block | rest of the night |
| S8_final | program r120c_test, JTAG baseline, 30 s idle (canary not requested), `RESULTS.md`, commit | 5 min |

Critical path S1–S6b ≈ 6.7–10.5 h. Launch ≈ 15:15 → S6b done ≈ 22:00–01:45; S7 to 08:00; S8 ends ≈ 08:05–08:15.

### S1 — stratified list B (`lists/campaign_vectors_r120c_testB.tcl`)
Claim: every single-bit upset at a non-essential, unmasked position of the scanned, plantable frames is detected
within one scan pass and restored bit-exactly — with the fabric canary running on the same injector core.
Pass: every planted injected row PASS with `exact=1`; sham 16/16 SHAM_OK, ctrl 8/8 CTRL_OK, neg_refuse 4/4 REFUSED,
neg_masked NOTLANDED (or landed-and-corrected-exactly: masked-but-writable cells, the known list caveat); guard
counters 0, `final` wd=0 drops=0; JTAG after 0 bits; canary end line: canary_fail 0, misses total 0. Consistent with
list A on first light (172/172).
Falsifies: a planted row FAIL; a sham / ctrl false positive; a non-zero guard counter; any residual JTAG bit; a canary
miss / canary_fail during the block; A and B disagreeing.

### S2 — capacity A–H ×3 (`lists/capacity_events_r120c_test.tcl`)
Claim: k even-multiplicity frames in distinct subgroups are corrected for k ≤ S (S = 2); over-capacity E and G are
not corrected and are DECLARED (skip), never silently wrong.
Pass: A8, A16, B, C2, C4, D, F, E′, H CORRECTED 3/3, all frames exact, veto / re-count / skip 0 (≥ 2 planted repeats
per case); E, G landed, FAILED with `skipped` ≥ 1, veto 0; JTAG after the nine positives back to back 0 bits; after E
and after G the residue is EXACTLY the planted bits (`EXPECT OK`).
Falsifiers: a positive FAILED / vetoed / skipped; E or G CORRECTED; **any JTAG bit that was not planted**.

### S3 — watchdog on this placement (search + record)
Search: `wd_screen.tcl 10` over 2 × 160 candidates (canary ON; default window 1.5 × the longest limit). First light
(canary OFF, 8 s window) found 8 stalling bits: 5 "scan frozen, nothing requesting" (fire 2.6 s, 5.3, 8.0) and 3
episode-held (no fire within 8 s). Record: `wd_test_live.tcl 5 65000 <every stalling bit>` — 5 inj + 1 sham + 1 ctrl
per bit, fresh board, host only observes, **window 65 s ≥ 60 s** = longer than the escalation of an episode-type hang
((max_fires + 1) × 10.7 s + 20 % = 51.5 s), so escalation to `wd_unrecoverable` is observed, not inferred.
Expected classes per stalled trial: **WD_RECOVERED** (wd_fires advanced, scan alive, init 1) or **WD_UNRECOVERABLE**
(fired, did not come back, `unrec_end=1`, SELF_FAULT pin). First light: 0x40141E w40 b4 → 6/6 WD_UNRECOVERABLE.
Pass ("a stalled scan is either restarted by the watchdog or declared unrecoverable, never silent"): every stalled
inj trial WD_RECOVERED or WD_UNRECOVERABLE; sham / ctrl WD_QUIET; JTAG after 0 bits.
Falsifiers (findings, ATTENTION lines): any **NO_WD**; any **WD_FIRED_NOT_RECOVERED with unrec_end 0** (fired but no
escalation within 65 s); a WD_FALSE_FIRE on sham / ctrl; residual JTAG bits. Zero stalling bits = watchdog untested
here (said so). NOT_STALLED / VOID rows are not trials.

### S4 — beam replay S=2, plain, landing-checked, events 1–300
Claim: for beam events re-targeted onto plantable, non-essential positions the outcome equals the code model.
Pass: fully planted ≥ 95 % of 300; model agreement ≥ 99 % of planted events, every disagreement listed; **zero `_p1`
FAILED**; zero FAILED with `clean=1`; JTAG after the block 0 bits beyond events that legitimately failed since the
last reprogram; the 20-event `_p1` block (no reprogram): JTAG 0 bits. (6 events touch the canary frame 0x401B81; the
canary is suspended inside each event, normal verdicts expected.)
Falsifiers: a planted `_p1` FAILED (esp. ECC-clean); a JTAG bit no event planted; planted share < 95 %.

### S5 — three-arm supervised self-upset, both verdicts (`pins_sup.tcl`, PINS_ARMS=6211, seed 20261129)
N = 500: **essential 300, true-control 100 (non-essential bit of a used frame), sham 50, ctrl 50**, window 6 s, fresh
board, canary ON through the trials. Truth = host (AXI) supervisor (DEAD / BLIND / ALIVE_HEALED / ALIVE_UNHEALED);
under test = pins-only verdict (HEARTBEAT, SELF_FAULT) in the same trial; logged per trial: both verdicts, pin
times, SELF_FAULT source (hs / wdu / can) and the fabric canary page at first SF and at the end (PSUP rows).
Claims: (a) an essential-bit upset is healed or detected, never silent; (b) the pins alone flag every host-fatal
trial; (c) no pin alarm without a fault.
Pass: sham 50/50 SHAM_OK, ctrl 50/50 CTRL_OK, **0 pin alarms** in both; control ≥ 98 % ALIVE_HEALED, 0 pin alarms;
essential ALIVE_UNHEALED 0; pins coverage of host-fatal trials k/n (CP 95 %) = n/n expected (first light 10/10);
every post-fatal JTAG baseline 0 bits; VOID ≤ 5 %.
Falsifiers: an ALIVE_UNHEALED with a JTAG residue; a host-fatal trial with NO pin alarm (listed with its live word); a
pin alarm or canary_fail (sf_src `can`) on sham / ctrl / control; a post-fatal baseline with residual bits.
Not falsifiers: VOID / NOTLANDED / REFUSED; DEAD / BLIND themselves (results). Watchdog recovery is S3's question.

### S6 — stratified list A on `r120c_prod`
As S1 (same expected counts as first light: 172/172, sham 16/16, ctrl 8/8, neg_refuse 4/4, neg_masked ≥ 3/4
NOTLANDED). **No JTAG: prod has no TEST_FREEZE hand-off; restore evidence = per-vector injector readback (`exact=1`)
only** (NOTE line in the log).

### S6b — stratified list A on `r120c_s4g64` (96-bank golden store), with JTAG
As S1 (172/172 injected PASS with exact=1, sham 16/16, ctrl 8/8, neg_refuse 4/4, guard counters 0, `drops=0`), then
canoff + JTAG attach 0 bits. neg_masked: first light had 2/4 NOTLANDED (rows 61 and 108 landed and were corrected
exactly — masked-but-writable cells, a list property): **landed-and-corrected-exactly is acceptable**, a neg_masked
row that lands and is NOT restored is a falsifier. The canary bit was picked on r120c_test; a canary refusal on
s4g64 is noted, not a scrubber failure.

### S7 — soak on `r120c_test` to 08:00 2026-11-29, canary ON, blocks ≤ 60 min, JTAG after each
Claim: no degradation over repeated injections without reprogramming, with the canary running ~1 plant/s for hours.
Pass: every block: all `ess=0` rows PASS, controls as expected, no reprogram inside a block, `wd` / `drops` / `hto` 0
in `final`; JTAG after each block 0 bits; canary end lines fail 0, misses total 0.
Falsifiers: a FAIL on a vector that passed earlier; residual JTAG bits; a watchdog fire / init drop during ordinary
correction; a canary miss or canary_fail on a healthy device.

### S8 — end state
`r120c_test` programmed, JTAG baseline 0 bits, 30 s idle (attach, canary not requested) IDLE_QUIET, `RESULTS.md`,
commit of this directory only (`git add -f`, pathspec commit), lock removed, no xsdb / hw_server left.

## What would falsify the record claim as a whole
A planted single / within-capacity event not restored exactly (S1, S2, S4, S6, S6b, S7); a JTAG residue nobody
planted (any step); a silent ALIVE_UNHEALED (S5); a host-fatal trial the pins never flag (S5); a canary false alarm on
a healthy device (any step); a NO_WD stall or a fired-but-never-escalated stall within 65 s (S3).

## What this run cannot show
Columns 19–24 (guard-refused); bottom columns 0–15 (phantom on xc7z010: the golden-bank aliasing fix of 1.20c is
evidenced by the gate-level bench, not by silicon); upsets during a correction; the prod build's memory by an
independent readback; watchdog behaviour outside the 320 screened candidates; beam rates; a canary target other than
0x401B81 w65 b15.
