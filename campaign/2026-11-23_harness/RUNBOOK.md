# Post-fix run book — re-run plan of METHODS_AUDIT §8 on the verdict layer

Written 2026-11-24. Run it after the RTL fixes are merged and committed. Everything is
headless; one operator (or one agent) owns the board. Times are measured on the current
harness (5.4 s per single-vector row with readback; 15 s per 4-frame event; 16 s per supervised
trial; 45 s per JTAG readback cycle; 6–9 min per build).

Conventions
- `V=/home/jvra/Unipi/fpgaMaster/vivado`, `H=$V/hrun.sh` (takes `/tmp/board.lock`, writes a
  provenance header, refuses to overwrite a log). Set `HOUT=<repo>/campaign/<date>_postfix` once;
  every log, readback and compare file goes there.
- **Always `HBIT=<the archived .bit>`**. Never attach (`-`) for a result; attach-mode logs carry `ATTACHED=1`.
- Builds: `test` (S=2, TEST_MODE true), `prod` (S=2, TEST_MODE false), `s4g64` (S=4). `<rev>` = the commit.
- A step's result is quoted **with its list name + checksum and bitstream sha256** (both are in every log header).
- Stop rules: any `VOID` share above 5 % of a step's rows → stop and fix the bench (DAP wedges),
  do not report the rest. Any `SHAM_FP` / `CTRL_FP` / `WD_FALSE_FIRE` → the step is not evidence until explained.
- **Plant multi-upset events with `plain` mode only.** The frozen read-modify-write corrupts
  frames (README §3.4: 10/152 frozen operations vs 0/134 plain).

Total board time: **≈ 20 h** (gate 0.6 h + campaigns 19.4 h; three builds, A and B lists);
steps 1–4 + 6 on one build: ≈ 6.5 h; optional overnight soak +8 h. Table at the end.

---
## Step 0 — builds, archives, lists (no board, ≈ 45 min, mostly Vivado)

```
cd $V
./build_night.sh                                  # test, prod, s4g64 from the committed tree
for b in test prod s4g64; do                      # one archive per build (exit 3 = maps do not match: STOP)
  ./archive_build.sh night_$b --bit ../bitstream/night_$b.bit --dcp <impl_1 routed dcp of that build>
done                                              # -> builds/night_<b>_<rev>/{.bit,.dcp,.ll.xz,.ebd.xz,.msk,timing,util,MANIFEST}
for b in test prod s4g64; do B=../builds/night_${b}_<rev>
  python3 gen_vectors.py --msk $B/night_$b.msk --ebd $B/night_$b.ebd.xz --bit $B/night_$b.bit \
          --n 600 --seed 20261123 --tag strat_$b --second          # A list + independent B list
  python3 selfupset_ebd.py --build $B --out $HOUT/lists/selfupset_targets_${b}.out --n 3000 --seed 20261123
done
python3 gen_replay.py 2 --retarget replay_events_S2.tcl --msk ../builds/night_test_<rev>/night_test.msk \
        --ebd ../builds/night_test_<rev>/night_test.ebd.xz --bit ../builds/night_test_<rev>/night_test.bit --out replay_events_S2_pne_test.tcl
python3 gen_replay.py 2 --retarget replay_events_S2.tcl --msk …/night_prod.msk --ebd … --bit … --out replay_events_S2_pne_prod.tcl
python3 gen_replay.py 4 --retarget replay_events_S4.tcl --msk …/night_s4g64.msk --ebd … --bit … --out replay_events_S4_pne_s4g64.tcl
tclsh vl_selftest.tcl                              # must end "0 BAD"
python3 z7geom.py --selftest; python3 rb_compare.py --selftest --bit ../builds/night_s4g64_<rev>/night_s4g64.bit
python3 selfupset_ebd.py --build ../builds/night_s4g64_<rev> --selftest; ./archive_build.sh --selftest
```
`build_night.sh` overwrites `bitstream/night_*.bit` and builds one variant at a time in the same
`impl_1`: run `archive_build.sh` **after each variant**, before the next build starts (or build in
`../fpgaMaster-rebuild` as B5 did). Timing must be met (WNS ≥ 0 in the MANIFEST) for all three.

