# Hit-storm self-check (Rev. 1.16) — design notes

Branch `feature/hit-storm` (from 9573965). Simulation only: nothing here has been
synthesised or run on the board. FINDINGS §19.6 item 1.

## 1. What a "storm" actually looks like in the night logs

The working description was "readback becomes garbage, the scrubber detects errors
everywhere, every pass". The logs do not show that. They show two different things.

**S1 — writing loop (`prod 0x401405 w66 b3`, 23/23 BLIND).**
`11_loop401405.log`:

* `hits/800ms=36` on every line for 12 s. `hits_in` (lib.tcl) polls the single-slot
  capture latch once per ~22 ms (8 ms sleep + JTAG reads at 2.49 ms each), so 36 is
  the **poll ceiling**, not a rate: every poll found a fresh capture. The true rate is
  only bounded below, at 45/s.
* `distinct FARs captured in 2 s: 4199431` = one address, `0x401407` = target + 2.
  The unfiltered AXI capture never saw any other frame. Not "errors everywhere".
* `stat=0x126D6601` read ~10–15 ms after the injection: SCRUB_DIAG = 0x6D →
  `start_error_correction` count 6, `error_correction_done` count 6 (3-bit wrap). The
  same bit on the test build (`11b`): 0x93 → 1 and 1. So the scrubber **corrects,
  completes, and corrects again** — at least 6 times in the first ~15 ms.
* `skip=0` in all 14 live samples: mark-and-skip never engages, i.e. the episodes are
  not write-less.
* 03 idx 126: `hw_cor_us=76`, `rehits=36`, `exact=0`; every later vector `det=0`.

**S2 — write-less livelock (`0x40150E w41 b5` and neighbours, 67 % BLIND).**
`16_loop40150E.log`:

* `stat=0xFF018F01`: SCRUB_DIAG = 0x01 → correction start/done counts 0, latency
  counter saturated. The algorithm never starts.
* `skip` alternates 0,0,1,1,1,0,0,0,1,1,0,0 with `sh=1` in 6 of the 7 `skip=0`
  samples: three write-less episodes → skip for 5.4 s → retry → skip … This is the
  §14.3 beyond-capacity signature, produced by a single-bit upset.
* `drops` 1–3 and `init=0` appear: golden re-inits happen in this state.

Consequence for the design: **captures per pass is the wrong quantity.** S1 produces
about one detection per visit of one frame; a legitimate 16-upset burst produces
more detections per pass than the storm does. What separates S1 from legitimate load
is that the scrubber keeps *writing* and the device never scans clean.

## 2. Design

`rtl/v1.8/scrubber_ip.vhd`, process `hit_storm_p`.

Counted quantity: **correction episodes that wrote** (`sh_busy` falling with
`ep_had_write` — the definition mark-and-skip already uses) **since the last clean
scan pass** (a complete sweep, start address to wrap, with no `detect_pulse`).

* count reaches `hit_storm_limit` → sticky `storm_fault` → port `self_fault`;
* a clean pass clears the count;
* `storm_fault` is ANDed (inverted) into `fecc_eccerror_filt`, next to
  `hold_correction` and `test_freeze`: no new episode starts, nothing more is
  written; scanning, heartbeat and the unfiltered AXI capture keep running;
* cleared only by the raw `reset` or `self_fault_ack`. Not by the watchdog soft
  reset (`core_reset`), not by itself. If the cause persists it is raised again.

State: one counter (0..limit), `pass_dirty`, `storm_fault`, and a one-cycle
`scan_wrap` strobe added to the scan driver. `detect_pulse` got a shadow signal
(VHDL-93: the out port cannot be read).

Why inhibit (the conservative option), behind the same generic: in S1 the scrubber's
own data path is suspect (frame readback through the same ICAP path returns
~`0xFFFFFFDB` on every word), so each further "correction" is a frame write computed
from garbage. Stopping costs nothing that is still working — the scrubber was already
blind to the rest of the device — and the mechanism is the proven `hold_correction`
gate, not a new one. The price: a false alarm stops correction until acknowledged.
Note the limit of the claim: `hit_storm_limit` writes have already happened by the
time the flag rises, and an episode in flight still finishes.