Pass: three archives with `maps: ok (payload identical …)`, WNS ≥ 0; six vector lists whose
`--verify` is OK; every list header names the bit sha256 of its build; `gen_replay` prints the
`kept / moved / dropped` line — **record `dropped` as the first part of the excluded-event count**.
Fail / falsifier: an archive exits 3; `selfupset_ebd.py` alignment below 97 % (exit 2).

---
## Step 1 — bench gate, per build (≈ 12 min each, 36 min)

```
for b in s4g64 test prod; do export HBIT=$V/../builds/night_${b}_<rev>/night_$b.bit
  ./rb_cycle.sh G1_${b}_rb_baseline $HBIT                                   # 1 min
  python3 rb_compare.py $HOUT/G1_${b}_rb_baseline.bin --bit $HBIT --msk ${HBIT%.bit}.msk --expect-clean
  $H G2_${b}_vl_validate xsdb vl_validate.tcl                               # 3 min (frames: see its header; check them
                                                                            #  with selfupset_ebd.py --build … --query first)
  $H G3_${b}_rmw_probe xsdb rmw_probe.tcl 240 <10 frames: 5 from the event lists incl. top col 55 m32-35, 5 INT>   # 5 min
  ./rb_event_cycle.sh G4_${b}_held $HBIT held words $V/replay_events_S?_pne_$b.tcl <6 event names>             # 1.5 min
  ./rb_event_cycle.sh G5_${b}_col55 $HBIT full full - @0x401A84,20,0x8/0x401B84,27,0x8                         # 1 min
done
```
| check | pass | what falsifies it |
|---|---|---|
| G1 baseline | 0 differing bits under `.msk`, alignment 100 % at pad 101 | any bit → the bitstream on the board is not the archived one, or the build has unmasked dynamic bits: fix the lists first |
| G2 verdict layer | `VL_VALIDATE: N checks, 0 BAD` | any BAD → the verdict layer does not classify that input on this build; nothing downstream counts |
| G3 injector | plain arms R, Q, V: 0 deviations in ≥ 100 operations | any plain deviation → no injection result on this build is attributable. Frozen arms are reported, not required |
| G4 landing | JTAG shows exactly the expected bits (`EXPECT OK`), injector landing agrees frame by frame | disagreement between injector readback and JTAG in either direction |
| G5 known silent mis-correction | verdict CORRECTED **and** `rb_compare` rc 0 (0 bits) | FAILED or any residual bit: the bottom-column-55 defect (README §3.5) is still there — on the pre-fix s4g64 it leaves 16 wrong bits ECC-clean |

The gate is the go/no-go for everything below. If G5 fails on a build, steps 2–4 on that
build still run (they then measure how often), but no "corrected" percentage is quoted
without the JTAG-confirmed residue count next to it.

---
## Step 2 — stratified single-upset campaign, 3 builds × lists A and B (6 × 68 min = 6.8 h)

```
for b in s4g64 test prod; do export HBIT=…/night_$b.bit
  for L in "" B; do
    $H S2_${b}${L}_strat xsdb campaign_v3.tcl 741 strat_$b$L 1 $V/campaign_vectors_strat_$b$L.tcl 1 1   # rb=1 timed=1
    ./rb_cycle.sh S2_${b}${L}_rb_after -                     # device as the campaign left it (1 min)
    python3 rb_compare.py $HOUT/S2_${b}${L}_rb_after.bin --bit $HBIT --msk ${HBIT%.bit}.msk --expect-clean
    python3 vl_report.py $HOUT/S2_${b}${L}_strat.log
  done; done
```
Claim under test: *every single-bit upset at a non-essential, unmasked position in the scanned,
plantable frames is detected within one scan pass and restored bit-exactly.*

Pass (stated before the run), per list:
1. controls: sham 60/60 SHAM_OK, ctrl 30/30 CTRL_OK, neg_refuse 15/15 REFUSED, neg_masked 15/15 NOTLANDED;
2. `ess=0` injection rows (single, colend, w50ecc, w50hclk): **100 % PASS**, each with `exact=1`,
   `ecdone_d=1`, `raw_d=3`; any row with `ecdone_d > 1` is listed even if it passes;
3. `hw_scan_us` ≤ one pass period + 100 µs for every row; `hw_cor_us` ≤ 100 µs;
4. the JTAG readback after the campaign: 0 bits (it covers the rows since the last reprogram —
   quote that count from the `reprog` column);
5. lists A and B agree: the per-stratum PASS rates differ by no more than the binomial 95 % interval.
`ess=1` rows are reported separately as self-upsets (expected to fail sometimes) and never
enter the pass rate. NOTLANDED injection rows are listed by position; they are excluded from the
denominator and their number is quoted.

Falsifiers: one `ess=0` FAIL with `planted=yes` (the claim is universal — report the position and
re-run it 10× with `rb_event_cycle.sh … full full - @far,word,mask`); one false positive in the
controls; A and B disagreeing in a stratum; any residual bit in the JTAG readback.
What it cannot show: columns 19–24 (12.8 % of scanned frames, guard-refused) — say so.

---
## Step 3 — capacity with landing checks (S2 on test, S4 on s4g64; ×3; ≈ 1.0 h)

```
HBIT=…/night_test.bit   $H S3_test_concS2  xsdb campaign_conc_S.tcl 2 3     # 11 min
HBIT=…/night_s4g64.bit  $H S3_s4g64_concS4 xsdb campaign_conc_S.tcl 4 3     # 15 min
HBIT=…/night_test.bit   $H S3_test_conc    xsdb campaign_conc.tcl 3         # 15 min   (cases A..H)
HBIT=…/night_s4g64.bit  $H S3_s4g64_multi  xsdb multi.tcl 3                 # 12 min
```
`campaign_conc*.tcl` and `multi.tcl` take `vl_event`'s default planting mode, which is `plain`
since `::VL_REV vl2-2026-11-24` — check that the log header says `lib=vl2-…` or later.
`multi.tcl`'s default frame list contains 0x401B84 (bottom column 55): keep it, it is the frame of
the pre-fix silent mis-correction.

Claim: *k even-multiplicity frames in distinct subgroups of one group are corrected for k ≤ S;
the documented over-capacity cases fail visibly (frames stay dirty), never silently.*
Pass: every case `planted=yes` in ≥ 2 of 3 repeats (a NOTLANDED repeat is not a result); cases
expected "corrected" are CORRECTED 3/3 with `nexact = nframes`; cases expected "failed" are FAILED
with `clean=0` (ECC-visible) 3/3 — `as_expected=1` on every CONC row.
Falsifiers: an expected-corrected case FAILED; **any FAILED with `clean=1`** (silent residue: confirm
with `rb_event_cycle.sh … full …`); a case that is NOTLANDED in all repeats (capacity untested — say so).

---
## Step 4 — beam-event replay ×2 with landing checks (S=2 on prod, S=4 on s4g64; 2 × 80 min = 2.7 h)