Why legitimate load does not count:

| load | why it stays below the limit |
|---|---|
| N simultaneous upsets (§14.2 A: 16 in 16 columns, first pass) | bounded writing episodes, then a clean pass clears the count |
| HOLD_CORRECTION re-capture every pass | error flag is filtered → no detect pulse, no episode; passes are clean |
| TEST_FREEZE | scan parked, no episodes |
| beyond-capacity livelock (§14.3) | episodes are write-less → not counted; mark-and-skip owns that class |
| campaign / soak injection | ≥ 65 ms apart over JTAG = ≥ 10 clean passes between corrections |

## 3. Threshold: `hit_storm_limit_c = 64` (package constant / generic, 0 = disabled)

Legitimate side, measured in the bench (the detector reports its count whenever a
clean pass clears it):

* existing checks, injected back to back with no idle pass between them: peak **26**;
* 16 frames upset at once (8 per column): **40**;
* single corrections with 200 µs gaps: 1, 6, 8.

The bench is harsher than silicon here: its device is 72 frames (75 µs per pass), the
checks follow each other within 10 µs so clean passes are rare, and a column-1 frame
takes ~10 write-backs to converge. On silicon a normal vector is `rehits=1` (148/150
campaign vectors) and §14.2 A corrects 16 upsets in the first pass, i.e. ~16.

Storm side: unbounded (S1 was watched for 12 s without a clean capture).

64 = 1.6× the worst bench figure, ~4× the silicon capacity case. Raising it only
costs latency.

Expected latency on silicon — **not measured**:

* if episodes run back to back as in the bench (one per ~84 µs): ~5–10 ms;
* if it is one episode per pass (3.3–6 ms): 0.2–0.4 s. The live samples favour this
  (`sh=0` in 13 of 14; back-to-back episodes would show `sh=1` more than half the time);
* hard lower bound from the logs alone: ≥ 6 episodes in ~15 ms.

Either way below the 1184 ms canary median, but "milliseconds" is not established.

## 4. Register map / ports

| what | where |
|---|---|
| sticky self-fault | **0x14 (CAPFLAGS) bit 3** — bits 18:3 read zero before; [2:0] and [23:19] untouched |
| acknowledge | **CTRL (0x0C) bit 14**: write 1 then 0. Level: the detector is held in reset while it is 1. Bits 0–13 were in use, 14 was free |
| interrupt / supervisor | `scrubber_wrapper.SELF_FAULT` (out, level, active high, sticky) |
| core | `scrubber_ip.self_fault`, `self_fault_ack`, generic `hit_storm_limit` |
| build switch | `scrubber_wrapper` generic `HIT_STORM_LIMIT_G` (default = package constant) |

`lib.tcl` reads `capf & 2` and bits 19–23 only, so bit 3 does not disturb the scripts.
The wrapper has a new port: the block design's module reference must be refreshed
(`update_module_reference`) before the next build; the output may be left unconnected.

## 5. What it does not cover

1. **S2, the 0x40150E cluster.** (The S2 signature is read from `0x40150E w41 b5`
   only; that `0x40158E w41 b5`, test-build `w44 b11` and s4g64 `0x001508` behave the
   same way is an assumption.) Its episodes are write-less, which is exactly the beyond-capacity livelock the detector must
   not alarm on. Mark-and-skip already catches it in RTL (`beyond_capacity`, a sticky
   register that is not exported; `skip_active` is live bit 3) but only after three
   episodes, ~2–3 s in `16_loop40150E.log` — slower than the canary. A separating
   criterion exists in principle (a write-less episode although a single-bit,
   ECC-locatable frame was seen is not a capacity limit) but I could not build a
   bench stimulus that fails without it, so it is not implemented.