```
HBIT=…/night_prod.bit  $H S4_prod_replayS2  xsdb replay.tcl 2 300 1 rb plain $V/replay_events_S2_pne_prod.tcl  words
HBIT=…/night_s4g64.bit $H S4_s4g64_replayS4 xsdb replay.tcl 4 300 1 rb plain $V/replay_events_S4_pne_s4g64.tcl words
# independence of the readbacks from the outcome (15 min each): counter-only landing on the first 60 events
HBIT=…/night_prod.bit  $H S4_prod_replayS2_raw  xsdb replay.tcl 2 60 1 raw plain $V/replay_events_S2_pne_prod.tcl
HBIT=…/night_s4g64.bit $H S4_s4g64_replayS4_raw xsdb replay.tcl 4 60 1 raw plain $V/replay_events_S4_pne_s4g64.tcl
```
Claim: *for beam events re-targeted onto plantable, non-essential positions, the scrubber's
outcome equals the code model's prediction (`_p1` corrected, `_p0` not).*
Denominator: **only fully planted events** (`planted=yes`). The log's last line gives
"fully planted n (x %)"; report next to it the excluded events in three parts:
(a) dropped by `gen_replay.py` (step 0), (b) NOTLANDED + REFUSED at run time, (c) VOID.
Pass: fully planted ≥ 95 % of the 300 (measured pre-fix on 30 events: plain 30/30, frozen 21/30); model
agreement on planted events ≥ 99 % with every disagreement listed; **zero** `_p1` events FAILED
with `clean=1`; the `raw`-landing subset gives the same verdict as `rb` on every event both planted.
Falsifiers: a `_p1` event FAILED (model optimistic) — especially ECC-clean; a `_p0` event CORRECTED
with `nexact = nframes` is a model error in the safe direction (report, does not falsify the
hardware); planted share below 95 % means the result speaks for a subset — quote the subset.
`replay.tcl` does not verify that the event list belongs to the programmed bitstream: check by hand
that the list header's `msk_sha256` is the `.msk` of `$HBIT`'s archive (MANIFEST).

---
## Step 5 — supervised self-upset, three arms, corrected lists (prod first; 3 × 2.2 h = 6.7 h)

```
for b in prod s4g64 test; do export HBIT=…/night_$b.bit
  $H S5_${b}_selfupset xsdb selfupset_sup.tcl 500 $HOUT/lists/selfupset_targets_$b.out 9000 1 20261123
done
python3 vl_report.py $HOUT/S5_*_selfupset.log
```
500 trials = 300 essential : 100 control (non-essential bit in a used frame) : 50 sham : 50 ctrl,
fresh board and a passing canary before each, window 9000 ms (≥ 3 × the watchdog timeout — with
a working watchdog a 6000 ms window would cut off recoveries), the target never re-injected.
The script refuses a list whose header names another bitstream.

Claim: *an upset in the scrubber's own essential bits is either healed or is detected by the
supervisor (heartbeat 60 ms / canary 300 ms) — it is never silent; and the essential arm's
fatal rate is above the control arm's (the `.ebd` means something on this build).*
Pass: sham 50/50 SHAM_OK and ctrl 50/50 CTRL_OK (false-alarm rate 0/100; upper 95 % bound 3 %);
control arm: ≥ 98 % ALIVE_HEALED; essential arm: report ALIVE_HEALED / ALIVE_UNHEALED / DEAD / BLIND /
NOTLANDED with Wilson intervals, by class (INT, CLB, BRAM-INT, …); `ALIVE_UNHEALED` = 0.
Falsifiers: any `ALIVE_UNHEALED` (alive, canaries pass, frame not restored = silent); a sham/ctrl
alarm; control-arm fatal rate not distinguishable from the essential arm's (Fisher p > 0.05) — then
the list is not selecting what it claims and the per-bit rates of §16–19 cannot be re-stated.
Keep the DEAD rows: they are the targets of step 6.

---
## Step 6 — watchdog (per build, ≈ 10 min; 0.5 h)