2. DEAD class: scan stopped. Already alarms by heartbeat in 66 ms.
3. An episode that never ends, or a pass that never completes with the handler idle:
   no episode end, nothing counted. (The watchdog is also held off by `sh_busy` and
   by any injector request.)
4. A loop whose Frame-ECC event is filtered (masked or invalid FAR): no episode.
5. Damage to the detector itself or its inputs: `sh_busy`, `alg_icap_req_i`
   (`ep_had_write`), `detect_pulse`, the wrap strobe, the counter, the flag. A stuck
   wrap strobe with lost detect pulses clears the count for ever; the flag can be
   upset to 1 (false alarm, scrubbing inhibited) or held at 0. It is ~10 flip-flops
   in the same columns as the logic it watches. It complements the supervisor; it
   does not replace the canary.
6. False alarm by construction: 64 corrections with never one clean pass between
   them, e.g. a PS-side injector running faster than one upset per two passes.

## 6. Bench (`sim/core_tb`, `./build.sh`)

New section after the mark-and-skip check; DUT ports `hold_correction`,
`self_fault`, `self_fault_ack` are now connected; TB generic `HIT_STORM_G`.

* (a) storm stimulus — one upset that the engine restores after every write-back.
  Flag after **64 write-backs, 5.42 ms**; asserted to be 63..65. Then: no further
  write-backs for 1 ms, upset still present, flag sticky; acknowledge clears it and
  corrections resume; cause removed → corrected, flag stays down.
* (b) no flag from: all pre-existing checks; 16-frame burst (S=2 only, see below); an upset held under
  `hold_correction` for the storm time (5.42 ms ≈ 72 passes) then released;
  two even-multiplicity frames in one subgroup until mark-and-skip engages.
* (c) `GEN=-gHIT_STORM_G=0 ./build.sh` fails at (a): `FAIL: hit-storm NOT flagged -
  an upset re-detected and rewritten for 30 ms (355 write-backs) raised no self-fault`.

`build.sh`: default stop time 15 ms → 60 ms (the run is now 23.1 ms), optional `GEN`.

`run_matrix.sh`: S2G64, S4G64, S4G128 pass. The 16-frame burst is skipped (with a
`SKIP:` line) at S=4 — see the side finding.

**Side finding, not part of this change.** At S=4 (G=64 and G=128) the 16-frame burst
(single-bit upsets in frames 20–27 and 50–57) never comes clean: at 5.64 ms frame 52
is written back with 1206 wrong bits, frame 56 keeps its upset, and the scrubber
stops writing. Identical with `HIT_STORM_G=0` (same commit count, same timestamps),
so the detector is not involved — and it does not flag it either (the writing stops
long before the limit). The S=2 run corrects all sixteen. Related and older: in the
pre-existing cross-column check, column-1 frame 36 is first written back with ~1119
wrong bits and converges only after ~10 write-backs. Both are corrector behaviour in
the two-column bench geometry; whether they exist on silicon is open.

The storm stimulus is my model of S1 (upset back after every write). Silicon may
differ in micro-structure; §8 is the test that settles it.

## 7. Demonstrated vs not

| claim | status |
|---|---|
| flag rises on a writing loop, at the limit | bench |
| inhibit stops write-backs; sticky; ack; re-arm | bench |
| quiet on HOLD / beyond-capacity / existing checks | bench, S2G64, S4G64, S4G128 |
| quiet on a 16-frame burst | bench, S2G64 only |
| check fails with the detector disabled | bench, `HIT_STORM_G=0` |
| S1 on silicon produces counted (writing) episodes | **inferred** from one STATUS sample per log |
| latency on silicon | **not measured** |
| no false alarm in a 150-vector campaign / soak / replay | **not run** |
| synthesis, timing, AXI bit 3 / CTRL bit 14 path, wrapper port | **not built**; analysed with GHDL only |

Resource estimate — **a guess, not a report**: ~10 flip-flops (7-bit counter, two
flags, wrap strobe) and ~15 LUTs, no BRAM, no new clock domain.

## 8. Silicon test, once the board is free

Prod build (S2G64, `TEST_MODE_G` off) and test build, default limit 64.
`sf` = `([capf]>>3)&1`; ack = CTRL | 0x4000 then restore.

1. **False-alarm baseline.** `campaign_v3.tcl` (150 vectors) on both builds plus
   `replay.tcl 2 300` and the §14.2 A–H capacity set on the test build; read `sf`
   after every vector. Expect 0 everywhere except the known loop vectors.
2. **S1 latency.** `sup_known.tcl`-style, fresh board, `0x401405 w66 b3` ×20 on
   prod: after `inject`, poll `sf` as fast as JTAG allows (2.5 ms); record first
   `sf=1`. Expect 20/20, within one or two polls if episodes are back to back, at
   0.2–0.4 s if one per pass. Compare with the 1196 ms canary median.
3. **Inhibit.** After `sf=1`: SCRUB_DIAG start/done counts (STATUS[22:17]) must stop
   moving across 1 s; heartbeat (`sc`) must keep moving; `hits_in` still 36 (raw
   capture alive).
4. **Sticky / ack.** `ctrl 1/7/1` must not clear `sf`; ack clears it; with the bit
   still set it must return (expected, since §19.1 shows a soft reset does not heal).
5. **S2 confirmation.** `0x40150E w41 b5` ×20 on prod: expect `sf=0` in the BLIND
   trials (not covered), and log CAPFLAGS[2:0] + SCRUB_DIAG there — that is the
   evidence needed for the single-bit write-less criterion of §5.1.
6. A/B: same as 2 with `HIT_STORM_LIMIT_G => 0`: `sf` never rises.

## 9. Rev. 1.20 - counting rule reviewed, test limit added (campaign/2026-11-27_rev120)

Trigger: silicon follow-up 2026-11-27 step 2 - a staged 80-frame burst (x3, planted under HOLD, released) did
not raise the flag on r119d_test. One writing episode corrects every flagged frame of its 64-frame group, the
scan has ~51 groups, and the burst is followed by a clean sweep: at most ~51 (there: <= 32) episodes, limit 64.

Decision: the rule stays - **writing correction episodes since the last clean sweep**.
* It is the design intent (section 1: "keeps writing and never scans clean"). A burst is legitimate load and
  must not trip a sticky, correction-inhibiting alarm; the step-2 result is the rule working.
* A livelock never scans clean, so the count accumulates across sweeps: bench 17 (a)/(c) - a livelock at ONE
  writing episode per sweep (re-scan after the write clean, the next sweep dirty) flags at exactly the limit
  (16 / 64 write-backs). Silicon has flagged real self-upset loops at 128 ms - 2.24 s.
* Rejected: "writes per sweep window". A single-group livelock writes ~1x per sweep, so the threshold would
  have to be ~2 and every burst of > 2 upsets would raise the alarm. evidence.sh `r120_hs_sweepwin` (count
  cleared at every sweep end) misses the one-per-sweep livelock in 17 (a).
* Counting write-backs instead of episodes: same number for a livelock (one frame per episode), more false
  alarms for bursts. Not done.
Testability: generic `hit_storm_test_limit` (wrapper `HIT_STORM_TEST_LIMIT_G`, default 16), selected at run time
by `hs_test_sel` = CTRL bit 18, gated by TEST_MODE_G in the wrapper (production always counts to 64; the select
folds away). With the bit set, a staged burst over >= 16 distinct groups (columns) raises the flag; a burst over
<= 8 columns must not. Bench 17 (a)/(b) honour the test limit, 17 (d) shows no flag for > 16 spaced corrections
with clean sweeps between them; `r120_hs_notest` (limit ignored) FAILS 17 (a).