```
# targets = up to 3 DEAD positions of step 5 on the same bitstream (far word bit) whose trials are not VOID:
# the flip must stall the scan and leave the AXI readout sane (pre-fix s4g64: 0x40130F 46 28 does, 0x400D16 34 11 does not)
HBIT=…/night_$b.bit $H S6_${b}_wd xsdb wd_test.tcl 5 9000 <far word bit> <far word bit> <far word bit>
```
Per target: 5 injections + 1 sham + 1 ctrl, fresh board each, the host only observes for 9 s.
Claim: *a stalled scan is restarted by the scrubber's own watchdog within its timeout, without
reprogramming, and the scrubber is functional afterwards.*
Pass: ≥ 14 of 15 injections `WD_RECOVERED` (stall seen, `wd_fires` advanced, scan back, init=1,
canary detected) with `back_ms_ub` ≤ timeout + 500 ms; all sham/ctrl `WD_QUIET`.
Falsifiers: `NO_WD` (the pre-fix result: the counter cannot reach its timeout — shown on
night_s4g64, log C13: NO_WD 2/2) or `WD_FIRED_NOT_RECOVERED` on any trial; `WD_FALSE_FIRE` on a control;
`NOT_STALLED` on all trials means the targets were wrong, not that the watchdog works.
Also required once per build: `wd=0`, `drops=0`, `hto=0` in the `final:` line of every step-2 log
(no watchdog fire during ordinary correction).

---
## Step 7 — latency and soak (0.2 h + 1 h; overnight optional +8 h)

```
HBIT=…/night_s4g64.bit $H S7_s4g64_latency xsdb latency_hw.tcl 60 $V/campaign_vectors_strat_s4g64.tcl    # 4 min, per build if quoted per build
HBIT=…/night_prod.bit  $H S7_prod_soak60 xsdb soak.tcl 60 $V/campaign_vectors_strat_prod.tcl 20261123  # 60 min (480 for the overnight run)
./rb_cycle.sh S7_prod_rb_after_soak - ; python3 rb_compare.py … --expect-clean
```
Latency claim: detection ≤ one scan pass; correction ≤ 100 µs. Pass: `hw_scan_us` max ≤ pass
period + 100 µs, distribution flat over the pass (p25 ≈ ¼, median ≈ ½); `hw_cor_us` max ≤ 100 µs;
n ≥ 60. Only `hw_scan_us` and `hw_cor_us` are quoted — `hw_det_us` contains 34 ms of host hold,
`jtag_first_ms_ub` is a poll floor. Falsifier: any `hw_scan_us` above one pass + 100 µs.
Soak claim: *no degradation over repeated injections without reprogramming.* Pass: every `ess=0`
row PASS; controls clean; "longest stretch without a reprogram" = the whole run when the list is
filtered to `ess=0` (use a `gen_vectors.py --avoid-essential` list for the overnight run);
JTAG readback after: 0 bits. Falsifiers: a FAIL on an `ess=0` row after k clean passes of the same
vector (state-dependent failure); residual bits in the readback. It is an injection-endurance
exercise under JTAG, not a beam soak — word it so.

---
## Summary

| step | what | builds | board time |
|---|---|---|---|
| 0 | builds, archives, lists, self-tests | 3 | 0 (45 min Vivado) |
| 1 | bench gate: JTAG baseline, verdict layer, injector RMW probe, landing vs JTAG, col-55 reproducer | 3 | 0.6 h |
| 2 | stratified campaign, lists A + B, JTAG readback after each | 3 | 6.8 h |
| 3 | capacity with landing checks ×3 | test + s4g64 | 1.0 h |
| 4 | replay 300 × S=2 and S=4, landing-checked, plain planting, + counter-landing subset | prod + s4g64 | 3.2 h |
| 5 | self-upset, three arms + ctrl, 500 trials | 3 | 6.7 h |
| 6 | watchdog | 3 | 0.5 h |
| 7 | latency n=60, 60-min soak | s4g64 / prod | 1.2 h |
| | **total** | | **≈ 20 h** (overnight soak +8 h) |

Order if time is short: 0 → 1 → 2 (s4g64 A list only, 68 min) → 3 → 4 → 6 → 5 (prod) → the rest.
Steps 1–4 + 6 on one build: ≈ 6.5 h.
