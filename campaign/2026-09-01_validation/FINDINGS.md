# Validation round, 1 Sep 2026 — statistics, timing, capacity, real-data coverage

Purpose: replace hand-picked 12–28 injection claims with statistics, characterise
the timing, establish how many upsets can be handled *at once* and over what
window, and evaluate every code configuration against the **real** heavy-ion
upset distribution.

Build under test: `feature/param-2d-hardening` @ `4aa5208`+, WNS +1.12 ns,
core 1613 LUT / 1746 FF / 37 RAMB18.

---

## 1. Randomised campaign — 150 injections

> **Superseded (2026-09-03 review, §13.1).** This run's own log reads
> `detected=2, corrected=150`; the verdict did not require detection. The
> honest number is in §13.

Vectors generated from the **measured** device geometry (`vivado/campaign_vectors.tcl`,
seeded, reproducible): 147 distinct frames, 94 bottom-half / 56 top-half, words
0–100, random bit positions.

| pattern | what it exercises | n | corrected |
|---|---|---|---|
| `single` | 1 bit — horizontal Hamming path | 100 | **100** |
| `adj2` | 2 adjacent bits in one word — word field XOR-cancels, the defining 2-D case | 25 | **25** |
| `sep2` | 2 non-adjacent bits, same word | 10 | **10** |
| `adj3` | 3 adjacent bits (odd) | 8 | **8** |
| `adj4` | 4 adjacent bits (even) | 7 | **7** |
| **total** | | **150** | **150 (100 %)** |

The scan counter advanced across *every* injection (live-scan verification, 150/150).
Background census over 30 s before the campaign: 13–14 distinct FARs, all outside
valid configuration space, none in the scrubbed range.

### 1a. A false negative in the harness — the third of its kind

The first two runs of this campaign reported 142/150 and 139/150. Neither was real.
The quiet-check window opened *immediately* after the detection window, so the
legitimate single detection of the injected error was still latched and counted as
a recurrence. Evidence:

* every "failure" passed 3/3 on isolated retest (live **and** paused) — 24/24;
* pausing the scan during injection did not help (139/150) and failed on
  *different* vectors, ruling out an injector/scrubber write race;
* a probe that settles 500 ms before observing recorded **60/60 clean**, with a
  hit distribution of exactly zero — no stale captures, no dirty frames
  (`quiet_window_probe.log`);
* with the settle added, the full 150-vector set scores 150/150.

This is the third time in this project that a verification check, not the design,
was the thing at fault (after the scan-pausing rechecks and the watchdog's
init-dip check). The pattern is consistent enough to be worth stating as a rule:
**when a result is anomalous, instrument the instrument first.**

---

## 2. Timing (`timing.log`)

> **Superseded (§13.2).** The 3.3 ms sweep below is arithmetic on the frame
> rate; the measured revisit period was 2.127 s. Fixed in Rev. 1.10.

| quantity | value | how obtained |
|---|---|---|
| JTAG register read | **2.49 ms** | 200 reads timed — this is the instrument floor and bounds everything else |
| Golden initialisation | **≤ 8–9 ms** measured; ~3.3 ms by construction | first poll after the start kick already sees `init=1`, so the true value is below one JTAG round trip; 3251 frames × 101 words × 10 ns = 3.28 ms |
| Full device sweep | **~3.3 ms** (arithmetic), **< 9 ms** (bounded by the init measurement) | the frame counter advances > 100 counts/ms, faster than JTAG can sample without aliasing — see caveat |
| Correction latency | **80 µs** typical (9/20 samples); 11/20 read saturated | hardware µs counter, `STATUS[31:24]`, 4 µs/LSB |
| Detection latency | bounded by one sweep (~3.3 ms) | every frame is read once per sweep |

> **[2026-11-23 — superseded by §20.4]** Three correction-latency figures exist in this file
> and they are three builds read on the same `STATUS[31:24]` counter: 36 / 40 µs (29 August
> build), "80 µs typical" here (asynchronous read, 11 of 20 saturated), and 60 µs median / 88
> µs max (Rev. 1.15 night builds, per event). Quote the last one, with its revision.

**Caveats, stated rather than hidden.** The 8-bit frame counter increments faster
than the 2.49 ms JTAG floor allows sampling, so the delta-counter method aliases
(1/2/4/8/16 ms dwells all returned 104–142 counts) and cannot resolve the sweep
directly; the sweep figure rests on the init measurement plus arithmetic. The
correction-latency counter saturates at 255 × 4 µs = 1020 µs and is read
asynchronously, so it yields a typical value, not a distribution. Earlier builds
measured 36/40 µs on this counter; the merge-state rework added a pass over the
frame buffer, and 80 µs is consistent with read + merge + write + the group's
compare pass. A proper distribution needs the counter widened and latched
per-event — noted as future work rather than estimated.

---

## 3. How many upsets "at once", and what "at once" means

### The window
Two upsets are concurrent, from the corrector's point of view, only if both are
present when their group's compare pass runs. That window is **one sweep
(~3.3 ms)** plus the correction episode (~80 µs). Anything separated by more than
that is handled as two independent events.

### The capacity
The scarce resource is *the subgroup's vertical parity*, and only
**even-multiplicity** frames consume it:

* **odd multiplicity** (1, 3, … bits in a frame): the Frame-ECC syndrome locates
  the bit directly. No vertical parity involved, so these are unlimited — any
  number of frames, any groups, bounded only by throughput (~80 µs each).
* **even multiplicity** (2, 4, … bits): the word field XOR-cancels, so the frame
  must be reconstructed from its subgroup's parity. **At most one such frame per
  subgroup per window** — with S = 2, two per column, one per subgroup.
* different columns are independent groups and never interfere.

### Why this could not be fully staged on silicon
`capacity.log` and `cap2.log` show every multi-frame case correcting, including
ones theory says should fail — because **concurrency cannot be created with this
injector**. `isolation.log` shows why: the scan-pause bit gates only the scan
driver (`enable => not scan_pause`); the syndrome handler's compare pass and the
correction write are *not* gated. The injector's own ICAP read reveals the error
to Frame-ECC immediately, so it is corrected within microseconds — long before a
second JTAG injection (~65 ms) can land. Concurrent multi-frame upsets therefore
remain **simulation-verified only** (the closed-loop bench covers two frames in a
subgroup and four adjacent frames at S = 4), and this is a property of the test
harness, not a gap in the design. Staging it on hardware would need a gate on the
correction path, not just the scan.

---

## 4. Coverage against the real heavy-ion data (`coverage.py`)

Replay of the CERN 2018 (46,812 CLB upsets, 922 readback captures) and GSI 2019
databases through a model of each configuration. Unit = one upset-bearing frame
within one accumulation window.

**CERN 2018 — 32,691 upset-bearing frames**

| configuration | corrected | uncorrected | **mis-corrected** | coverage |
|---|---|---|---|---|
| none (no scrubbing) | 0 | 32,691 | 0 | 0 % |
| Frame-ECC only (SEM-like) | 31,598 | 895 | **198** | 96.66 % |
| vertical parity only | 29,353 | 3,338 | 0 | 89.79 % |
| **both (this design)** | 32,512 | 179 | **0** | **99.45 %** |

**GSI 2019 — 7,101 upset-bearing frames**

| configuration | corrected | uncorrected | **mis-corrected** | coverage |
|---|---|---|---|---|
| none | 0 | 7,101 | 0 | 0 % |
| Frame-ECC only | 6,993 | 106 | **2** | 98.48 % |
| vertical parity only | 4,900 | 2,201 | 0 | 69.00 % |
| **both** | 7,063 | 38 | 0 | **99.46 %** |

Three things worth drawing out:

1. **Single-bit ECC alone actively mis-corrects.** On odd multiplicities ≥ 3 the
   Hamming syndrome decodes to a position that is *wrong*, so the scrubber writes
   a new error into an already-damaged frame: 198 frames at CERN, 2 at GSI. The
   mixed code never does this — it either corrects or declines.
2. **Neither dimension is sufficient alone.** Vertical parity by itself is *worse*
   than ECC alone (89.8 % / 69.0 %), because it fails whenever two frames share a
   subgroup. The value is in the combination, and the numbers quantify it.
3. **The residual is the documented limit**: ≥ 2 errored frames in one subgroup
   needing the parity, with differing syndromes — 179 frames (0.55 %) at CERN.

> **[2026-11-23 — superseded by §20.1 and §20.4]** "The mixed code never does this" is wrong:
> a mis-correction by the mixed code was captured on silicon on 2026-11-23 (§20.1) and
> reproduced in simulation (§20.2, D2). The model in `coverage.py` has no mis-correction
> outcome for it. The percentages in the two tables are frame-level model figures on data that
> include masked dynamic bits and count zero-syndrome frames as corrected; see §20.4 before
> quoting them.

### Scaling to continuous scrubbing — the honest correction
Those figures use the **beam readback interval as the window: a median of 40.8 s**,
which is ~12,000× longer than our 3.3 ms sweep. They therefore describe a system
that scrubs only every 41 s, and are a *worst case* for one that scrubs
continuously. At the measured CERN CLB rate (0.907 upsets/s):

| sweep | λ (upsets per sweep) | P(≥ 2 in one sweep) |
|---|---|---|
| 3.3 ms | 3.0 × 10⁻³ | ~4.5 × 10⁻⁶ |
| 10 ms | 9.1 × 10⁻³ | ~4.1 × 10⁻⁵ |

and the coincidence that actually defeats the code — two even-multiplicity frames
in the *same subgroup of the same column* within one sweep — is far rarer still.
Under continuous operation at that flux the design's effective coverage is
essentially 100 %; the 99.45 % figure is the pessimistic bound.

> **[2026-11-24 — superseded by §21]** Neither figure is a coverage: on static bits and
> single-particle events the model of §21 gives 99.88 % of events at S = 2 (95 % interval
> 99.81–99.92), with 23 events undetected, against 96.81 % for ECC-only repair and 99.19 %
> for a SEM-like enhanced repair.

> **[2026-11-23 — superseded by §13.2 and §20.4]** This scaling uses the withdrawn 3.3 ms
> sweep (the pass is under 17 ms from Rev. 1.10) and a model that cannot represent an
> undetected or a mis-corrected frame. "Essentially 100 %" is not supported.

---

## 5. What remains unproven

* Concurrent multi-frame correction **on silicon** (harness limitation above;
  simulation-verified).
* A correction-latency *distribution* (counter saturates; needs widening).
* Direct measurement of the sweep period (needs a wider counter or a free-running
  timer readable over AXI).
* Everything here is single-device, room-temperature, injector-driven. Beam
  validation of the completed design remains future work.

## Artefacts
`campaign_150_final.{log,csv}` · `campaign_150_run1_harness_artifact.log` ·
`campaign_150_paused.log` · `quiet_window_probe.log` · `capacity.log` ·
`cap2.log` · `isolation.log` · `timing.log` · `coverage.py`
Scripts: `vivado/big_campaign.tcl`, `campaign_vectors.tcl`, `hits_probe.tcl`,
`capacity.tcl`, `capacity2.tcl`, `isolation.tcl`, `timing_char.tcl`, `retest.tcl`.

---

## 6. Test mode added (Rev. 1.9) — and what it bought

Two instruments were built in response to the limits hit above.

### `HOLD_CORRECTION` — CTRL bit 6
Withholds Frame-ECC error flags from the syndrome handler, so nothing is
detected, no episode starts, and nothing is written back; upsets **accumulate**.
Scanning continues and the golden store is untouched, so release is not
disruptive. This is the mechanism that was missing: scan-pause gates only the
scan driver, whereas the corrector is reached by the injector's own ICAP read.

Verified on silicon: **0 captures while held**, normal correction after release
(`conc.log`). All seven staged multi-frame cases then corrected — 2 odd frames
in a subgroup, 2 even frames in different subgroups, 2 even in the *same*
subgroup, 4 odd in one subgroup, 1 even + 3 odd, 8 odd across four columns, and
2 even per column across two columns.

### 32-bit instrumentation — CTRL bits 10:8 select, read at `0x1C`
Select 0 keeps the historical `CAP_SYN` layout, so every existing script is
unaffected. Selects 1 and 2 (`us_timer`, `frames_ctr`) give the measurement the
8-bit counter could never provide, because it wraps faster than JTAG can sample:

> **985–986 frames/ms → 1.01 µs/frame → full device sweep (3251 frames) = 3.30 ms**

against 3.28 ms predicted from 101 words at 100 MHz. This replaces the estimate
in §2 with a direct measurement, and it fixes the number that matters most: the
sweep period is both the detection bound and the coincidence window of §3.

### Honest status of the remaining counters
`det_ctr`, `cor_ctr`, `t_det`, `t_cor` (selects 3–6) infer their events from the
capture flag and the `SCRUB_DIAG` done-counter. Both are ack- and mode-dependent
and they do **not** track reliably — staged runs reported 0–1 corrections where
N were expected, while the same runs demonstrably corrected every frame. They
need dedicated single-cycle pulses exported from `scrubber_ip` at syndrome-store
and at `error_correction_done`; that is a small, well-defined change and the
correct next step. Until then they are documented as unvalidated and detection
accounting should use captures with periodic acknowledgement.

Consequently the concurrent-capacity question of §3 is **still not settled**:
the staging mechanism now exists and works, but the instrument that would count
what happened during a staged episode does not yet. The prediction to test, once
the pulses exist, is unchanged — odd-multiplicity frames unlimited, even-
multiplicity frames one per subgroup per sweep.

### Also learned
The capture path is single-entry and **sticky**: a background event latches and
blocks later captures until acknowledged. Any observation loop must ack on every
poll; loops that ack only after a hit will silently miss detections. This
explains an anomaly in an earlier probe and is worth stating in the TRM.

Build: WNS **+1.358 ns** with both facilities in, core unchanged in function.

---

## 7. Counter fix attempt — resolved partly, and one item honestly still open

### Fixed: the pulses now come from the source
`scrubber_ip` exports two single-cycle pulses (`detect_pulse`, `correct_pulse`)
instead of the AXI block inferring events from `ecc_captured` and the
`SCRUB_DIAG` done-counter. Wiring verified end to end
(`scrubber_ip` -> `scrubber_wrapper` -> AXI interface).

### Still open: the detect/correct counters do not count
Three attempts, each rebuilt and measured on silicon:

1. sample `fecc_eccerror_filt` on the rising edge of `SYNDROMEVALID` — counted
   almost nothing (0-3 where N expected);
2. latch the flag anywhere within the pulse, emit on its falling edge — same;
3. sample at exactly the handler's own point (`sv_d`, i.e. the delayed valid,
   which is what `syndrome_handler` line 254 tests) — still zero.

Meanwhile the same build passes the stress campaign **28/28**, so detections and
corrections are certainly happening; only the pulse fails to observe them. The
background `0x001C02` capture that the capture path reports is correctly *not*
counted — it is a masked/invalid frame and the validity filter excludes it — so
that particular zero is right.

**Next step, and the reason to stop reasoning:** three hypotheses about signal
timing have now been wrong in a row. The correct move is to put an ILA on
`fecc_syndromevalid`, `fecc_eccerror`, `fecc_eccerror_filt`, `detect_pulse` and
`error_correction_done` and *look* at the relationship, exactly as was done for
the correction-path races and the watchdog. Everything else in this project that
was resolved by measurement had first survived a run of confident wrong guesses;
this one has earned the same treatment rather than a fourth guess.

### What the instrumentation does deliver
`us_timer` and `frames_ctr` (selects 1 and 2) work and are the source of the
sweep measurement in §6 — 985-986 frames/ms, full sweep **3.30 ms**, matching
the 3.28 ms arithmetic. Those are the numbers the timing and coincidence-window
claims rest on, and they are sound.

### Consequence for the capacity question
Unchanged from §6: the staging mechanism (`HOLD_CORRECTION`) works and is
verified, but the counter that would measure what happens inside a staged
episode does not, so concurrent capacity remains **measured only indirectly**
(via capture polling, which showed every staged case correcting) and the
even/odd multiplicity prediction is still unconfirmed on silicon.

Build with all of the above: WNS +1.078, stress 28/28.

---

## 8. Digging into the counters — what the five-way probe found

Rather than a fourth retiming guess, `scrubber_ip` was given a probe counting
**five candidate conditions at once**, so the silicon could say which is true:
raw ECCERROR at the SYNDROMEVALID edge / one cycle later, the same two for the
*filtered* error, and `error_correction_done`. One build, five hypotheses.

### Result

```
                       raw@edge   raw@d    filt@edge  filt@d  corr_done  frames
idle (fresh)             61953    61953        0        0        0       524719
idle +1 s                61953    61953        0        0        0      1594089
after 1 injection        61953    61953        0        0        0      1615917
  +1 s                   61953    61953        0        3        1      2131046
after 10 more           123909   123909        3        3        1      2888629
```

Three things fall out of this, and two of them matter more than the counter.

**1. `raw@edge` and `raw@d` are identical.** ECCERROR spans both sampling
points, so the three failed retimings were never a phase problem. The filter is
what gates the pulse, not the phase.

**2. The background artifact rate is ~12 % of frames read** — 61,953 raw ECC
events per 524,719 frames, not the "one or two a second" the capture path had
suggested. The validity filter correctly rejects essentially all of them (the
2026-08-29 census showed they decode outside configuration space), which is why
`filt` stays near zero. The design is behaving correctly; our *picture* of the
background was wrong by three orders of magnitude, because we had only ever
counted it through a register that shows one event at a time.

**3. The capture register is therefore a poor instrument.** It is single-entry
and sticky, and with 12 % of frames raising a raw event it is almost always
occupied by an artifact. In the landing test below, `capture_seen` was 0 for
**all 16** injections — not because nothing happened, but because the register
never had room to show it.

### The consequence for our claims — stated plainly
A campaign verdict of "no recurring capture at frame+2" is satisfied by three
different situations: the error was corrected, the error was never planted, or
the capture register was busy. It cannot distinguish them. What it *can* still
do is catch a **persistently broken** frame, because such a frame re-triggers
every sweep and eventually wins the register — which is exactly how the watchdog
defect was found (46 captures on one frame).

So the honest restatement is:

> The 150/150 campaign demonstrates that **no injected frame was left
> persistently in error**. It does not, by itself, prove that 150 errors were
> planted and individually corrected.

That is a weaker claim than §1 made, and §1 should be read with this caveat.
The 2-D correction results that rest on *observed* detections (the stuck-frame
diagnoses, the ILA-captured episodes, the closed-loop bench) are unaffected.

### Injection landing rate
Measured with the filtered-detection counter, injecting into distinct valid
frames: **live 3/10, scan-paused 2/10, corrector-frozen 0/10** (`landing2.log`),
and 5/16 in the first run. Either the injector plants only ~25 % of the time, or
the filtered-detection counter under-counts for the same reason the pulse did.
These two cannot be separated with black-box counters — which is precisely the
boundary reached below.

### Where this stops, and why
Four build-and-measure cycles have now been spent on this counter. The evidence
says the remaining unknown is the *timing relationship between `attr_r`,
`masked_hit` and the error flag* — `attr_r` is registered from `fecc_far`, so
the filter is only valid in a narrow window, and both the pulse and possibly the
handler see it differently than assumed. That is a waveform question. The next
step is an ILA on `fecc_syndromevalid`, `fecc_eccerror`, `attr_r`, `masked_hit`,
`fecc_eccerror_filt` and `detect_pulse` — five signals, one capture, and it
settles both the counter and the landing rate at once.

Every other timing question in this project (the correction races, the frame
attribution identity, the watchdog) was settled that way after a run of
confident wrong guesses. This one has earned the same treatment.

---

## 9. The waveform — the counter was right all along

ILA on `fecc_syndromevalid`, `fecc_eccerror`, `fecc_eccerror_filt`, `masked_hit`,
`detect_pulse`, `attr_r` and `fecc_far`, triggered on a raw ECCERROR rising edge
(`ila_filter.csv`, 4096 samples ≈ 41 µs).

```
idx   sv err filt mask dp    attr_r    fecc_far
511    0  0   0    1   0    0001c00   0001c01
512    1  1   0    1   0    0001c00   0001c02   <== trigger
513    0  1   0    1   0    0001c01   0001c02
...    (err stays high, mask stays high, filt stays 0)

over 4096 samples: sv=40  err=3584 (87%)  filt=0  masked_hit=3684 (90%)  detect_pulse=0
samples with err=1 AND masked_hit=0 : 0
```

### What this shows

1. **`fecc_eccerror` is a LEVEL, not a per-frame pulse.** It sits high for 87 %
   of the window. Every retiming hypothesis assumed a pulse; none of them was
   the problem.

2. **The window is the invalid region.** `fecc_far` runs 0x1BA8 → 0x1BA9 →
   0x1C00 → 0x1C01 → 0x1C02 — column 56, past the last valid column (55), which
   is exactly the archived `0x1C02` artifact address. ECCERROR is permanently
   asserted while the readback traverses that region.

3. **The validity filter is doing precisely its job.** `masked_hit` is high
   throughout, `fecc_eccerror_filt` is zero throughout, and there is **not one
   sample** in 4096 where a raw error passed the filter. `detect_pulse`
   correctly never fires.

### Consequence: two earlier conclusions were wrong, and the counter was not

* The "~12 % of frames raise a raw ECC event" reading in §8 is **withdrawn**.
  It is not 12 % of frames scattered across the device; it is a *contiguous
  invalid region* where the level sits high and which the scan crosses once per
  sweep. The count was real, the interpretation was not.
* The detect/correct counters are **correct and working**. Four retimings were
  chasing a bug that did not exist. When a genuine valid-space error occurs the
  counters do register it — as they did after the one injection that landed in
  §8 (`filt@d = 3`, `corr_done = 1`).

### What that leaves open — and it is a better question
If the counters are sound, then the zero detections during staged injections
mean those injections **genuinely did not plant an upset**. The landing-rate
measurements (5/16, then 3/10 live, 2/10 paused, 0/10 frozen) are therefore
measurements of the *injector*, not of the instrument. The open question moves
from "why doesn't the counter count?" to **"why does the injector plant only
~25 % of the time?"** — which is a far more consequential question, because it
is the tool every campaign in this project has relied on.

That also sharpens §8's caveat rather than removing it: campaign verdicts still
cannot distinguish corrected from never-planted, and now we have direct evidence
that never-planted is common.

### Next step
Probe the injector itself: ILA on the fault-injection channel's arbiter request
and grant, the ICAP write path and the injector FSM state, during a sequence of
injection commands. The question is whether it loses arbitration, aborts, or
completes a write that does not take effect.

---

## 10. Why injections don't land: the scan loop owns the ICAP

### The measurement that settles it
`STATUS` bit 4 (`ICAP_FREE`, new) reports when no scrubber client is requesting
the configuration port:

```
ICAP free while scanning normally  :  0 / 20 samples
ICAP free with TEST_FREEZE asserted: 20 / 20 samples
```

**The 2026 continuous-scan loop holds the configuration port 100 % of the time.**
The fault injector requests it, never wins a grant, and its Start is silently
dropped. Nothing reports the failure.

This explains the whole chain of anomalies:

* landing rate ~25 % from JTAG, and unchanged by the busy/synced handshake;
* the 2021 **PS application** (`injector_ap.elf`) also plants nothing today
  (`psrun.log`: `filt_det=0`, its own `ECC_far`/`ECC_SYNDROME` globals read 0) —
  so the fault is not in how we drive the injector from Tcl;
* and why that same application *worked* in 2019-21: there was no scan driver
  then. The scrubber was reactive, so the port was usually free. **The 2026
  continuous-scan loop — the feature that made the core autonomous — is what
  broke the injector.**

### What was added
`TEST_FREEZE` (CTRL bit 7) withdraws *every* scrubber ICAP request — parity
calculator and correction path both — parks the scan driver, and withholds error
flags. `ICAP_FREE` (STATUS bit 4) is the handshake: assert freeze, poll until
the port is free, inject, release. The golden store is untouched, so releasing
is not disruptive.

### Status: the port is freed, but injections still do not land frozen
`fc2.log`, single frame 0x001200, capture path (independent of the debug mux):

```
baseline            : 0 target captures
PLAIN injection     : 1 target capture   <- landed and was corrected
FROZEN injection    : 0 target captures
```

So freeing the *arbiter* is necessary but not sufficient. The likely remaining
piece: withdrawing requests does not make the ICAP **controller** desync and
hand over the physical port, so the injector receives a grant while the
controller still owns `ICAPE2` and its writes go nowhere. The freeze needs to
drive the controller to a desynced/released state and report that, rather than
merely dropping the arbiter request.

### Why this matters beyond the test harness
Two of this project's claims depend on it:

* every 2026 campaign verdict rests on injections that we now know land
  perhaps a quarter of the time — §8's caveat is not academic;
* and it is a genuine design observation, not only a bench artifact: a
  continuously scanning scrubber starves every other ICAP client. Any system
  that also needs the port (partial reconfiguration, an external scrubber, a
  readback service) will hit exactly this. The arbiter has priorities but the
  scan loop simply never yields, and nothing in the design reports the
  starvation.

### Next step
Extend `TEST_FREEZE` to force the ICAP controller through a desync and expose
"physically released" in `ICAP_FREE`, then re-measure the landing rate frozen vs
plain. That is the one change needed to make the injector deterministic, and
with it the concurrency experiments of §3/§6 finally become possible.

---

## 11. Mid-correction fault injection (freeze the state, inject, resume)

Goal: plant a bit flip *while a correction episode is in flight*, so the
scrubber's response to a second upset arriving mid-repair can be observed.
That needs the machine to stop exactly where it stands, the configuration port
to become usable by the injector, and the machine to resume from the same state.

### 11.1 Why the first two attempts failed

**Attempt 1 — `TEST_FREEZE` alone (withdraw the scrubber's ICAP requests).**
The injector was granted the port (`busy` 0 -> 1) but never completed. Probe
`freeze_pr.log`:

```
=== C. TEST_FREEZE only (bit7) ===
  before Start     busy=0 free=1 idle=0
    during Start   busy=1 free=1 idle=0     <- injector granted
  after Start      busy=1 free=1 idle=0     <- and stuck there forever
```

**Attempt 2 — split clock domains** (`icap_ctrl`/`icap_arb` on a free-running
`clk_free`, decision logic on a gated `scrub_clk`). Same hang, plus the frame
counter kept advancing during a freeze.

Root cause, from `icap_controller.vhd`: withdrawing a channel's `arb_request`
makes the arbiter re-select immediately, so that channel's `stop` line stops
being muxed into the controller. The controller is left in
`READ_FRAMES_SEQUENCE_S`, which only exits on `stop_command = '1'`. It therefore
keeps running - now against the *new* owner's frame address - and never returns
to `SYNCED_S`, so the injector waits on a port that never comes back.

### 11.2 The fix: an ordered hand-off

`freeze_handoff_p` in `scrubber_ip.vhd`, on `clk_free` so it still sequences
while the core clock is gated:

1. `test_freeze` asserts `tf_stop` -> `stop` is ORed onto both scrubber
   channels **with their requests still up**, so the stop actually reaches the
   controller: `READ_FRAMES_SEQUENCE_S -> STOP_SEQUENCE_S -> SYNCED_S`.
2. Wait for `icap_busy = '0'` (controller parked in `SYNCED_S`).
3. Only then assert `tf_release`, dropping the requests so the arbiter can hand
   a *synced and quiet* port to the injector.

`ICAP_FREE` (STATUS bit 4) now means "released **and** parked", which is the
condition the injector actually needs. Build: WNS +1.241, no new resources.

### 11.3 The freeze is real

`freeze_mp.log` §A - freeze with no injection at all:

```
running: sc=206 free=0
frozen:  handoff=1 sc 183 -> 183 -> 183  (deltas 0, 0)
         init=1 (golden store survived)
thawed:  sc 233 -> 188 (delta 211)
```

800 ms frozen with zero configuration-port activity, `parity_initialized`
intact, and normal operation on release.

> Note: `scan_counter` counts SYNDROMEVALID edges in the **AXI** domain, so it
> is only a freeze witness when nothing else is driving the port. It moves
> during a frozen *injection* because the injector's own readback drives it.
> An earlier run misread this as a failed freeze.

### 11.4 Mid-correction injection works

`freeze_mp.log` §B - a correction episode staged and held with
`HOLD_CORRECTION`, then frozen, then a **second** upset planted in the same
frame while the first repair is in flight:

```
staged upset detected under HOLD_CORRECTION: 1
frozen mid-episode: free=1 init=1
after release: captures at frame = 1  init=1
```

The second flip lands, the episode resumes from its exact state, and the golden
store is not disturbed. This is the capability that was missing.

### 11.5 Freezing is *required*, not merely convenient

Paired frozen/plain trials on the campaign vectors (`freeze_mf2.log`):

| mode | detected |
|---|---|
| frozen | 6 / 20 |
| plain  | 1 / 20 |

> **Superseded by §12.6 and §13.** Both arms were measured with a 1200 ms
> window on vectors 39% of which were unreachable. On reachable vectors with an
> adequate window, plain injection lands as well as frozen (§12.5, §13.3).
> Freezing is required for *mid-correction placement*, not for planting.

### 11.6 The residual misses are deterministic, and are not the freeze

Repeat trials show a clean split - never a mixed result (`freeze_md.log`,
`freeze_th.log`):

```
0x40110C  w30   1 1 1   3/3        0x40109C  w55   0 0 0   0/3
0x40110C  w61   1 1 1   3/3        0x401022  w41   0 0 0   0/3
0x001603  w32   1 1 1   3/3        0x400E18  w54   0 0 0   0/3
0x4019A0  w66   1 1 1   3/3        0x400102  w61   0 0 0   0/3
```

Factorial sweep (`freeze_fa.log`) separates the two candidate causes:

* **word index is irrelevant** - 18/18 words 0..100 land in a good frame;
  `0x40110C` lands at both word 30 and word 61;
* **frame address decides** - and it is not the device half. FAR bit22 = 1 is
  fine (`0x40110C` -> captured at `0x40110E`, the same +2 readback offset as the
  bottom half), so an earlier "top half is broken" reading was wrong.

Three further measurement artifacts were found and corrected:

1. **Observation window.** At 1200 ms several vectors read as misses that are
   3/3 at 2500 ms. The 150/150 campaign's longer settle was load-bearing.
2. **The "undo" injection was planting fresh errors.** The scrubber corrects the
   upset within ~80 us, so re-injecting the same XOR mask to "clean up" created a
   *new* fault and polluted the following trial.
3. ~~`sep2`/`adj2` masks are invisible to this detector by construction.~~
   **Retracted 2026-09-03 (§14.1).** Two bits in one word are *visible*:
   `ECCERROR=1, ECCERRORSINGLE=0`, captured at 4-5 ms and corrected. The
   "invisible" inference came from vectors that were in unreachable columns.
   What is true is that the ECC cannot *locate* an even-multiplicity error;
   that is the vertical parity's job, and it did it. Four adjacent bits gave no
   capture at all.

### 11.7 What this changes

§8's caveat - that a campaign verdict cannot distinguish *corrected* from
*never planted* - is now addressable: with the hand-off, "planted" is
deterministic per frame, so a non-detection is a property of the frame, not of
the injector. The concurrency-capacity experiments of §3/§6 are unblocked.

**Still open:** enumerate which frame addresses are injectable and cross-check
that set against the measured valid-frame map, so that campaign vectors are
drawn only from frames known to be reachable.

### 11.8 Scripts

`vivado/midproof.tcl` (freeze proof + mid-episode injection),
`vivado/factorial.tcl` (word vs frame separation),
`vivado/missdiag.tcl` and `vivado/tophalf.tcl` (determinism, both halves),
`vivado/midfinal2.tcl` (paired acceptance), `vivado/farcheck.tcl` (capture-FAR
offset), `vivado/probe.tcl` (arbiter/injector handshake).

---

## 12. The injectable-frame map

§11.6 left one thing open: injection outcome is deterministic per frame, but
which frames? Answered by sweeping the FAR space with the frozen injector.

### 12.1 Method

One frozen single-bit injection per frame, 2500 ms observation, verdict =
capture at FAR+2. Two shortcuts were tried and rejected:

* **Batching** 4 frames per freeze cycle. Two frames with a known 3/3 verdict
  read as 0 in a batch - with the corrector free *and* with it held under
  `HOLD_CORRECTION`. Abandoned; per-trial costs ~4 s, so a 244-point grid is
  ~15 min anyway.
* A **1200 ms** window. Several frames read 0 at 1200 ms and 3/3 at 2500 ms.
  This alone accounts for most of §11.5's low absolute numbers.

`vivado/injmap2.tcl` (sparse grid, 228 points), `vivado/injmap3.tcl` (every
column 0..60 x 2 minors x 2 halves, 244 points, plus no-injection controls).

### 12.2 Result: injectability is a function of the FAR column alone

Uniform across minors and (almost) across halves:

```
columns  18-27, 34-55   injectable, both halves
columns   0-17, 28-33   never injectable
column       56         FALSE POSITIVE - see 12.3
columns  57-60          beyond cols_per_row_c = 56; excluded
```

`half=1, cols 43-55` came back 0 in one of four sweeps - a minor-dependent soft
spot, so those columns are used in the bottom half only.

This **matches the previously measured device map** (top columns 18-55) and adds
a detail that map did not have: the **28-33 gap**.

### 12.3 Columns >= 56 are an artifact, not a discovery

The sparse sweep reported columns 56/58/60 as 36/36 injectable, which would put
real frames outside the configured `cols_per_row_c = 56`. Control trials - the
identical freeze/thaw sequence with the **injection step skipped**:

| col | injected | control |
|---|---|---|
| 20, 24, 40, 52, 55, 58, 60 | 1 | **0** |
| 56 | 1 | **1** |

Column 56 fires with nothing planted. It is the out-of-device artifact region
(`0x001C02` is already in `masked_frames_c`); it raises ECC events on its own,
so a capture at FAR+2 there proves nothing. Columns 57-60 have clean controls
but sit outside the configured scan geometry, so they are excluded from vectors
pending a separate check.

### 12.4 The map predicts the earlier results

Applied to the 20 frozen trials of §11.5, the column rule alone predicts
**18/20** outcomes. Both mismatches are `half=1` in the 43-55 band - exactly the
soft spot the sweep independently flags.

Applied to the old vector file: only **92 of 150** vectors (61%) sit in
injectable columns, and 50 are `sep2`/`adj2` masks that the ECC capture flag
cannot see by construction. Unreachable columns used: 1-16 and 28-33.

> **[2026-11-23 — superseded by §14.1]** Remnant of a claim retracted in §14.1 and left
> standing here: two-bit masks are *detected* by the frame ECC (`ECCERROR` without
> `ECCERRORSINGLE`). The 50 `sep2`/`adj2` vectors were unseen because of their columns, not
> their masks.

### 12.5 Corrected vectors, and the acceptance run

`vivado/gen_vectors.py` emits `campaign_vectors_reachable.tcl`: 150 single-bit
vectors drawn only from injectable columns, minors capped at 31.

Paired acceptance on those vectors, 2500 ms window (`reachable_acceptance.log`):

| mode | before (old vectors, 1200 ms) | after |
|---|---|---|
| frozen | 6 / 20 | **29 / 30** |
| plain  | 1 / 20 | **29 / 30** |

Both misses were at minor 34-35. A CLB column holds 36 frames, so that is the
top boundary of the minor range; the generator now caps minors at 31.

### 12.6 What this settles

The §8 caveat is closed. A campaign verdict on these vectors distinguishes
*corrected* from *never planted*, because "planted" is now a known property of
the target frame rather than a coin flip. The concurrency-capacity experiments
of §3/§6 can be run on `campaign_vectors_reachable.tcl` and their non-detections
read as real.

Note that plain (unfrozen) injection also reaches 29/30 once the vectors are
reachable and the window is long enough. Freezing remains **required** for
mid-correction work - placing an upset at a chosen point inside a repair - but
it is not required merely to plant one.

---

## 13. After the review: honest numbers, a 600× scan bug, and the freeze cleared

Executing `REVIEW_2026-09-03.md` in order. Every item below is on silicon with
the recovery word (`CAPFLAGS[23:19]`: watchdog-fire parity, `init_drops`,
`handoff_timeout`, `tf_release`) added in this round so that re-inits and
watchdog resets are no longer invisible.

### 13.1 The 150/150 campaign, re-run with a verdict that requires detection

`vivado/campaign_honest.tcl`: a vector passes only if it is **detected** (first
capture at FAR+2 within 2.5 s), **corrected** (≤1 further capture in 800 ms of
free scanning after a 300 ms settle), **clean** (`init` stayed 1, `init_drops`
unchanged), and **no watchdog fire**. Plain injection, reachable vectors.

| scan | detected | corrected | clean | PASS | detection latency (median / max) |
|---|---|---|---|---|---|
| linear (Rev. 1.9) | 147/150 | 147/150 | 150/150 | **147/150** | 2013 ms / 2133 ms |
| geometry-aware (Rev. 1.10) | 148/150 | 147/150 | 149/150 | **147/150** | **5 ms / 8 ms** |

Failures, both runs: `0x40111E` (col 34, minor 30) and `0x001B1C` (col 54,
minor 28) never detected — those columns have 30 minors in the geometry table;
the generator capped minors at 31 instead of using the table (fixed: per-column
count minus 2). On the fast scan one further vector, `0x401498`, was detected,
then re-captured 37× and `init_drops` went +1: a golden re-init while the error
was present — the §5 signature, caught by the new verdict, once in 150.

So the correct statement for the thesis is **147/150 detected and corrected with
no golden re-learn**, with the three exceptions named. Not 150/150.

> **[2026-11-23 — superseded by §20.4]** Read this verdict as "detected, and not re-captured
> in 0.8 s; not read back" (147 / 150 = 98.0 %, 95 % CI 94.3–99.6 %). The 5 ms / 8 ms latency
> is the host poll floor, not a measurement: "within one pass, under 17 ms". The term "no
> watchdog fire" cannot fail (§20.3). 44 of these 150 vectors are in columns 19–24, later
> found unsafe to inject (§18.6).

### 13.2 The scan was walking 2.1 million addresses that do not exist

While characterizing post-thaw recovery (13.3) every top-half frame was detected
5 ms after thaw and every bottom-half frame ~2030 ms after. A full timeline of
captures with one upset held (`period_linscan.log`) showed the same frame
revisited every **2.127 s ± 3 ms**, with a burst of out-of-device artifacts
(column 56, then columns 191/444/697/966 ≈17 ms apart — 250 columns × 64 frames
× 1.01 µs) at each wrap.

`scan_driver_proc` stepped `scan_group_addr` by 128 linearly from `0x000900` to
`0x401BA9`. On this part that passes through column indices 56–1023 and row
indices 1–31 of the top half before reaching `0x400000`: ~32,800 groups × 64
frames ≈ 2.1 M readbacks per pass, of which 3251 are real. The "3.30 ms sweep"
in §2 and in the TRM was 3251 × 1.01 µs — correct arithmetic on a false premise.

Fix (Rev. 1.10, ~10 lines): when the stepped column field exceeds
`cols_per_row − 1`, jump to the other half. Pass ≈ 94 × 64 × 1.01 µs ≈ 6 ms by
construction, <17 ms measured (`period_geomscan.log`: re-captures on every
JTAG poll). Detection latency in 13.1 dropped from 2013 ms to 5 ms median.

Consequences: every latency, coincidence-window and "upsets per sweep" figure
derived from 3.3 ms was ~600× optimistic for Rev. ≤1.9 and is approximately
right for Rev. 1.10. The §8 "scan loop owns the ICAP" finding was a symptom of
the same bug: the port was busy reading nothing 99.8% of the time. The column-56
background burst is gone.

### 13.3 Post-thaw recovery: clean (review item 2 retired)

`thaw_char.log`. Freeze/thaw with nothing planted, ×5: scan resumes in 2–4 ms,
`init_drops` +0, watchdog parity unchanged. Freeze, inject, thaw, ×8: every
upset **corrected**, +0 drops, no watchdog. Thaw into `HOLD` then release, ×8:
same. The ~2 s latencies that prompted the review's concern were 13.2, not a
recovery path. §11.4's "resumes from its exact state" stands, now measured.

One script bug found on the way: the capture-ack proc wrote a bare `CTRL=0x1`,
silently dropping `HOLD_CORRECTION` on the first ack. That made HOLD look
broken (`period3.tcl` before the fix: upset seen at pass 1 and 2, gone at 3).
`lib.tcl` now preserves the CTRL base on ack; HOLD holds indefinitely (8/8
passes over 16 s).

### 13.4 The injector lands exactly one upset per grant

`pair_geomscan.log`, on the fast scan so trials cannot contaminate each other:
two injections in one freeze, four pairs × four variants (45 ms gap, wait for
`busy=0`, 300 ms gap, reversed order): **the first lands, the second never
does, 15/16.** This is what the batching attempt in §12.1 was seeing. Cause is
inside `fault_Injection.vhd` (a second `Start` under the same grant is not
honoured); not root-caused this round.

**Resolved the same day** (`pair_variants.log`, `pair_reqfirst.log`): it is the
*protocol*, not the FSM. Writing request (CTRL bit 1) and start (bit 2) in the
same AXI word works for the first injection after a hand-off and fails for later
ones; raising request first and start ~20 ms later lands both, 16/16 across all
gap/order variants. A desync pulse between injections also works; toggling
`icap_ready` does not. `lib.tcl`'s `inject` now does request-then-start. The
hold-and-re-freeze method below remains the way to plant N upsets without any
being repaired in between.

Procedural method, verified (`multi.tcl`): thaw into `HOLD` between injections and
re-freeze with HOLD kept — one hand-off per upset. **N = 2, 3, 4, 6, 8 upsets
planted and all seen while held, 8/8.** On release, N−1 are corrected within the
first pass and the last one within 2–4 s (`multi_stuck.log`), for every N. The
concurrency-capacity experiments of §3/§6 are unblocked with this method; the
2–4 s tail on the last upset is a real property of the concurrent path and is
the next thing to look at with an ILA.

### 13.5 Geometry, closed

`geom_probe.log`. Columns 28–33 (both halves) and bottom 0–17, which the
geometry table lists with 36 minors: injection under `HOLD` with every FAR
collected for 3 s produces **no capture anywhere** — not at FAR+2, not nearby.
The frames read back with valid ECC and the injector's write does not take (or
takes without ECC effect). Either way: not injection targets. Excluded.

Columns 56–64: "injected=1, control=0" on the new scan for all nine — but the
scan no longer visits them, so those captures are the injector's *own readback*
of out-of-device addresses tripping FRAME_ECCE2, not a planted-and-scanned
error. §12.3's column-56 verdict stands with that mechanism now identified.

### 13.6 Housekeeping from the review

`vivado/lib.tcl` (shared board library: hand-off *asserted* by `freeze`, DAP
recovery in `select_arm`, CTRL-preserving ack); `handoff_timeout` sticky;
`scan_counter`/`frames_ctr` comments corrected (they count port activity from any
client); §11.5 marked superseded in place; TRM revision table, register map and
sweep section rewritten (Rev. 1.10); `gen_vectors.py` uses the per-column minor
table.

### 13.7 Closing the review list

* `TEST_MODE_G` generic on `scrubber_wrapper` (default true). With it false the
  BUFGCE is not generated and the three test bits are tied off; out-of-context
  synthesis of the wrapper confirms **0 BUFGCE / 0 BUFG** cells
  (`prod_synth_testmode_off.log`, `prod_util_testmode_off.rpt`: 2911 LUT,
  2577 FF, 20 BRAM). The 2021 standalone `scrubber_ip_wrapper.vhd`, untouched
  since import, had been uncompilable since `clk_free` was added; fixed.
* Rev. 1.10 test build: WNS +0.223. Freeze/thaw ×5 and freeze-inject-thaw ×8
  all clean at 5 ms (`thaw_char_rev110.log`); `campaign_honest.tcl` on 40
  vectors from the per-column-table generator: **40/40** detected, corrected,
  clean (`campaign_honest_rev110_40.log`).
* Thesis (new chapter, 69 pp.), defense deck (23 slides), Greek thesis (new
  chapter, 20 pp.) and TRM (Rev. 1.10) carry this round.

Still open: the 2–4 s tail on the last of N concurrent upsets (ILA); the
concurrency-capacity campaign itself; a remote for the repository.

---

## 14. Concurrency capacity — the breaking point, measured

The experiment §3 and §6 could not run. Method: one hand-off per upset under
`HOLD_CORRECTION` (§13.4), release, watch 6–8 s with the live core word
(`core_live`, Rev. 1.11: `wd_fires`, handler busy, algorithm/pcalc request and
grant, ICAP busy, init/poisoned, scan state — readable over AXI at ~10 ms).
Geometry of the build: group = column, S = 2 subgroups (minor mod 2), G = 64.

### 14.1 First, a retraction: two-bit upsets are visible

`precheck_multiplicity.log`, plain injection into a reachable frame:

| mask | kind | first capture | flags (eccsingle, ecc, crc) | verdict |
|---|---|---|---|---|
| `0x08` | single | 4 ms | 1,1,0 | corrected |
| `0x18` | adj2 | 4 ms | **0,1,0** | corrected |
| `0x8080` | sep2 | 5 ms | **0,1,0** | corrected |
| `0x38` | adj3 | 5 ms | 1,1,0 | corrected |
| `0xF000` | adj4 | — | — | **not seen** |

§12.1 item 3 and the same sentence in the thesis said two-bit-in-one-word masks
"XOR-cancel the syndrome and are invisible to the capture flag". Wrong: the
7-series frame ECC is SECDED over the frame; a double error is *detected*
(`ECCERROR` without `ECCERRORSINGLE`) and not *located*. The inference had been
drawn from vectors that were in unreachable columns. Retracted in FINDINGS,
thesis, Greek thesis, review and generator. Four adjacent bits gave no capture;
whether the vertical parity quietly corrected it is not known.

### 14.2 Capacity (`conc_A_to_H.log`, `conc_E_G_live.log`)

| case | set | result |
|---|---|---|
| A | N single-bit upsets in N distinct columns, N = 1, 2, 4, 8, 12, 16 | all corrected within the first pass, every N |
| B | 2 singles, same column, different subgroups | corrected |
| C | 2 and 4 singles, same column, **same subgroup** | corrected (ECC locates each) |
| D | 1 even-multiplicity (adj2) frame | corrected |
| F | 2 adj2 frames, same column, different subgroups | corrected |
| E′ | adj2 + single, same subgroup | corrected (single first by ECC, then the adj2 alone) |
| H | 8 adj2 frames in 8 columns | all corrected |
| **E** | **2 adj2 frames, same subgroup** | **both dirty, 3/3 repeats, two columns** |
| **G** | 4 adj2 frames, 2 per subgroup | all 4 dirty |

This is exactly the code's construction: odd-multiplicity frames are located by
the ECC without limit; an even-multiplicity frame needs its subgroup's vertical
parity, and **one such frame per subgroup** is the capacity. With S = 2 that is
two per column, one per parity.

> **[2026-11-23 — superseded by §20.4]** The negatives (E, G) stand: a dirty frame proves it
> was planted. The positives have no landing evidence and one run each. Case A in particular:
> seen while held 3 of 4, 5 of 8, 8 of 12, 7 of 16, and after release 15 of 16 never show a
> capture — "all corrected, every N" is withdrawn; at most 7 of 16 are shown to exist. E′ is
> equally explained by the single never having landed.

### 14.3 What happens at the limit is a livelock, not a hang

Live-word timeline for E over 8 s (`conc_E_G_live.log`): `wd_fires` +0,
`init` 1, `poisoned` 0 throughout. The handler is busy (`sh=1`) ~90 % of the
time with the parity calculator requesting and granted; it drops to idle for
40–100 ms every 0.5–1 s, during which the scan runs (`scan=RUN`), re-detects the
same two frames, and re-enters. **The algorithm channel never requests** — no
write is ever issued, so there is no mis-correction. The upsets stay; the
scrubber retries forever and the rest of the device is scanned at ~10 % duty.

An uncorrectable subgroup should be marked and skipped after a bounded number
of attempts, restoring full scan rate and exposing a "beyond capacity" status
bit. That is the next design item; it is not a safety defect (nothing is
written) but it is a coverage defect for everything else on the device.

> **[2026-11-23 — superseded by §20.1]** "No write is ever issued, so there is no mis-
> correction" describes case E in a sampled window, not the design. When a pass sees only part
> of a multi-frame event the parity correction writes the unseen frame's error into the frame
> it repairs, and the group then cycles through corrections *with* writes (captured
> 2026-11-23). That is a safety defect. `S4G64/conc.log` also shows 40 algorithm-request
> samples at the limit. `wd_fires +0` is vacuous: there is no watchdog in this build (§20.3).

### 14.4 The 2–4 s tail of §13.4: not reproduced

On this build, with either injection protocol (request-first and the old
simultaneous one), mixed-half, bottom-only and top-only sets of four singles
all correct within the first pass, 0/9 tails (`conc_halves.log`,
`livecheck_tail.log`). The 3/3 tails of §13.4 were on the previous build. Left
as *unreproduced*; the live word is in place if it recurs.

### 14.5 Two instrumentation notes

* `core_live` needs CTRL[10:8] nonzero as well as bit 12 (`0x1200`); with bit 12
  alone the read mux returns the historical overlay, which is how a first run
  produced "wd+7" from syndrome bits. Fixed in `lib.tcl`.
* "planted N/N" under HOLD is poll-limited: two upsets in the same column arrive
  1 µs apart every pass and the single-slot capture latch always shows the lower
  minor. It is an observation artifact; the correction results above are not
  affected.

---

## 15. Configuration matrix on silicon

Until this section every silicon number in this file was one configuration:
S = 2, G = 64, hardened. `vivado/matrix.sh` builds each configuration (edits the
two package constants and the watchdog generic, ~3 min when the machine is
otherwise idle), programs it, and runs period, the 150-vector honest campaign
and the S-aware capacity campaign; `matrix_report.py` makes the table.
`campaign/2026-09-03_matrix/MATRIX.md`, one directory per configuration with
build log, timing and utilization reports, bitstream and campaign logs.

### 15.1 The table

| configuration | LUT | FF | BRAM | WNS | pass | campaign PASS/150 | latency med/max | capacity: k even-mult. frames in one column | 2 in one subgroup | coverage CERN / GSI (model) |
|---|---|---|---|---|---|---|---|---|---|---|
| **S2G64** (reference) | 3289 | 3114 | 20 | +0.97 | <17 ms | **148** | 5 / 6 ms | 1,2 ok; **3 → 2 dirty, livelock** | dirty, livelock | 99.45 / 99.46 % |
| S2G64, watchdog off | 3275 | 3108 | 20 | +0.79 | <17 ms | **149** | 5 / 6 ms | same | same | same |
| **S4G64** | 4005 | 3339 | 37 | +0.53 | <17 ms | **149** | 4 / 6 ms | 1,2,3,4 ok; **5 → 2 dirty, livelock** | dirty, livelock | 99.80 / 99.73 % |
| **S4G128** | 4063 | 3383 | 37 | +0.61 | <17 ms | **149** | 5 / 6 ms | 1,2,3,4 ok; 5 → livelock | dirty, livelock | 99.80 / 99.73 % |
| S8G64 | — | — | — | — | — | — | — | — | — | 99.87 / 99.79 % |

S8G64 **does not fit the XC7Z010**: 8832 LUT-as-RAM cells required against
6000 available (the per-subgroup memories exceed the 60 block RAMs and spill
into distributed RAM). The coverage column for it is the model only.

The campaign misses are two frames, both named: `0x00091B` (col 18, minor 27)
was not detected on any of the four configurations — a frame-specific
non-detection, not yet explained — and `0x40150C` on the S2G64 reference run
triggered three golden re-inits with its error present (the residual §5
hazard, 1 in 600 vectors across the matrix). Detection latency is 4–6 ms
everywhere: the scan pass is the same on every configuration, since S and G do
not change what is read.

> **[2026-11-23 — superseded by §20.3, §20.4, §20.5]** In the table above: the "watchdog off"
> row is the same hardware as the reference (the watchdog counter is removed by synthesis in
> both; the 6 flip-flops of difference are `wd_hold` and `wd_rst`); "latency med/max" is the
> host poll floor; LUT / FF / BRAM are the whole test design; the coverage column is the
> pre-§16.3 model, to be read with the qualifiers of §20.4; "PASS" is "detected and not re-
> captured", on a list with 41 vectors in columns 19–24. `0x00091B` has not been checked
> against the readback mask (§20.5).

### 15.2 What S buys, measured

The capacity result of §14 scales exactly as the code's construction says:
**S even-multiplicity frames per column, one per subgroup.** S = 2 holds two,
the third is beyond capacity; S = 4 holds four, the fifth is beyond capacity;
two in one subgroup are beyond capacity at any S. Beyond capacity the
behaviour is the §14.3 livelock on every configuration — handler busy 91–94 %
of the time, no write, no watchdog fire. The price of S = 4 is 17 block RAMs
(20 → 37) and ~700 LUTs; S = 8 is not available on this part.

Against the real beam data, S = 4 closes 64 % of the remaining uncorrected
events on CERN 2018 (179 → 64 of 32,691 upset frames) and 50 % on GSI 2019
(38 → 19 of 7,101).

> **[2026-11-23 — superseded by §20.4]** "S even-multiplicity frames per column" is shown in
> the negative direction only: the (S+1)-th fails on two builds each. The k ≤ S passes come
> from a script with no "planted" column, one run per case. "No watchdog fire" is vacuous. The
> 179 → 64 figures are dominated by frames of masked bits (research audit §2.5).

### 15.3 What G buys, and what it needs

G = 128 changes neither latency nor per-column capacity (both configurations
with S = 4 behave identically) but it doubles the syndrome memory, and that is
where a second limit sits. Sixteen even-multiplicity frames released together
(four per column across four columns) left **4 dirty with a livelock on S4G64**
and **0 dirty on S4G128**. The syndrome store — `2·G` entries — is the
capacity for *how many groups can be in error at once*, independent of the
per-subgroup limit.

That constant had been a fixed 128 in the package. With G = 128 the handler's
"memory nearly full" test is true from the first entry and the scrubber hangs
on the first correction (`_pre_fix/S4G128_entries128/`: detected, never
corrected, handler busy forever). The bench had always used `2·G`; the package
now derives it the same way. **G must satisfy `syndromes_mem_entries ≥ 2·G`**,
and does by construction from Rev. 1.12.

### 15.4 Two hangs found by the matrix, one of them mine

The first S4G64 run went silent after 30 corrections. The live word showed the
algorithm's ICAP interface holding request and grant with the algorithm state
machine idle, the parity calculator requesting and starved, the scan frozen,
and the watchdog counter pinned at zero because "algorithm request high" was on
its hold-off list. Mechanism: the algorithm interface asserts `desync` while
idle and releases its request only when the controller reports desynced; the
controller honours a desync from `SYNCED_S` only while `operation_done` is set,
and that flag is cleared by every re-sync — so after any `data_aligned = 0`
re-sync the desync is never honoured and the port is held forever.

My first fix made the controller honour any desync in `SYNCED_S`. It broke the
scrubber within ~20 corrections on S2G64 (`_pre_fix/S2G64_baddesyncfix/`): the
algorithm interface's idle-time desync is muxed through the arbiter on every
arbitration pass, so the controller now desynced on every pass. Reverted the
same hour. The fix that stands is on the algorithm side — release the request
after 4096 cycles if the desync has not been honoured; the next episode
re-syncs on entry — plus the watchdog hold-off now requires the algorithm to
actually be busy (`err_corr_busy`), so a request held by an idle algorithm is
the hang the watchdog exists for and no longer exempt. Live-word fields for the
arbiter (state, selected channel, one-hot, grant register) were added at the
same time (Rev. 1.12) so the next one is read, not reasoned.

> **[2026-11-23 — superseded by §20.3]** No watchdog fire is recorded in this episode, and
> none was possible: since 1 September the watchdog counter cannot reach its timeout and
> synthesis removes it. The hang was cured by the 4096-cycle request release alone. The hold-
> off qualification described here has never run on silicon.

### 15.5 Not done

The self-upset campaign (`selfupset.tcl`, targets from the logic-location
file) and the beam-event replay (`replay.tcl`, 655 real events per S, each
tagged with the model's prediction) are written and unrun; both need the board
for ~1.5 h each. The `0x00091B` non-detection wants an explanation. Mark-and-skip
for a subgroup beyond capacity (§14.3) remains the open design item, now with
the matrix showing it is the same livelock on every configuration.

---

## 16. Self-upset, mark-and-skip, and the beam replay

### 16.1 Self-upset: flipping the bits that are the scrubber

The hardening layers of §5 had only ever been tested by simulation hooks
(flip a golden word, flip a TMR copy). The silicon test is to flip the
scrubber's *own* configuration bits and see whether it survives and heals.

Target list: Vivado's essential-bits mask (`bitstream.seu.essentialbits`),
aligned to frame addresses through the logic-location file (which gives the
bitstream offset of every frame holding a scrubber flip-flop; frames of a
column are consecutive at 3232 bits each). Targets are the essential bits of
every frame in the columns that hold scrubber logic — bottom half, columns
19–52, 436,231 essential bits in 465 frames — restricted to injectable
columns, with non-essential bits of the same frames as a control arm
(`selfupset_ebd.py`, `selfupset.tcl`). Per trial: one bit, plain injection,
2.5 s to be detected, then corrected/clean checks, then a scan-alive check;
after a not-seen, a known-good frame is injected to distinguish "no effect"
from "scrubber blind". DEAD and BLIND reprogram the board and continue.

`selfupset_S2G64_300.log`, 300 trials (293 essential, 7 control):

| outcome | essential | control |
|---|---|---|
| **corrected by the scrubber itself** | **249 (85 %)** | 7 / 7 |
| no observable effect in 2.5 s (restored) | 20 (7 %) | — |
| DEAD — scan stopped, reprogram | 16 (5.5 %) | — |
| BLIND — scanning, no longer detecting | 3 (1 %) | — |
| detected, not cleanly corrected | 5 (2 %) | — |

Three of the DEADs took the AXI slave with them (PS bus hang → APB error →
DAP wedge; the JTAG library now reconnects, resets and reprograms
automatically). The two DEADs seen first were both in word 45 of their frame —
the clock-row region — which no register-level hardening can cover.

The honest self-protection number for this design on this part: **an
essential-bit upset in the scrubber's own fabric is corrected by the scrubber
85 % of the time and is fatal 6–7 % of the time.** Run 1 (`_run1_121.log`)
without the restore-after-not-seen step accumulated damage and ended in nine
consecutive not-seens; that artifact is why the step exists.

> **[2026-11-23 — superseded by §20.4 and §20.5]** The target list was not "the essential
> bits": it was read from the `.ebd` one frame early, so about 81 % of the "essential" entries
> are essential and 5–9 % of the "controls" are. 105 of the 300 trials are in columns 19–24.
> "Corrected" here means "not re-captured" and passes on a dead scan. The numbers are per
> listed bit: 249 / 293 = 85.0 % (CI 80.4–88.9) and 19 / 293 = 6.5 % (3.9–9.9). Word 45 is an
> ordinary tile row; the clock row is word 50. The logs of §16–18 are in
> `campaign/2026-09-03_matrix/`, not in this directory; the run-1 log is
> `selfupset_run1_121.log` there.

### 16.2 Mark-and-skip (Rev. 1.13)

`mark_skip_p` in `scrubber_ip`: an episode is "write-less" if the handler
went busy and idle again without the algorithm channel ever requesting the
port. Three consecutive write-less episodes on the same group mask that
group's Frame-ECC events for 2^29 cycles (~5.4 s) and raise `beyond_capacity`
(live word bit 3); the group is then retried. Episodes cut short by
`HOLD_CORRECTION`/`TEST_FREEZE` do not count (the first build counted them
and skipped a correctable column during planting — caught by the bench check
added for it and by `skipbisect2.tcl`).

Proof on silicon (`markskip_proof.log`): two even-multiplicity frames A, B in
one subgroup; after release `skip` rises, handler busy drops from ~93 % to
**0 %**; restoring A makes B visible (it had been planted all along — the
capture aliases to the lowest minor, §14.5); the skip expires at ~3.5 s; B,
now alone and correctable, is corrected. `conc_S2_rev113.log`: every
beyond-capacity case now shows handler busy 0 %.

> **[2026-11-23 — superseded by §20.4]** Two inconsistencies in this subsection. (i) The mask
> lasts 2^29 − 1 core-clock cycles = 5.37 s (read from code). "Expires at ~3.5 s" is the log's
> `skip cleared at 3531 ms`, timed from a `t0` that the script sets about 1.7 s after the
> release (500 ms wait, the restore of A, a 1 s capture collection: `vivado/skipbisect3.tcl`
> lines 20–23). 1.7 + 3.5 s plus JTAG overhead agrees with 5.37 s; "retry after 5 s" in §16.5
> is the right figure and "3.5 s" is not a duration of the mask. (ii) `beyond_capacity` is not
> readable: live-word bit 3 is `skip_active`, which clears on expiry; the sticky register has
> no reader. And the mechanism covers write-less episodes only: a livelock whose episodes
> write resets the streak and is not caught (§20.1).

### 16.3 Beam replay, S = 2

`replay.tcl 2 300` (`replay_S2_300.log`): 300 real events, every one with
four or more upset frames in one column (275 × 4, 18 × 5, 7 × 6 frames),
planted with one hand-off per upset under HOLD, released, watched 4 s; verdict
= no frame re-captured after 2.5 s, handler not busy, skip not raised.

**299 / 300 corrected on silicon.** The model had predicted 274: 26 events it
called uncorrectable were corrected. Cause: correction is *sequential*. The
single-bit frames in a subgroup are located by the ECC and repaired first,
after which a multi-bit frame is alone for the parity (case E′ of §14.2 in
the wild). The model's condition was "alone"; the right condition is "the only
multi-bit frame in its subgroup", which explains 24 of the 26 (the last two
are corrected beyond even that). `coverage.py` now uses it. Under the
validated rule the beam-data model gives, for the mixed code:

| S | CERN 2018 | GSI 2019 |
|---|---|---|
| 2 | 99.80 % (66 of 32,691 frames uncorrectable) | 100 % |
| 4 | 100 % | 100 % |

with the standing caveat that the model's window is the beam readback
interval, far longer than one 6 ms pass, so it over-states coincidence.

> **[2026-11-24 — superseded by §21]** This table is reproduced exactly by the old rule and
> is withdrawn as coverage: per frame, masked bits included, zero-syndrome frames counted as
> corrected, no baseline. "100 %" does not hold (23 static frames are undetected at any S),
> S = 4 gives nothing beyond S = 2 on single-particle events, and the GSI data are from an
> XC7Z045-class device. Figures to quote: §21.2.

> **[2026-11-23 — superseded by §20.4]** **Withdrawn.** `replay.tcl` cannot tell "corrected"
> from "never planted": planting was observed for 11 of these 300 events, and the one failure
> is among the 11. The sequential rule was fitted to this verdict and is a hypothesis; "297 /
> 300 agreement" and "validated rule" are withdrawn. The coverage table stands only as a model
> output with the qualifiers of §20.4; "S = 4: 100 %" is false on the model's own data (zero-
> syndrome frames).

### 16.4 The one replay failure, and what it is

`CERN_0`: four single-bit frames in bottom column 19 — minors 8 and 9 in
word 50 (the frame's ECC-check word) and minors 26 and 27 in word 92. Every
single-bit frame is ECC-locatable; the model and case C say trivially
correctable. On silicon (`cern0_split.log`, `cern0_variants.log`,
`cern0_fresh.log`, `word50.log`):

* any single one of the four: corrected; each pair: corrected; three of them:
  corrected; single bits anywhere in word 50 including the check bits:
  corrected (syndromes `0x1001`/`0x1004`/`0x1020`, verified genuine — parity
  stays clean afterwards);
* **all four together in column 19: the last one is left, after three
  write-less episodes, and the skip fires** — reproducible from a fresh board;
* the same four in top column 44: corrected;
* after a *sequence* of such four-frame events in column 19, the handler
  enters a second regime — busy 100 % with the algorithm writing continuously
  — which a fresh board does not show for the same event.

So it is neither word 50 nor the subgroup rule: it is episode bookkeeping
across several corrections in one group, history-dependent, the class the
2026-08-28 index-desync fix belonged to. Reproducer: `cern0.tcl` case c. It
needs an ILA on the syndrome handler's memory indices; not attempted this
round. Word-50 upsets are 0.6–0.7 % of upset frames in the beam data; this
combination is rarer still, but it is the only replay failure in 300 and it is
deterministic.

> **[2026-11-23 — superseded by §20.1]** Not bookkeeping. The ILA shows a partial view: the
> detecting pass lists two of the four frames and their parity correction imports the errors
> of the other two; then a writing livelock. One capture, on a guard-less build. The "second
> regime — busy 100 % with the algorithm writing continuously" described above is that state.

### 16.5 Status

| claim | evidence |
|---|---|
| hardening on silicon | 85 % of essential-bit self-upsets self-corrected, ~7 % fatal (300 trials) |
| beyond-capacity behaviour | livelock → mark-and-skip, handler idle, retry after 5 s, proven end-to-end |
| real events | 299/300 corrected at S=2; model refined to the sequential rule, 297/300 agreement |
| open | 4-frame same-column history defect (reproducer in hand); `0x00091B` non-detection |

> **[2026-11-23 — superseded by §20]** Row by row: "hardening on silicon" — per listed bit,
> list one frame off (§20.5). "Beyond-capacity" — write-less livelock only; retry after 5.37
> s. "Real events" — withdrawn (§20.4). "Open" — the four-frame defect is the partial-view
> mis-correction of §20.1.

---

## 17. Hardness, layer by layer — what is demonstrated and what is not

The four hardening layers of §5 defend different things, and a comparison is
only honest if each is tested against the upset it defends against. This
section is the ledger. Where a layer's value is *not* demonstrated by any test
it says so; that turned out to be two of the four.

### 17.1 Configuration upsets in the scrubber's own fabric, watchdog on vs off

Same 300 essential-bit targets (§16.1), same order, on the Rev. 1.13 build
with the watchdog enabled and with `wd_timeout_cycles = 0`
(`selfupset_S2G64_300.log`, `selfupset_S2G64_wdoff_300.log`):

| outcome | watchdog on | watchdog off |
|---|---|---|
| corrected by the scrubber | 249 (85 %) | 268 (89 %) |
| no observable effect | 20 | 19 |
| DEAD (scan stopped) | 16 | 7 |
| BLIND (scanning, not detecting) | 3 | 4 |
| **recovered by the watchdog** | **0** | — |

Paired per bit, 37 of 300 targets changed verdict — 16 DEAD→corrected and 6
corrected→DEAD among them — so whether a given essential-bit hit is fatal is
**not deterministic**: it depends on when in the scan the flip lands, not only
on which bit. The two builds also place differently, so the essential-bit map
of one is approximate for the other; the 4–6 % fatal rates are therefore not
distinguishable, but the zero recoveries are not confounded by anything.

**Verdict: the watchdog gives no measurable protection against configuration
upsets in the scrubber's own fabric.** The hits that stop the scan take the
clock, the reset tree or the watchdog itself with them. Its domain is the
logic-hang class (§15.4's algorithm-channel hang) — and it caught that only
once its hold-off was qualified.

> **[2026-11-23 — superseded by §20.3]** **Withdrawn as untested.** Both builds of this A/B
> have no watchdog: the counter is 24 bits against a 2^28 timeout and is removed by synthesis.
> "Recovered by the watchdog: 0" could not have read anything else, and nothing shows the
> watchdog catching the §15.4 hang. The DEAD difference (16 vs 7) is two placements and per-
> bit scatter (inferred). The fatal rates are per listed bit (§20.5).

### 17.2 Golden-store byte parity

*Bench A/B* (`bench_golden_parity_off.log`, generic `golden_parity_check =
false`): the closed-loop run passes its first seven checks and then never
completes the golden-store-upset step — the corruption is never detected, the
re-init never happens, the dependent correction never finishes — where the
hardened build reports "golden-store upset detected on scan pass, re-init
triggered" and continues. **Demonstrated.**

*Silicon* (`bramupset.tcl`, block-type-1 frames of the 32 golden RAMB18s,
targets from the `.ll`): inconclusive. Where the flipped word was read on the
next pass, detection and full regeneration took **12–14 ms**; most flips were
not caught in 1.5 s and could not be shown to have landed. Two method
artifacts were identified and are the reason for the verdict: a block-type-1
frame spans a slice of every BRAM in the column, so the injector's
read-modify-write disturbs the live memories sharing the column unless the
core is frozen (it now is); and the fixed spot-check frames accumulated state
across trials (long runs of "dirty" that cleared on their own). A silicon
number needs a BRAM readback path and per-trial fresh spot frames.

### 17.3 TMR on the handler indices and `initialized`

*Bench A/B* (`bench_tmr_off_checks_still_pass.log`, generic `tmr_enable =
false`): **both TMR checks still pass with the voters bypassed.** The at-rest
flip lands on indices that are reset at the next episode start; the
mid-episode flip lands in a single-entry episode where `sm_last` is never
consulted. The checks do not discriminate. This is the §5 lesson a third time
— a check that cannot fail is not a test — applied to a layer I had counted
as verified. **Not demonstrated.** The check needs a multi-entry episode with
the flip between store and use; no silicon test is possible (flip-flop state
cannot be written through the configuration port).

### 17.4 `fsm_safe_state`

No test exists in either direction: the bench has no illegal-state hook and
silicon cannot inject one. **Not demonstrated.** Its cost is known (two
register cuts that improved timing); its benefit is an argument from the
attribute's semantics.

### 17.5 Mark-and-skip (Rev. 1.13)

Demonstrated end to end on silicon (§16.2): handler duty 93 % → 0 % at the
capacity limit, retry after expiry corrects what became correctable.

### 17.6 The ledger

| layer | defends against | demonstrated | how |
|---|---|---|---|
| golden byte parity | golden-store SEU | **yes** (bench); silicon inconclusive | A/B generic |
| watchdog | logic hang | **yes** for hangs; **no** for config hits | silicon 0/19 recoveries; §15.4 |
| TMR | index/flag SEU | **no** | existing checks pass with TMR off |
| safe-state FSMs | illegal state | **no** | no test exists |
| mark-and-skip | capacity livelock | **yes** (silicon) | §16.2 |
| scrubber vs its own config | config SEU in own fabric | 85–89 % self-healed, 4–6 % fatal, stochastic per bit | 600 trials |

Everything in this table is on `feature/param-2d-hardening` with the generics
`GOLDEN_PARITY_G`, `tmr_enable`, `wd_timeout_cycles` and `TEST_MODE_G`, so any
row can be re-run.

> **[2026-11-23 — superseded by §20.3 and §20.4]** Ledger as of 2026-11-23 — watchdog: bench
> only, absent from every silicon build since Rev. 1.8, fix in progress; "scrubber vs its own
> config": per listed bit, lists one frame off, 600 trials are 300 targets on two builds. TMR
> was demonstrated in the bench in §18.1. Mark-and-skip: write-less class only.

---

## 18. A discriminating TMR check, a frame readback path, and what it exposed

### 18.1 TMR — demonstrated after all

The new bench check (`core_tb.vhd`, "TMR discriminating check") stores two
syndrome entries in one group and lands the copy-A flip at five points after
the handler goes busy — inside the store, the parity pass and the correction —
so a wrong index has consequences. With the voters on: all five sub-trials
correct both frames (`bench_tmr_on_new_check_passes.log`). With
`tmr_enable = false`: **TIMEOUT at the first flip point, both frames never
corrected** (`bench_tmr_off_new_check_FAILS.log`). The check discriminates;
the §17.6 ledger row for TMR moves to **demonstrated (bench)**.

### 18.2 Frame readback (Rev. 1.14)

The injector already captures every frame it touches into its buffer. A
second BRAM port exposes that buffer over AXI (CTRL bit 13 with a nonzero
CTRL[10:8]; word index in `0x04`; data at `0x1C`). A mask-0 injection is a
read that writes the frame back unchanged, so `readframe` returns the actual
101 words. Verified: two reads of a frame identical; a single injected bit
shows as exactly that bit and only that bit; restoring it leaves no diff
(`rbtest.tcl`). ~1.5 s per frame over JTAG.

### 18.3 What the readback settled

* **Block-type-1 (BRAM content) frames read back with real content but writes
  to them do not take** — flip, read, no diff, plain or frozen. The silicon
  golden-store arm of §17.2 therefore never injected anything; its "regen"
  events were unrelated. Struck. The bench A/B is the golden-parity evidence.
* **`CERN_0` is a race.** With readbacks interleaved in the planting, all four
  bits land exactly and all four are corrected in one pass
  (`cern0_rb`). Without them it fails 3 of 4 setups. A logic-analyser item,
  labelled as such.
* **Invalid frame addresses corrupt real frames.** A read-modify-write at a
  minor beyond the column's count (my own list used minor 33 in 28- and
  30-minor columns) writes 5–79 wrong words into a neighbouring frame, frozen
  or plain (`frozencorrupt.tcl`: 2/24 in every arm, always the same two
  invalid addresses; 0/22 valid frames). Every target list must go through
  the per-column minor table — the third time this rule has bitten.

> **[2026-11-23 — superseded by §20.1]** `CERN_0` is timing-dependent, and the mechanism is
> now known: a partial-view mis-correction (§20.1). "Corrected in one pass with readbacks
> interleaved" was not read back frame by frame across the column.

### 18.4 What the readback opened

Re-testing the twenty "not seen" self-upset bits with readback
(`notseen_rb`): most of them **killed the scrubber outright** on re-test (the
campaign had left it alive on the same bits — the per-bit outcome is
stochastic, §17.1), two left their bit in place with the scrubber dead, and two
showed the frame **rewritten in dozens of words while the scrubber stayed
healthy**. The last class would be the worst possible outcome — a silent
whole-frame mis-correction with a self-consistent ECC, invisible to the
capture flag. It is *not* established, because of the next item.

**A frozen read-modify-write on `0x400A23` (bottom column 20, minor 35, a
scrubber-own frame) corrupts that frame 2 times in 6** — 86 words once —
while plain operations on it never do, and while the same frozen operation on
22 top-half frames and on the neighbouring last-minor frames corrupts nothing
(`dyncheck2`, `lastminor`). The AXI interconnect's 64 `SRLC32E` read-data
FIFO cells sit in bottom columns 19–23, but a 172-frame census of those
columns found no frame whose content changes between two plain reads with
AXI traffic in between, so dynamic content is not the mechanism either. Open:
an injector/controller artifact confined to frozen operations on some
scrubber-own frames. Until it is explained, frozen injections into the
scrubber's own frames are suspect; the plain-injection self-upset campaigns
of §16–17 are not affected, and the frozen campaigns of §14–15 targeted
top-half frames outside the scrubber.

> **[2026-11-23 — superseded by §18.6]** The columns are 19–24 (§18.6, and the Rev. 1.15 guard
> literal). The "open" item of this subsection is closed by §18.6.

### 18.5 Ledger update

| layer | demonstrated | how |
|---|---|---|
| golden byte parity | **yes** (bench) — silicon not possible with this injector | A/B generic; block-1 writes do not take |
| watchdog | hangs yes; config hits no | 0/19 recoveries |
| TMR | **yes** (bench) | new discriminating check fails with voters off |
| safe-state FSMs | no | no test exists |
| mark-and-skip | yes (silicon) | §16.2 |

Scripts: `rbtest.tcl`, `rbtest2.tcl`, `cern0_rb.tcl`, `notseen_rb.tcl`,
`dyncheck*.tcl`, `frozencorrupt.tcl`, `lastminor.tcl`, `census.tcl`,
`bram_targets.py`, `bramupset.tcl` (void for block-1 targets).

> **[2026-11-23 — superseded by §20.3]** Watchdog row: neither half holds. "Hangs yes" has no
> silicon evidence (§15.4 records no fire) and "config hits no" was not tested. Bench only.

### 18.6 The frozen-RMW "corruption", explained by the ILA — and every DAP wedge with it

ILA (`insert_ila12.tcl`, 21 probes on the ICAP controller, hand-off, injector
and both ICAP data buses, triggered on the injector's start;
`ila_rmw_clean.csv` / `ila_rmw_corrupt.csv`): the clean and the corrupting
read of `0x400A23` have an **identical** control sequence — re-sync after the
hand-off, the right FAR (`0x00400A23`, bit-swapped `000250C4` on the bus),
dummy frame, 101 data words, done. What differs is the data the device
returned for the same address. The frame holds the AXI interconnect's
`SRLC32E` read-data FIFO (64 cells at SLICE X0–X16, Y38–52 → bottom columns
19–24 and their top-half mirrors): its configuration bits *are* the last 32
words that went to the PS. Two plain `readframe`s look static only because
they issue an identical access sequence; a freeze in between changes the
history, so the "corruption" is the injector writing a stale FIFO snapshot
back into a live AXI converter — which then hangs the PS bus. That is the
DAP-wedge mechanism of the whole project, and the frame census of §18.4
could not see it by construction.

Consequences, all applied:

* bottom columns 19–24 excluded from self-upset targets (`selfupset.tcl`) and
  columns 19–24 from campaign vectors (`gen_vectors.py`);
* the self-upset campaign re-run on the remaining scrubber columns
  (`selfupset_S2G64_noAXIcols_300.log`): **zero DAP wedges in 300 trials**;
  essential bits corrected 253/286 (88 %), DEAD 6, BLIND 5 → fatal **3.8 %**
  against 6.5 % with those columns in. About a third of what §16–17 counted
  as fatal hits on the scrubber's fabric was the test corrupting the bus.
  (Caveat: this run used the ILA build, whose placement differs from the
  essential-bit map; the control arm's one BLIND is that.)
* the readback path is only trustworthy on static frames; a dynamic-frame
  census must *vary* the access history between reads, not repeat it.

The §16.1 self-upset numbers are therefore: healed ~88 %, fatal ~4 % of
essential-bit hits on the scrubber's own fabric.

> **[2026-11-23 — superseded by §20.4 and §20.5]** 253 / 286 = 88.5 % (CI 84.2–91.9) and 11 /
> 286 = 3.8 % (1.9–6.8), per **listed** bit, on a build the list did not come from, with a
> list one frame off and without the block-RAM / DSP / clock / configuration interconnect
> columns. The control arm (1 BLIND in 14) is not lower than the essential arm and needs no
> special explanation. Not an essential-bit rate.

## 19. Night run 2026-09-04 — three builds, unattended, and what the prod shortfall really was

Driver `vivado/night.sh` (23:54–04:34) ran the ten steps of `night_steps.txt`
on three bitstreams built from the same RTL — `test` (TEST_MODE_G on, S2G64),
`prod` (TEST_MODE_G off) and `s4g64` — then seven follow-up queues
(05:05–11:40) chosen from the results. Logs: `campaign/2026-09-04_night/`,
running notes with every decision: `GUIDE_NOTES.md` there.

### 19.1 Campaigns (150 reachable vectors, `campaign_v2`; `v3` = v2 + re-program after a failed vector)

| run | build | n | detected | exact restore | PASS | hw corr. latency µs med / max |
|---|---|---|---|---|---|---|
| 02 | test | 150 | 148 | 150 | 148 | 60 / 88 |
| 03, 03b | prod (v2) | 150 ×2 | 124, 124 | 149, 149 | **123, 123** | 60 / 88 |
| 03d | prod, list minus the 2 loop bits | 148 | 146 | 148 | 146 | 60 / 88 |
| 19, 19b | prod (v3) | 150 ×2 | 148, 148 | 148, 149 | **146, 147** | 60 / 88 |
| 08 | s4g64 | 60 | 59 | 60 | 59 | 60 / 80 |
| 15 (+15b tail) | s4g64 (v2) | 150 (+20) | 127 (+20) | 129 (+19) | 127 (+19) | 60 / 88 |
| 20, 20b | s4g64 (v3) | 150 ×2 | 147, 147 | 149, 149 | **147, 147** | 64 / 80 |

> **[2026-11-23 — superseded by §20.4]** Runs 20/20b: 60 / 88 µs by recount of the PASS rows,
> as everywhere else. The "exact restore" column is the injector reading back one frame
> through the path under test: in run 03, 26 rows have `exact=1` with `detected=0`. Quote it
> for detected rows only. The prod figure fixed before the night was 123 / 150 (82.0 %, CI
> 74.9–87.8); 146–147 is with re-programming after each failure, a protocol written that
> morning.

Two vectors fail identically in every build and every run — `0x40111B w33
b27` and `0x001308 w50 b18` (11 of 11 trials): `landcheck.tcl` shows they
**never land** (readback unchanged, 2/2 each, neighbours land). They are
injector-side non-landers, not misses; the honest ceiling of this list is
148/150.

> **[2026-11-23 — superseded by §20.5]** Not injector failures. Both positions are excluded by
> Vivado's readback mask and are 0 in all 14 bitstreams of the repository: they are not
> writable configuration cells. The list has 148 valid vectors.

**The prod verdict.** 03's 123 is not 27 independent misses. Two failures are
the non-landers; idx 126 `0x401405 w66 b3` is detected with `rehits=36` and
`exact=0`; and *every* vector after it (127–150) is `det=0` with a stale,
unsaturated `hw_det_us` — the scrubber was no longer looking. `loop401405.tcl`
(11): after that one bit the whole-frame readback is garbage (every word
≈`0xFFFFFFDB`), the FAR register reads nonsense, the scrubber re-captures
36 times per 800 ms indefinitely, control injections go unseen, and a soft
reset (CTRL 1/7/1) does not clear it — only re-programming does. Neighbouring
bits/words/frames are clean. The same bit on the test build: `rehits=1`,
clean. Fresh-board re-tests: loop in 6 of 6 (03, 03b, 03c, 11, 19, 19b).
A second prod loop bit sits in `0x40150E w41 b5` (13, 16, 19: 4 loops in
5 trials; `w65 b3`, `w20 b3` of the same frame and `w41 b5` of `0x40150F`
and `0x40158E` loop too; after a soft reset in that state `init=0` and frames
read back massively rewritten, so the loop is not benign). With the board
re-programmed after each failed vector (`campaign_v3.tcl`, column `reprog`)
prod scores **146–147/150: the two non-landers plus one or two self-upset
bits, nothing else** — the same detection and correction as the test build,
same 60 µs median correction latency.

**Where the bits are.** Bitstreams rebuilt without the board
(`map_build.sh`) are byte-identical to the night ones apart from the header
timestamp, so their `.ll`/`.ebd` apply. `0x401405` is bottom row 0, CLB
column 40, minor 5 (an interconnect frame); the flip-flop bits of that column
belong only to `scrubber/{algorithm, syndr_handler, par_calculator,
calc_par_mem, golden_par_mem, icap_ctrl}`. `0x40150E/0F` = column 42 (no FF
bits: an interconnect-only column), `0x40158E` = column 43 (golden_par_mem,
syndr_handler, icap_ctrl). The prod build places the scrubber entirely in the
bottom half (columns 19–51). These are routing upsets in the scrubber's own
readback/parity path — the §16 "self-upset" class, hit by the plain campaign
list because two of its 150 vectors happen to fall there. Vivado's `.ebd`
marks `0x40158E w41 b5` essential and, oddly, `0x401405 w66 b3`
*non-essential* (either the essential-bit mask misses config-interface routing
or the offset arithmetic for that column is off; open).

> **[2026-11-23 — superseded by §20.5]** Resolved: `0x401405 w66 b3` **is essential**; the
> script read the `.ebd` one frame early, for every column. The bit is on the ICAP command /
> write-data path (one carry and one LUT level in front of the `ICAP I7` register; function
> inferred), not on a readback or parity path. Column 42 is the interconnect column of the
> middle block-RAM column, carrying parity-memory data.

In campaign context on a fresh prod board (13, 16, 19, 19b, and 25a–e =
`campaign_v3` vectors 140–150 ×5) `0x40150E w41 b5` looped 8 of 10 times
(rehits 34–36, the bit stays set); in 25a–e the other ten vectors passed
every time (50/50).

**s4g64** has its own pair: `0x400D16 w34 b11` (column 26: algorithm, AXI
`auto_pc`, injector) **freezes** the scrubber — `hto=1`, counters stale, every
later vector unseen — deterministically (17a/b/c, 20, 20b: 5/5; passes on
prod and test), and `0x001508 w24 b13` (top column 42) loops stochastically
(3 of 8 campaign trials; 11 of 63 fatal under the supervisor, see 19.2). With
re-programming after a failure s4g64 is 147/150 twice.

**The test build is not exempt.** The soak (19.4) alarms only in the
40-injection windows that contain list vectors 91–100; `sup_known.tcl` on
each of the ten: nine are alive 27/27, **`0x40150E w44 b11` (vector 93) goes
BLIND 36 of 68 times** and loops in the campaign 3 of 6 (23a–f). Frame
`0x40150E` — bottom column 42, minor 14 — is therefore a self-upset hot spot
in all three placements, and 02's 148/150 passed vector 93 on a coin toss.

> **[2026-11-23 — superseded by §20.5]** `0x40150E` is hot in prod and test; the s4g64 hot bit
> is `0x001508`, the same interconnect column in the top half. The three placements share the
> column (the `RAMB18_X1` interface), not the frame.

### 19.2 Supervisor (`selfupset_sup.tcl`: heartbeat 60 ms + canary 300 ms, then re-program)

| run | build | targets | alive | DEAD | BLIND | fatal | alarm ms med (DEAD / BLIND) | recovery ms med / max |
|---|---|---|---|---|---|---|---|---|
| 05 | test | test map | 189 | 9 | 2 | 5.5 % | 1602 (1603 / 1185) | 4335 / 4363 |
| 05b | test | test map | 195 | 3 | 2 | 2.5 % | 1169 (66 / 2264) | 4316 / 4343 |
| 05c | prod | prod map | 176 | 15 | 9 | 11.9 % | 817 (66 / 1184) | 4317 / 4345 |
| 05d | s4g64 | s4g64 map | 186 | 9 | 5 | 7.0 % | 807 (450 / 1182) | 4312 / 4349 |

(201 trials each; medians are Python medians of the non-alive trials; the
log's own `SUPERVISED` line uses the upper median. No `recover_ms < 0`
anywhere: every alarm was followed by a successful re-program in ≈4.3 s.)
Test 402 trials: fatal 4.0 % — consistent with §18.6's 3.8 %. Prod's 11.9 %
is on a different target list (its own essential-bit map, scrubber
concentrated in the bottom half, so its "scrubber columns" are purer) and is
not directly comparable; it is the number to use for the prod build.

> **[2026-11-23 — superseded by §20.4 and §20.5]** n is 200 per run, not 201. The test-build
> figure is withdrawn: 05 and 05b are the same 200 targets, and the list came from a different
> bitstream; 4 / 200 = 2.0 % (CI 0.5–5.0) reproducibly fatal is a lower bound. Prod 24 / 200 =
> 12.0 % (7.8–17.3), s4g64 14 / 200 = 7.0 % (3.9–11.5), per listed bit. Prod's list is not
> "purer": same columns, same class mix. No list contains column 42.

Directed (`sup_known.tcl`, fresh board per trial; first pass 08:52–09:24,
extended 11:31–11:51 to ≥ 20 trials per bit and 11:57–12:20 to ≥ 60 for the
stochastic ones; table = `vivado/sup_known_merge.py` over all `*sup_known*.log`):

| build | bit | trials | alive | DEAD | BLIND | fatal | alarm ms med / max | recovery ms med / max |
|---|---|---|---|---|---|---|---|---|
| prod | `0x401405 w66 b3` | 23 | 0 | 0 | 23 | 100 % | 1196 / 1217 | 4348 / 4500 |
| prod | `0x40150E w41 b5` | 63 | 21 | 0 | 42 | 67 % | 1184 / 4407 | 4325 / 4557 |
| prod | `0x40158E w41 b5` | 63 | 18 | 0 | 45 | 71 % | 1184 / 4566 | 4248 / 4840 |
| s4g64 | `0x400D16 w34 b11` | 23 | 0 | 23 | 0 | 100 % | 66 / 73 | 4341 / 4482 |
| s4g64 | `0x001508 w24 b13` | 63 | 52 | 6 | 5 | 17 % | 3340 / 4469 | 4319 / 4365 |
| test | `0x40150E w44 b11` | 68 | 32 | 0 | 36 | 53 % | 1180 / 1293 | 4326 / 4566 |

(first pass 3–8 trials, +20 from 24/24b/24c/26/26b, +40 from 27/27b/27c.)
`0x401405` and `0x400D16` are deterministic (23/23 each, not extended); the
column-42/43 prod bits are stochastic at ≈ 65–70 % (the 40-trial extension
gave 25/40 and 30/40, consistent with the earlier 17/23 and 15/23), the
test-build vector 93 at ≈ 50 % (20/40 new, 16/28 before); s4g64 `0x001508`
is not benign — 11/63 fatal (6 DEAD, 5 BLIND), i.e. the same bit can freeze
or loop, and its alarms come late (median 3.3 s: the canary passes a few
cycles before the fault sets in). A few prod BLIND alarms are late for the
same reason (3.4–4.6 s). **Every self-upset mode found tonight is caught by
the supervisor layer and recovered by re-programming** (no failed recovery
in 303 directed trials);
the 1.2 s BLIND latency is the canary period, the 66 ms DEAD latency the
heartbeat window.

> **[2026-11-23 — superseded by §20.4]** The directed rates are lower bounds ("alive" is
> censored at 4 s). "66 ms" is the first heartbeat check after the injection, not a fault
> latency. "The supervisor layer" is a host Tcl script over JTAG; 4.3 s is the time of a JTAG
> re-program plus fixed sleeps.

### 19.3 Beam replay

| run | build | S | events | corrected | predicted uncorrectable | disagreements | failures |
|---|---|---|---|---|---|---|---|
| 06 (events 301–655) | test | 2 | 355 | 354 | 23 | 24 | `CERN_405_f4_b4_p1` |
| 07 | s4g64 | 4 | 300 | 300 | 12 | 12 | none |

All disagreements but one are the model predicting "uncorrectable" for an
event the silicon corrected (the model stays conservative); the one real
failure, `CERN_405_f4_b4_p1`, was corrected 3/3 on re-run (14a/b/c) — a
one-off, not a hole. Replay needs HOLD and therefore the test build.

> **[2026-11-23 — superseded by §20.4]** **Withdrawn.** 113 of the 355 events (run 06) and 85
> of the 300 (run 07) target columns 19–24 and were refused by the Rev. 1.15 guard; planting
> was observed in 3 events of each run; run 07 is the same 300 events as §16.3. "The model
> stays conservative" is not supported: on the events known to have landed it erred twice in
> the optimistic direction. `wd_delta = 3` on `CERN_405` is not a watchdog count (§20.3).

### 19.4 Soak (plain injections cycling the 150-vector list, canary every 40)

| run | build | min | injections | canary alarms | "misses" | JTAG hard recoveries |
|---|---|---|---|---|---|---|
| 09 | test | 119 | 15280 | 46 | 1225 (8.0 %) | 2 |
| 09b | test | 60 | 7560 | 26 | 650 (8.6 %) | 0 |
| 09c | prod | 60 | 4049 | 34 | 737 (18.2 %) | 1 |
| 09d | s4g64 | 60 | 4831 | 45 | 714 (14.8 %) | 0 |

The "misses" are entirely the blind stretch between a self-upset and the
next canary (≈16–27 per alarm), and the alarms sit only in the 40-injection
windows that contain the known bits: test — vector 93 (46 alarms in 102
passes ≈ the 50 % per-trial rate measured directly); prod — idx 126
(`0x401405`, every pass) and 146 (`0x40150E`, about a quarter of passes);
s4g64 — idx 130 (`0x400D16`, every pass) and 141 (`0x001508`, stochastic).
No other vector of the list ever raised the canary in 4 h 39 min of soak
across the three builds. The soak is a supervisor test, not a detection
test; the supervisor recovered every episode (0–2 JTAG hard recoveries per
hour are the debug link, not the design).

> **[2026-11-23 — superseded by §20.4]** The four runs sum to 299 min = 4 h 59 min, not 4 h
> 39. The misses are not "entirely" the blind stretch: in run 09, 185 fall in 180 windows with
> no alarm — the two readback-masked vectors, once per pass. Run 09 was killed by the step
> timeout. No stretch without a re-program exceeds 7.2 min and the same 150 vectors are
> recycled: this is a supervisor exercise, not an endurance result.

### 19.5 Other items

* **cern0 ILA hunt (10, 10b): 0 captures in 50 iterations**, and
  `insert_ila13.tcl` lost 7 of the wanted probes (`sh_busy`, `fifo_empty`,
  `start_error_correction`, `error_correction_done`, `alg_icap_req_i`,
  `alg_dbg*`, `skip_active` — optimised away), so even a capture would not
  have shown the handler state. Still open; needs `mark_debug` on those
  signals before the next ILA build.
* **`0x00091B` (04):** w12/w40 bits never land (`landed=NO`, `first_ms=-1`),
  as do `0x00091A`/`0x00091C`; `0x000918 w12` is seen at 8 ms but reads back
  unchanged. Recorded as a frame the attribution misses (column 18 is the
  start column) — nothing to chase in the scrubber.
* **Silent mis-correction candidate** (03 idx 126, `det=1 exact=0`) was the
  `0x401405` loop, not a mis-correction: under the loop the "readback" is the
  garbage stream, so `exact` cannot be evaluated.
* **0x40150E w41 b5 in 03c** (3× re-test) gave det 0/0, 0/1, 1/1 — the
  first sign that the loop bits are stochastic in prod as well.

> **[2026-11-23 — superseded by §20.1 and §20.5]** (i) The hunt was vacuous: the guard refused
> every injection in column 19, so nothing was planted in any of the 50 iterations. On guard-
> less builds the failure was captured on 2026-11-23. (ii) `0x00091A–C`: not checked against
> the readback mask; the masked-position class of §20.5 is suspected. (iii) `03c_miscorr.log`
> holds three injections of `0x401405 w66 b3` (detected 1/1/1, re-hits 33/36/36, `exact`
> 0/1/1), not of `0x40150E w41 b5`; the last bullet above is mis-attributed, and §19.1 uses
> 03c correctly. `exact=1` under the loop is garbage compared with garbage.

### 19.6 What changed / what is still open

Changed (scripts only, no RTL): `campaign_v3.tcl` (re-program after a
failed vector, `START` argument, `reprog` column); `campaign_v2s.tcl`
(`START`); `loop401405.tcl`, `landcheck.tcl`, `sup_known.tcl`,
`campaign_freeze.tcl`/`freeze_vectors.tcl`, `campaign_noself.tcl`/
`campaign_vectors_noself.tcl`, `map_build.sh` (offline `.ll`/`.ebd` per
build), `selfupset_sup_{prod,s4g64}.tcl` + `selfupset_targets_{prod,s4g64}.tcl.out`
(each build's own essential-bit target list), `hunt_only.sh`,
`night_ila13.{bit,ltx}`, `followup*_steps.txt` (1–10), `sup_known_merge.py`
(merges all `*sup_known*.log` into the directed table above), `night_report.py`.

Open:
1. A hit-storm self-check in RTL (e.g. more than N captures per scan ⇒ raise
   a self-fault flag) would turn the 1.2 s canary latency into milliseconds
   for the loop class; the DEAD class already alarms in 66 ms. Design
   decision, not done unattended.
2. Why `0x401405 w66 b3` is "non-essential" in the `.ebd` yet wrecks readback.
3. Frame `0x40150E` (bottom column 42) is a hot spot in all three placements —
   worth a look at what routes through that interconnect column
   (ICAP data bus?).
4. cern0 ILA: re-insert with the seven missing probes kept.
5. 05c's 11.9 % fatal on the prod list vs 4 % on the test list: placement
   or list purity? A test-build run on the prod-style column set would tell.

> **[2026-11-23 — superseded by §20]** Status of the five items: 1 — a detector exists on an
> unmerged branch, bench only, and counts writing episodes, not captures (§20.7); "66 ms" is
> not a latency. 2 — answered: the bit is essential (§20.5). 3 — answered: column 42 is the
> block-RAM interconnect; the ICAP is in column 34 (§20.5). 4 — done: captured with ILA14 on a
> guard-less build (§20.1). 5 — partly answered: list mismatch on the test side plus a
> residual build effect (§20.5).

---

## 20. 2026-11-23 — audit: what does not hold

Four work passes (an ILA hunt for `CERN_0` on guard-less builds; an offline
decode of the night-run bitstreams; a hit-storm detector on a branch; the
documents brought up to §19) and four audits (RTL, test methods, research,
documentation) ran today. This section records what they overturned. It
withdraws more than it adds.

Sources, all in the repository unless a path says otherwise (the logs of
§16–18 are in `campaign/2026-09-03_matrix/`, those of §19 in
`campaign/2026-09-04_night/`):
`campaign/2026-11-23_audit/{RTL_AUDIT,METHODS_AUDIT,RESEARCH_AUDIT,DOCS_AUDIT}.md`
and `repro/` there; `campaign/2026-11-23_offline/ANALYSIS.md` with its scripts
and `.out` files; `campaign/2026-11-23_ila/` (logs, captures, three scratch
bitstreams; decoder `vivado/ila14_events.py`);
`/home/jvra/Unipi/fpgaMaster-hitstorm/HITSTORM_NOTES.md` (branch
`feature/hit-storm`, not merged).

Evidence classes used below, one per statement:
**measured** = read from a silicon log or capture; **simulated** = GHDL bench,
reproducer named; **read from code** = not run; **inferred** = reasoned from
the other three, alternatives not excluded.

State of the hardware as this is written: **no RTL fix is merged, no new
bitstream of the product has been built, and none of the September campaigns
has been re-run.** Fixes for D1, D2 and D9 (§20.2) are being written and
simulated today on the branches `fix/wd-pcalc-bench` and `fix/alg-veto`; they
are work in progress and nothing below is a result of them. The harness and
coverage-model work in `campaign/2026-11-23_harness/` and
`campaign/2026-11-23_coverage/` is also in progress and is not evaluated here.

### 20.1 `CERN_0`: captured once, and it is a mis-correction

**Why the September hunt saw nothing (§19.5).** The Rev. 1.15 injector guard
(§20.6) refuses every start whose FAR is in columns 19–24, and `CERN_0` lives
in bottom column 19. On `night_test.bit` today the pattern never lands: every
iteration reads `rej=2 NOLAND` (`02_…`, `03_…`, `06_rej_test_c19_d0.log`:
10/10, 6/6, 2/2 — 18 of 18, measured). The first log of the day
(`01_rate_test_fresh_d0.log`, 15 × "ok") used a script without a landing
check and reproduces the September result exactly: fifteen passes on nothing.
That the hunt's own bitstream (`night_ila13.bit`, same RTL) behaved the same
way is inferred. With seven probes optimised away as well, "0 captures in 50"
carried no information.

**Rates per bitstream** (pattern c19 = `0x400988` w50 b2, `0x400989` w50 b1,
`0x40099A` w92 b27, `0x40099B` w92 b27; planted under freeze/HOLD, released;
fresh board per iteration; `cern0_rate.tcl` / `c0hunt14.sh`; all measured):

| logs | bitstream | guard | iterations | not landed | void (AXI) | landed, valid | failed | 95 % CI of failed / landed |
|---|---|---|---|---|---|---|---|---|
| 02, 03, 06 | `night_test.bit` (Rev. 1.15) | yes | 18 | 18 | 0 | 0 | — | — |
| 04, 05 | `night_test.bit`, control pattern c44 (same shape, top column 44) | not applicable | 6 | 0 | 0 | 6 | 0 | 0–45.9 % |
| 07, 08 | `scrubber_injection_wrapper_ila12.bit` (ILA12 build, pre-guard) | no | 12 | 2 | 0 | 10 | 0 | 0–30.9 % |
| 09, 10 | `rev113_ec2be51.bit` (scratch rebuild of Rev. 1.13) | no | 15 | 1 | 2 | 12 | 2 | 2.1–48.4 % |
| 20–23 | `ila14_noguard_scratch.bit` | removed | 20 | 2 | 0 | 18 | 1 | 0.1–27.3 % |
| 24, 26 | `ila14b_noguard_scratch.bit` | removed | 28 | 0 | 4 | 24 | 0 | 0–14.3 % |

Notes on the table. (i) Log 09 prints `RATE fail=3`; two of those three
(`axibad=3`, `rej=2`, `wd=1 drops=3`) are corrupted AXI reads and I count them
void, not failed. (ii) The two valid Rev. 1.13 failures end write-less with
one frame (`0x400989`) dirty and the skip raised — the §16.4 signature. The
ILA14 failure ends with all four frames dirty and the handler writing
continuously. No capture exists for the Rev. 1.13 failures, so that they
begin with the same mis-correction is inferred. (iii) The intervals overlap
everywhere: no dependence on the build is established. (iv) Run 23 was
aborted at iteration 7 (JTAG did not recover). (v) The four void iterations
of runs 24/26 show `0x400988` dirty with 64–89 re-captures and look like the
same class, but the AXI fault makes them unusable.

Pooled over the guard-less scratch builds (runs 20–26): **1 failure in 42
landed, valid iterations = 2.4 %, 95 % CI 0.1–12.6 %.** That is the whole
silicon evidence: one capture.

**The capture** (`20_hunt_noguard_events_i1.csv`, decoded with
`python3 vivado/ila14_events.py … 140`; host verdict in
`20_hunt_noguard_events.log`; measured, n = 1):

| time after release | what the handler and algorithm do |
|---|---|
| 29–30 µs | the pass in progress registers only minors 26 and 27 (syndrome `0x1EFB` each); flush with 2 entries, one frame per subgroup (`sfs=3`). Minors 8 and 9 raised no filtered flag in this pass |
| 76–92 µs | both entries are corrected with `err_corr_single_frame` + `correct_using_parity`: frame := readback XOR (golden ⊕ calculated parity of its subgroup). That parity was recomputed over the whole column and contains the errors of minors 8 and 9 |
| 104–123 µs | next pass registers four frames: minor 8 `0x1004`, minor 9 `0x1002`, **minor 26 `0x1004`, minor 27 `0x1002`**. Frames 26/27 no longer carry their own error; each carries its subgroup-mate's |
| 169 µs | all four syndromes decode to word index 103 (they are check-bit syndromes; the decode has no location for them, D3); the same-syndrome pair rule issues writes that change nothing |
| from 197 µs | the same episode repeats about every 93 µs, with a write each time (`ep_had_write`) |

Host line for that iteration: all four frames dirty, handler busy 89 %,
`ecdone+43615`, re-captures 36 / 6 / 53 / 7, `skipped=0`, `wd=0`. Mark-and-skip
does not engage because its criterion is three *write-less* episodes
(`scrubber_ip.vhd` 850–871, read from code) and every episode here writes.

**Mechanism** (read from code; reproduced in simulation,
`campaign/2026-11-23_audit/repro/run_audit.sh base 1`: two frames written
with a bit that was correct before, then 44 no-op write-backs per ms, skip
silent). The corrector combines two views taken at different times: the
syndrome list and the "single frame in subgroup" flag of the detecting pass,
and the parity difference of the compare pass 37–75 µs later. When the
subgroup holds an errored frame that is not in the list, the single-frame
parity correction XORs that frame's error into the frame it repairs. Nothing
checks the pattern before it is written and nothing reads the frame back.

What is **not** known: why minors 8 and 9 were absent from the first pass. The
capture prints no HOLD/freeze event; the log line says `fz=1`; a gated core
clock at release (D4) would do it, and so would a release with the scan head
between the frames. Neither is shown. The generalisation — any route to an
unlisted errored frame gives the same mis-correction — is simulated for five
routes (§20.2, D2) and measured for this one.

One caveat on the silicon rate: column 19 is one of the columns holding the
AXI interconnect's SRL FIFO (§18.6), which is why the guard exists. The same
pattern in top column 44 lands and is corrected 6 of 6. The simulation
reproduces the mechanism with no dynamic content at all, so the mechanism
does not need it; whether the *rate* in column 19 does is open.

**What this retracts.** §14.3 "no write is ever issued, so there is no
mis-correction" (true of the staged case E in a sampled window, not of the
design). §16.4 "episode bookkeeping across several corrections in one group".
§18.3 "`CERN_0` is a race" (it is timing-dependent; the mechanism is the
partial view). §4 "the mixed code never does this — it either corrects or
declines". §19.5 "0 captures in 50" as an open hunt: it was never planted.
The `exact` verdict of `campaign_v2` (§19.1) reads back the injected frame
only; a wrong write into another frame of the column is invisible to it.

### 20.2 RTL defects D1–D11 (`RTL_AUDIT.md`)

The audit ran the unmodified RTL in a bench generated from `sim/core_tb` with
one addition that matters: every frame write is compared with the bench's
golden image (`AUDIT COMMIT`). The stock bench only waits for the device to be
"eventually clean", which is how D1 passed for three months: it commits one
frame ten times with all 101 words wrong and reports PASS.

| ID | class | defect | evidence | status on silicon |
|---|---|---|---|---|
| D1 | mis-correction | `parity_calculator.vhd` does not clear `start_calc` on the `end_frame_addr` pass exit; the word counter keeps running and the next compare pass accumulates out of phase. Every correction in the column holding `end_frame_addr` writes ~600–1200 wrong bits, about ten times, before converging | simulated (`run_audit.sh base 2`: `new`=1187, 580, 570 …); one-line fix simulated by the audit (`fixB`: 3 good commits). The missing clear is at `rtl/modules/parity_calculator/parity_calculator.vhd` 523–526: the other two exits (521, 530) clear it; I read it myself | **not shown.** On silicon `end_frame_addr = 0x401BA9` lies in bottom column 55, so the code path is taken on every pass over that column (read from code). No campaign vector with a correction verdict lies there |
| D2 | mis-correction | the subgroup-parity write is unverified: it trusts the "single frame in subgroup" flag of the detecting pass | simulated, five routes (hold release, skip expiry, upset between the two passes, masked frame, gated clock); measured once (§20.1) | one capture |
| D3 | mis-correction | check-bit syndromes: all 13 decode wrongly; `0x1400` / `0x1800` decode to real data bits (word 6 bit 0, word 37 bit 0), which the pair rule then flips in both frames | simulated (`base 12`); exhaustive decode test `repro/syndrome_check.py`: 3219 of 3219 data-bit positions decode correctly, 13 of 13 check bits do not | decode to word 103 seen in the §20.1 capture; the data-bit flip not seen |
| D4 | mis-correction, test builds only | gating the core clock (`FREEZE_CLK`) inside a compare pass or a write burst writes garbage frames; the frame buffer keeps a residue and the next ~35–60 corrections are garbage too | simulated (`base 8`, `81`: `new`=844, 1106) | not shown; affects every freeze-based result in principle. Software freezes only when `icap_idle` reads 1, milliseconds earlier over JTAG |
| D5 | mis-correction, latent | a masked (dynamic) frame is filtered from detection but folded into the parity; a content change there is imported into the next frame corrected in its subgroup | simulated (`base 5`) | none on this design (the two masked-frame entries are outside the geometry) |
| D6 | silent non-correction | a golden re-init with an upset present learns the upset; the frame is rewritten unchanged for ever | simulated (`base 4`: 58 no-op commits, no skip, no alarm) | the re-init-with-error events of §13.1 and §15.1 (1 in 150, 1 in 600 vectors) are consistent with it (inferred) |
| D7 | silent non-correction | frames `0x401BA9` and `0x401BAA` are probably outside every pass | read from code, open | campaign vector 141 at `0x401BA9` reads `detected=0` |
| D8 | livelock | no-op write-backs count as writes, so mark-and-skip never fires | simulated; measured (§20.1) | one capture |
| D9 | hang recovery | the watchdog cannot fire (§20.3) | read from code; simulated on the verbatim process; netlist | absent from every build since 2026-09-01 |
| D10 | hang recovery | the watchdog hold-off list covers exactly the states in which a handler hang occurs (`sh_busy`, injector request, `enable = 0`) | read from code | moot until D9 is fixed |
| D11 | hang | states left by one event only; the arbiter keeps two registers that must agree; the sync sequence retries for ever | read from code; part is speculation, marked so in the audit | needs an upset in scrubber logic |

The property "never write a frame worse than it was found" does not hold. The
audit lists thirteen paths (its §3, V1–V13): eight simulated on the unmodified
RTL, four read from code, one speculative. Two of the simulated ones need
nothing but flight conditions (V1 if D1 applies on silicon; V2, a partial view
after a mark-and-skip expiry, simulated with a shortened timer). What does hold: a
second upset in the *same* frame between detection and write is preserved,
not amplified, and the syndrome-located single-bit path writes only the
decoded bit.

Smaller items read from code (C1–C6): the "128 clean groups before flush"
counter is loaded with 0; `fault_injection => false` leaves a channel undriven;
S must be a power of two and nothing asserts it; one row per half and 56
columns are literals. One slip in the audit itself: C6 says the 8-bit scan
counter wraps "every 256 frames (2.6 ms)"; 256 × 1.01 µs is 0.26 ms.

Bench coverage (audit §7): the second phase of the algorithm FSM (pair rule,
last-single rule, uncorrectable bookkeeping — rows 5–7 of its decision table)
is never entered by the stock run; check bits are modelled as data; the three
"mid-correction" checks land their second upset 30 ns *after* the first
commit. By the audit's reading, roughly 40 % of the algorithm FSM is outside
the stock bench (an estimate from reading, no tool figure).

### 20.3 The watchdog has been absent from every build since 1 September

`scrubber_ip.vhd:240` declares `wd_cnt : integer range 0 to 16777215`; the
generic default is `wd_timeout_cycles = 268435456` (line 40); the only fire
condition is `wd_cnt = wd_timeout_cycles` (line 1129). A 24-bit counter cannot
reach 2^28. I checked the declaration and the generic myself.

* Synthesis: `…scrubber_wrapper_0_0_synth_1/runme.log:282`, `[Synth 8-6014]
  Unused sequential element wd_cnt_reg was removed`. The netlist has no
  `wd_cnt` and no `wd_fires`; the live-word port is 29 bits wide, three bits
  constant (read from the netlist by the documentation audit).
* Simulation (`repro/wd_repro.vhd`, verbatim process): default generics hit a
  bound check at 2^24; with a 24-bit wrap, 0 fires in 3 s of a hung scrubber;
  with the old 2^23 timeout it fires at 83.9 ms.
* Reports: S2G64 and S2G64-watchdog-off differ by 6 flip-flops (3114 vs 3108),
  which is `wd_hold` (5) + `wd_rst` (1); a 28-bit counter plus the fire counter
  would be 36 more.
* Logs: 1084 of 1087 printed live words read `wd=0`; the three exceptions are
  corrupted AXI reads.
* The bench passes because it overrides the generic (`core_tb.vhd:106`,
  `wd_timeout_cycles => 20000`).

History, so that this is not overstated: the watchdog of 29 August (commit
2e3d134, timeout 2^23 = 84 ms) fits the counter, was in the netlist, and fired
on silicon — it is the one that re-learned injected errors as golden. Commit
6304ccc (1 September, Rev. 1.8) raised the timeout to 2^28 and left the range.
Everything introduced in that commit and after — the hold-off list,
`preserve_init`, the 2.7 s timeout — has never run on silicon.

Consequences for this file:

* §17.1's A/B ("watchdog on vs off … recovered by the watchdog: 0") compared
  two builds that are functionally the same. Its verdict — "no measurable
  protection against configuration upsets" — is withdrawn as untested, not
  reversed. The differences between the two columns (16 vs 7 DEAD) are two
  placements and the per-bit scatter, nothing else.
* §15.4: no watchdog fire is recorded anywhere in that episode. The hang was
  removed by the 4096-cycle request release on the algorithm side. "The
  watchdog caught it once its hold-off was qualified" (§17.1, ledgers of §17.6
  and §18.5) has no evidence behind it.
* The verdict term "no watchdog fire" in `campaign_honest` / `v2` / `v3`
  cannot fail. Every campaign since §13 carries it.
* The methods audit graded the A/B vacuous for 9 of 16 DEAD trials on timing
  grounds (verdict at ≈1 s, timeout 2.68 s). With the counter gone it is
  vacuous for all of them. The same audit reads `wd_delta = 3` on
  `CERN_405` (`06_replay_S2.log`) as "three real watchdog fires"; against the
  netlist that cannot be, and the final live word of that log (`1hot=111
  grant=111 alg_dbg=1f`) is a corrupted read. I side with the netlist
  (inferred).

Ledger rows after today: watchdog — **bench only; not present in any silicon
build since Rev. 1.8; fix in progress, not built.**

### 20.4 Methods audit: grades, and every claim withdrawn or re-worded

`METHODS_AUDIT.md` recounted each headline number of §13–19 from the CSV rows
of the logs and asked of each verdict whether it could have failed. Counts
matched this file except where marked. Grades over 42 claims:

| SOLID | WEAK | VACUOUS | UNVERIFIABLE | WRONG |
|---|---|---|---|---|
| 15 | 13 | 7 | 4 | 3 |

Intervals below are Clopper–Pearson, two-sided 95 %, computed by me today:
lower = B(0.025; k, n−k+1), upper = B(0.975; k+1, n−k), B the Beta quantile
(lower 0 when k = 0, upper 1 when k = n).

**Withdrawn**

| claim (where) | why | what is supported instead |
|---|---|---|
| Beam replay "299 / 300 corrected" (§16.3, §16.5); "354 / 355", "300 / 300" (§19.3); 653 of 655 in the documents | `replay.tcl` has no landing check, no scan-alive check and no readback; its pass condition is met by an event that was never planted. A held capture (`seen_held` ≠ 0) exists for 11 of 300, 3 of 355 and 3 of 300 — 17 of the 955 events — plus the three single-event re-runs of `CERN_405` (`14_replay_405a/b/c.log`): **20 events in all** (the audit writes "20 of 955"). In runs 06 and 07 the Rev. 1.15 guard refused every event in columns 19–24: 113 of 355 and 85 of 300. Run 07's events are the same 300 as §16.3's | planting was observed in 20 events; 18 were corrected (90 %, CI 68.3–98.8 %) and 2 were not (`CERN_0`, `CERN_405`). Both failures fall among the 20 |
| "Correction is sequential … the refined rule agrees 297 / 300" and the coverage table that follows (§16.3); "the model stays conservative" (§19.3) | the rule was relaxed to match 26 "passes" of the verdict above; one of the 26 has any held observation. On the 20 evidenced events the model erred twice in the optimistic direction | the sequential rule is a hypothesis. Case E′ of §14.2 is its only other support and has no landing evidence either |
| "The watchdog gives no measurable protection against configuration upsets" (§17.1, §17.6, §18.5) | §20.3 | not tested |
| "A: N = 1 … 16 singles in distinct columns, all corrected within the first pass, every N" (§14.2) | seen while held: 3 of 4, 5 of 8, 8 of 12, 7 of 16; after release 15 of 16 have no capture time | N = 1 shown; at most 7 of 16 shown to exist. §13.4's `multi.log` (N ≤ 8, 8 of 8 seen) stands |
| "The DEAD class already alarms in 66 ms" (§19.2, §19.6) | 65–66 ms is the first heartbeat call after the injection; all alarm times sit on the script's loop grid (65, 450, 1215, 1602, 1988, 2370 ms). It reads equally as "already dead before this injection" | no fault-latency figure exists |
| "85 % self-corrected, 6–7 % fatal" and "~88 % / ~4 %" *as essential-bit rates* (§16.1, §16.5, §17.6, §18.6); "Controls were clean" | the target lists are one frame off (§20.5); 105 of the first 300 trials are in columns 19–24 where the injection itself can hang the bus; "corrected" has no readback and passes on a dead scan (nine rows `detected=1, corrected=1, scanning=0`); the control arm is 7 and 14 trials, 1 BLIND in 14 | per **listed** bit: 249 / 293 = 85.0 % (CI 80.4–88.9) not re-captured, 19 / 293 = 6.5 % (3.9–9.9) fatal; without the AXI columns 253 / 286 = 88.5 % (84.2–91.9) and 11 / 286 = 3.8 % (1.9–6.8), on a build the list did not come from |
| Test-build supervised rate "4.0 % over 402 trials" (§19.2) | n is 200 per run (the summary prints the loop index after the break); 05 and 05b are the same 200 targets in the same order; the list was built from the 3 September matrix `S2G64.bit`, not `night_test.bit` | 4 of 200 targets reproducibly fatal = 2.0 % (0.5–5.0), a lower bound on a mismatched list |
| Coverage "S = 4: 100 %" (§16.3) | the model counts frames with a zero Frame-ECC syndrome as corrected; §14.1 measured exactly such a pattern (`0xF000`) as "not seen". CERN has 93 such frames (23 on static bits) | see "Re-worded: coverage" below |
| "4 h 39 min of soak"; "the misses are entirely the blind stretch" (§19.4) | 119 + 60 + 60 + 60 = 299 min = 4 h 59 min. In run 09, 185 misses fall in 180 windows with no alarm: the two readback-masked vectors, once per pass. Run 09 was killed by the step timeout; no stretch without a re-program exceeds 7.2 min; the same 150 vectors are recycled 102 times | a supervisor exercise, not endurance evidence. The counts in the table are right |

**Re-worded**

| was | is |
|---|---|
| "detection latency 5 ms median / 6–8 ms max" (§13.1, §15.1, MATRIX) | detected within one scan pass; pass under 17 ms (a JTAG-limited bound). The 4–6 ms figure is the host poll floor: the clock starts after `inject` has already slept 20 ms past the release, and the hardware counter puts the capture 33–44 ms after Start, inside that sleep. From the counter's spread: release to capture ≤ 10.6 ms |
| "147 / 150 (148, 149) detected and corrected" (§13, §15) | detected, and not re-captured in 0.8 s; correction not read back before `campaign_v2`. 147 / 150 = 98.0 % (94.3–99.6); 149 / 150 = 99.3 % (96.3–100). Three different 150-vector lists carry that name (§13: 44 vectors in columns 19–24; §15: 41; §19: none) |
| "exact restore 149 / 150" on prod v2 (§19.1) | the readback is the injector reading (and rewriting) one frame through the path under test. In run 03, 26 rows have `exact=1` with `detected=0`. Quote it for detected rows only |
| "prod scores 146–147 / 150" | with re-programming after each failed vector, a protocol written that morning. Without it: 123 / 150 = 82.0 % (74.9–87.8) |
| "S even-multiplicity frames per column" (§15.2) | the (S+1)-th fails (measured on two builds each); up to S pass a verdict that has no landing check, one run per case |
| "the 2·G store is the cross-group capacity" (§15.3) | one run each way (4 dirty vs 0); the set includes column 20 |
| "no write is ever issued, so there is no mis-correction" (§14.3) | no algorithm request in the sampled live word for case E. `S4G64/conc.log` shows 40 algorithm-request samples at the limit: writes do occur |
| supervised rates, prod 11.9 % and s4g64 7.0 % of "201 trials" | 24 / 200 = 12.0 % (7.8–17.3) and 14 / 200 = 7.0 % (3.9–11.5), per listed bit. Each "alive" target is injected a second time unobserved (`selfupset_sup.tcl:51`); the window is 2.5 s where alarms were measured up to 4.6 s; no sham arm |
| directed rates (§19.2) | lower bounds, "alive" is censored at 4 s: 42 / 63 (53.7–78.0 %), 45 / 63 (58.7–82.1 %), 36 / 68 (40.4–65.2 %), 11 / 63 (9.1–29.1 %) |
| "recovery 4.3 s" | the time of a JTAG re-program plus fixed sleeps: a script constant (4288–4363 ms in every run) |
| "every self-upset mode found is caught by the supervisor layer" | …by a host-side Tcl monitor over JTAG. A PS-side supervisor is not implemented and its recovery time is not measured |
| s4g64 v3 correction latency "64 / 80" (§19.1) | 60 / 88 by recount of the PASS rows |
| LUT / FF / BRAM in §15.1 | whole test design (PS wrapper, AXI interconnect, injector, scrubber). The scrubber wrapper alone is the out-of-context figure of §13.7 (2911 LUT / 2577 FF / 20 BRAM, a Rev. 1.10 report) |

**Re-worded: coverage** (99.45 / 99.46 %, 99.80 / 99.73 %, 99.80 % / 100 %;
§4, §15.1, §16.3). The arithmetic reproduces (research audit, appendix A).
What the numbers are: a capacity model's corrected fraction of upset-bearing
*frames*, 96.7 % of which are single-bit frames any ECC-only scrubber repairs;
38.6 % of the CERN "CLB upsets" (18,064 of 46,812 records) are masked dynamic
bits, not configuration cells; zero-syndrome frames are counted as corrected;
the model has no mis-correction outcome; the window is the beam readback
interval (40.8 s median at CERN), not a pass; and the data are from other
devices — CERN from an XC7Z020, GSI from a larger part (frame index up to
32,965, six row addresses; I checked the CSV; which part is not established).
MATRIX.md and §15.1 still print the pre-§16.3 figures. A second model
(`coverage_v2.py`) is being written today; until it exists, quote these
figures only with the qualifiers, and not "100 %".

**Correction latency, reconciled.** Three figures, one counter
(`STATUS[31:24]`, 4 µs steps), three builds: 36 / 40 µs mid-column /
column-last on the 29 August build (18 injections, before the merge-state
rework); "80 µs typical" in §2 (1 September build, asynchronous read, 11 of
20 saturated); **60 µs median / 88 µs max** on the Rev. 1.15 night builds
(per event, about 1100 PASS rows, same distribution on three builds). The
last is the one to quote, with its revision. The counter runs from the
capture latch to the next change of the correction-done counter.

**Holes the audit ranks above everything else** (its §6): no independent
golden comparison exists anywhere — nothing reads the device back through
JTAG or PCAP against the bitstream; 1049 of the 3251 scanned frames (32.3 %:
bottom columns 0–17, columns 28–33) are where the injector's write does not
take, and nobody has shown that a *correction* write takes there; the night
list can reach 1255 frames (38.6 %) and hit 145; single-bit vectors only;
one board, one placement per configuration, one seed. On the 32 % region the
two analyses disagree and I cannot settle it from files: the offline decode
says those FAR columns hold no PL tiles on this part (so there is nothing to
upset), the methods audit says an untested write path. A landing test with
readback is step 1 of the re-run plan.

### 20.5 Offline analysis of the night-run bits (`ANALYSIS.md`)

No board. Two of the three night builds have no routed checkpoint (`map_build.sh`
wrote to `/tmp`; each build overwrote `impl_1`), so the bitstreams themselves
were decoded against the prjxray database. The decoder was validated on s4g64,
the one build with a checkpoint: 76,098 of 76,099 decoded interconnect pips
are pips Vivado reports, none is absent from Vivado's list. Statements about
prod and test nets are therefore physical (site pins), and their *function* is
inferred from the s4g64 netlist of the same RTL.

**The `.ebd` was read one frame early.** The essential-bits file has one
leading pad frame (101 words) that the `.ll` offsets do not have;
`vivado/selfupset_ebd.py` indexed it without the pad. Proved three ways
(`ebd_align.py`: share of the bitstream's 1-bits that fall on essential bits is
95.6 % at +101 words, 80.9 % at 0; `ebd_check.py`: with the shift all 714,647
select bits of used interconnect muxes are essential; `list_vs_bit.py`: each
list, re-read one frame later, covers 100.0 % of the 1-bits of its own
bitstream). Consequences:

| what §16–19 said | what holds |
|---|---|
| target lists are "the essential bits of the scrubber's columns", control arm "non-essential" | all three lists are shifted by one frame: 81.4 % / 82.2 % / 80.7 % of the "essential" entries are essential, 5–9 % of the "control" entries are |
| "each build with its own target list" (§19.6) | the test list matches the 3 September matrix `S2G64.bit` at 100.0 % and `night_test.bit` at 57 % (chance level). Prod and s4g64 lists match their bitstreams |
| "402 trials" on the test build | 200 targets, twice, same order (fixed seed) |
| prod's list is "purer" (§19.2) | same 13 bottom columns and the same class mix as the test list |
| — | **no list contains the interconnect columns that have no flip-flop anchors: 22, 25, 34, 39, 42, 46, 49.** The column-42 class is absent from every supervised rate, so all of them under-count |
| `0x401405 w66 b3` is "non-essential" (§19.1, open item 2) | **it is essential** in prod. Closed |

Per trial, classified by decoding the bitstream that was on the board
(`q5.py`): a bit in a *used* routing mux was fatal in 16 of 88 prod trials
(18.2 %, CI 10.8–27.8), 9 of 88 on s4g64 (10.2 %, 4.8–18.5), and for 2 unique
bits of 49 on test; a bit in an *unused* mux was fatal 0 of 21 and 0 of 34 on
prod and s4g64. Prod worse than test per used-mux hit is likely real (Fisher
p ≈ 0.02 on weak statistics); prod against s4g64 is not established; whether
the cause is placement or the `TEST_MODE_G` logic cannot be separated offline.
Open item 5 of §19.6 is therefore partly answered: list mismatch on the test
side, plus a residual build effect.

**`0x401405 w66 b3` (prod), open item 2.** It is an unset select bit of a used
routing mux (INT_L_X16Y32 `WW4BEG2`). Setting it connects a second, live,
65-sink net (a parity-memory write-data bit) onto a routed net that ends at a
carry-chain slice whose sum bit feeds, through one LUT, the register driving
`ICAP_X0Y1/I7` (proved physically). The victim is therefore an operand of an
adder in the ICAP controller's command / write-data path (inferred, from the
s4g64 names `icap_ctrl/icap_wrdata_reg[*]`; no prod checkpoint survives). It
is not the parity path and not a "readback path" (§19.1). A corrupted command
word explains the garbage readback, the nonsense FAR, the re-capture on every
poll and the uselessness of a soft reset.

**Frame `0x40150E` / FAR column 42, open item 3.** Column 42 is
`BRAM_L_X18` + `INT_L_X18`: the interconnect column of the middle block-RAM
column (`RAMB18_X1`), through which every pin of those memories enters and
leaves the fabric. It has no flip-flops, hence no `.ll` anchors. The ICAPE2
and FRAME_ECCE2 primitives are in column 34, bottom half, eight columns west.
The failing nets are single read-data or write-data bits of a parity memory
(proved for the sites; which memory instance, not transferable from s4g64).
So the column-42 loop is the parity data path (inferred, high confidence).
Correction to §19.1: `0x40150E` is hot in **prod and test**; the s4g64 hot bit
is `0x001508`, the same interconnect column in the top half. What the three
placements share is the column, not the frame.

Every directed bit of §19.2 is a select bit of an interconnect mux that is in
use in exactly the build where it is fatal and unused where it is harmless
(`flip.out`, proved). Flip-flop TMR does not cover this class: the net between
a voter and its sink is still one wire.

**The two vectors that fail 11 of 11.** `0x40111B w33 b27` (a frame of the
configuration-centre block, column 34 minor 27) and `0x001308 w50 b18` (clock-row
bits of column 38 minor 8) are excluded by Vivado's own readback mask (`.msk`,
s4g64) and are 0 in all 14 bitstreams in the repository. They are positions
that are not writable configuration cells (mask and constant value proved;
"no physical cell" inferred — the mask also covers dynamic bits, but a
dynamic bit would accept a write). They are not injector failures and nothing
is missed: **the list has 148 valid vectors.** The matrix-era misses at
`0x00091A–C` (§15.1, §19.5) have not been checked against the mask; the same
class is suspected, not shown. `gen_vectors.py` has no mask filter.

Smaller corrections: word 45 is an ordinary tile row (Y22); the clock row is
word 50 only (§16.1). Columns 0–17 and 28–33 hold no PL tiles in the prjxray
grid (see the last paragraph of §20.4 for why that does not close the
question).

### 20.6 Rev. 1.15, recorded late: the injector FAR guard

Rev. 1.15 was committed on 3 September at 23:56 (f44034c) and built into all
three night bitstreams, and this file never described it. It changes what
several §19 results mean.

`fault_Injection_axi_interface.vhd`, process `far_validity_p`, evaluated
combinationally on the FAR register (0x00): a start (CTRL bit 2) is forwarded
to the injector only if the FAR is block type 0, row 0, column < 56 and minor
within the per-column table; otherwise it is refused and **STATUS bit 6**
(`inj_reject_invalid`) is latched. A FAR in **columns 19–24** (either half,
the AXI interconnect's SRL FIFO, §18.6) is refused with **STATUS bit 7**
(`inj_reject_dynamic`). Both flags are latched on the rising edge of CTRL
bit 2 and are cleared neither by reset nor by the capture acknowledge (read
from code).

Measured (`campaign/2026-09-04_night/01_guard.log`, `guardtest.tcl`, n = 5):
two invalid-minor FARs (`0x000B21`, `0x001121`) refused with bit 6; two
dynamic ones (`0x400A23`, `0x000A23`) with bit 7; a valid one (`0x001304`)
accepted with no self-diff; no neighbour frame corrupted in any case.

What the guard did that was not noticed at the time:

* every replay event re-targeted into columns 19–24 was refused: 113 of 355
  (run 06) and 85 of 300 (run 07). `replay.tcl` does not read the reject flags
  (§20.4);
* the `CERN_0` hunt planted nothing (§20.1);
* `readframe` is a mask-0 read-modify-write through the same start, so frames
  in columns 19–24 cannot be read back either;
* `campaign_v2/v3` do read the flag (`rejected` column), which is one reason
  their verdict is the best in this file.

Holes (read from code, RTL audit §6.7): the request bit (CTRL bit 1) is not
guarded, so a refused FAR still takes the ICAP grant; a refused start leaves
CTRL bit 2 set, and writing a valid FAR afterwards starts an injection at
once; the guard is on the AXI side only; word 50 bits 0–12 are injectable
(useful, and the ingredient of §20.1); it does not look at the scrubber's
state. Also read from code and untested: `board_up` in `lib.tcl` writes `0x7`
with FAR still 0, which the guard refuses, so STATUS bit 6 reads 1 after
every bring-up until the first valid start.

"No RTL change after the guard" (TRM Rev. 1.15) is true functionally. HEAD
(c60f688) carries `mark_debug` attributes on `scrubber_ip.vhd` and
`syndrome_handler.vhd` for the ILA14 probes; a build from HEAD does not
reproduce the archived utilisation exactly.

### 20.7 Hit-storm detector: bench only, and it covers the writing loop only

Branch `feature/hit-storm` (one commit, 6e7da35, "Rev. 1.16"), design notes in
`HITSTORM_NOTES.md`. Not merged, not synthesised, never on the board.

First, a correction to §19.6 item 1, which proposed "more than N captures per
scan". The night logs do not support that quantity. `hits/800ms=36` is the
poll ceiling of the host loop (every poll found a fresh capture), not a rate,
and the `0x401405` loop captured one address only. A legitimate 16-upset
burst produces more detections per pass than the loop does. What separates
the loop from load is that the scrubber keeps *writing* and never scans clean.

What was built: a count of correction episodes that wrote since the last
clean scan pass; at `hit_storm_limit` (64) a sticky `self_fault` is raised
and no new episode starts; cleared only by the raw reset or an acknowledge.
New register bits: CAPFLAGS bit 3 (the flag), CTRL bit 14 (acknowledge, a
level), wrapper port `SELF_FAULT`.

| claim | status |
|---|---|
| flag rises on a writing loop at the limit (64 write-backs, 5.42 ms in the bench); inhibit, sticky, acknowledge, re-arm | simulated |
| quiet on HOLD, on the write-less beyond-capacity livelock, on the existing checks | simulated (S2G64, S4G64, S4G128) |
| quiet on a 16-frame burst | simulated, S2G64 only (at S = 4 the burst never comes clean — that is D1, §20.2, not the detector) |
| the bench check fails with the detector disabled | simulated |
| the `0x401405` loop on silicon produces counted (writing) episodes | inferred from one STATUS sample per log |
| latency on silicon; no false alarm in a campaign, soak or replay; synthesis, timing, the AXI bits | not done |

What it does **not** cover: the write-less loop class (`0x40150E` and
neighbours — the 67–71 % BLIND bits of §19.2), which is by construction the
case it must not alarm on and which mark-and-skip masks only after 2–3 s;
the DEAD class; an episode that never ends; a loop whose event is filtered;
damage to the detector's own ten flip-flops. It is aimed at the writing
livelock of §20.1 and the `0x401405` class; neither has been shown to trip it
on silicon, and the §20.1 stimulus has not been run against it in the bench.
By the time the flag rises, 64 writes have already happened.

### 20.8 What remains solid

The methods audit graded fifteen claims SOLID. They are, with their limits:

| claim | evidence | limit |
|---|---|---|
| scan pass: 2.127 s before the geometry fix, under 17 ms after (§13.2) | re-capture on every JTAG poll; hardware-counter spread bounds release-to-capture at 10.6 ms | a bound; "≈ 6 ms" is arithmetic |
| post-thaw recovery clean (§13.3) | 8 of 8 (CI 63.1–100 %) | small n |
| the injector lands one upset per grant; request-first lands both (§13.4) | 16 of 16 (79.4–100 %) | — |
| N = 2 … 8 upsets planted and all seen under HOLD (§13.4, `multi.log`) | 8 of 8 | planting only |
| scrubber wrapper without test logic: 2911 LUT / 2577 FF / 20 BRAM, no BUFGCE (§13.7) | tool report | Rev. 1.10 |
| capacity **negatives**: two even-multiplicity frames in one subgroup stay dirty (§14.2 E, G); the (S+1)-th frame per column fails (§15.2) | 3 of 3 plus four builds; a dirty frame proves it was planted | the positives are weak |
| resources and timing per configuration (§15.1) | tool reports | whole test design |
| mark-and-skip engages on a write-less livelock (§16.2) | one run, transitions logged step by step | existence; write-less class only |
| golden byte parity and TMR by bench A/B (§17.2, §18.1) | the check fails with the feature off | bench only |
| test build, night run 02: 148 of 150 detected and restored (§19.1) | `campaign_v2`: capture, no re-capture, frame readback identical before/after, guard flag read. 148 / 150 = 98.7 % (95.3–99.8); the two misses are the masked positions, so 148 of 148 valid | readback is by the injector, of the injected frame only; vector 93 passed on a coin toss |
| prod and s4g64 with re-programming after a failure: 146–147 and 147 of 150 | counts recount | post hoc protocol; 123 without it |
| hardware correction latency 60 µs median / 88 µs max | per-event counter, ~1100 rows, three builds | stops on any change of the done counter |
| the loop and freeze bits are deterministic: `0x401405` 6 of 6 in campaign context, 23 of 23 directed; `0x400D16` 5 of 5, 23 of 23 | fails visibly | one placement each |
| no failed recovery in 330 directed trials (303 + 27) | 0 of 330 (0–1.1 %) | recovery = JTAG re-program |
| soak counts (§19.4) | last CSV row | counts only |

Also solid, from today: the watchdog's absence (code, synthesis log, netlist,
utilisation delta — four independent readings); the `.ebd` offset (three
proofs); the syndrome decode for the 3219 data-bit positions (exhaustive);
the guard's five-case test; the reference encoder for the frame ECC
(`syndrome_check.py`: equals word 50 [12:0] in all 1212 non-zero frames of
`night_prod.bit`).

And what the audits did not touch and I have no reason to doubt: the
autonomous scan itself; single-bit detection and correction on reachable
frames, read back, on three builds; the geometry-aware scan; the ordered
freeze hand-off; the injector protocol; the retractions already made in
§7–§14. The core function works for the case it was mostly tested on — one
upset, one frame, quiescent scrubber. What does not hold is nearly everything
claimed beyond that case.

### 20.9 Fixes in progress, re-run plan, open items

**In progress today, none merged, none built, none on silicon:** the D1
one-line clear (already simulated by the audit); a syndrome-consistency veto
on parity writes for D2 (the frame ECC is linear, so the syndrome of the
pattern about to be XORed must equal the frame's stored syndrome; on the
§20.1 capture `0x1EFB ⊕ 0x1004 ≠ 0x1EFB` would have vetoed both writes; it
does not cover an ECC-invisible unlisted frame); the D9 counter width, with a
bench check at default generics. Harness: landing checks and readback in
`replay.tcl` and the capacity scripts, the `.ebd` offset, a `.msk` filter for
vector lists, log headers with bitstream hash and git revision. Model:
`coverage_v2.py`.

**Re-run plan** (methods audit §8; board time is its estimate):

| step | what | board |
|---|---|---|
| 0 | zero-board fixes; coverage re-print; commit the tree | 0 |
| 1 | landing test with readback in the "never injectable" columns; one JTAG readback-verify of the device against the `.bit` under the `.msk` | 45 min |
| 2 | replay probe, 30 events, full logging (why `seen_held` dies after ~10 events) | 10 min |
| 3 | watchdog re-test on a fixed build; aligned-nibble and adj3 masks with readback | 35 min |
| 4 | capacity with landing checks, S2G64 and S4G64, three repeats | 1 h |
| 5 | replay 300 × S = 2 and S = 4, plantable columns, landing checks | 3 h |
| 6 | 600-vector stratified campaign (new seed, word 50, column ends, sham vectors), three builds | 2.3 h |
| 7 | self-upset, three arms (essential, non-essential, mask-0 sham), corrected lists including the anchor-less columns, fresh board per trial | 2.5 h per build |
| 8 | optional overnight endurance without re-programming | 8 h |

Plus, from the RTL audit: one injection at `0x401B84` with frame readback
every millisecond (D1 on silicon), one at `0x401BAA` (D7); from the hit-storm
notes, its six silicon tests; and the c19 reproducer × 50 on a build with the
veto. Steps 1–5 are about 5.5 h of board time.

**Open**

1. Why minors 8 and 9 were not registered in the first pass of the §20.1
   capture.
2. D1 and D7 on silicon.
3. Whether a correction write takes in bottom columns 0–17 and 28–33.
4. Whether a parity mismatch without an ECC flag raises anything (the
   `0xF000` case of §14.1); the aligned-nibble class is undetectable
   otherwise.
5. What the corrector does to a frame holding live SRL / LUT-RAM bits
   (columns 19–24 are refused to the injector, not to the corrector).
6. The write-less self-upset loop class has no in-core detection faster than
   mark-and-skip.
7. `0x00091A–C` against the readback mask.
8. Which device the GSI 2019 data come from. *(Answered 24/11: XC7Z045 / XC7Z035 die, §21.5.)*
9. A supervisor that is not a host script; an independent golden readback.
10. The residual prod-versus-test difference per used-mux hit.

### 20.10 Index of the in-place corrections made today

Each is a dated blockquote under the original text, which is left as it was:
§2 (three correction-latency figures), §4 (mis-correction; coverage; the
3.3 ms scaling), §12.4 (two-bit masks, retracted in §14.1 and left behind),
§13.1, §14.2, §14.3, §15.1, §15.2, §15.4, §16.1, §16.2 (3.5 s vs 5.37 s, reconciled from the
script; the flag that is not readable), §16.3, §16.4, §16.5, §17.1, §17.6, §18.3, §18.4
(columns 19–23 → 19–24), §18.5, §18.6, §19.1 (four places), §19.2 (two),
§19.3, §19.4, §19.5 (the hunt; `03c`), §19.6 (items 1–5).

Things I found wrong or contradictory in the audits while checking them
against the sources: the methods audit's "three real watchdog fires" (§20.3);
its "9 of 16" for the watchdog A/B, superseded by the netlist; "20 of 955"
(17 of 955 plus three re-runs); the RTL audit's 2.6 ms (0.26 ms); "the
watchdog never existed in hardware" as first reported to me — it existed for
three days in August; the research audit's interval for 1 of 42 (0.06–12.3 %;
I get 0.06–12.6 %); FINDINGS' own n = 201 per supervised run (200); and the
unresolved disagreement between two audits on the never-injectable columns.

---

## 21. 2026-11-24 — coverage model v2 and reliability

Written 24/11/2026 from the outputs of 23/11 in `campaign/2026-11-23_coverage/`
(`COVERAGE_V2.md`, `intervals.md`, `reliability.md`, `out/results.json`,
`out/provenance.json`, `out/reliability.json`, `out/tables.md`, `fig_*.png`) and
the script `campaign/2026-09-01_validation/coverage_v2.py` (next to the untouched
`coverage.py`). Python only: **no board, no Vivado, no simulator**. Everything in
this section is a model figure or a first-order estimate, not a measurement of
the implementation. Numbers were checked against those files today; nothing was
re-run.

### 21.1 Why the old headline is replaced

The headline of §4 and §16.3 (99.80 % of upset-bearing frames at S = 2, 100 % at
S = 4; 100 % at GSI) is reproduced exactly by `coverage_v2.py --legacy` (66 of
32,691 CLB-type upset frames uncorrectable at S = 2, 0 at S = 4, 0 of 7,101 at
GSI). It is withdrawn as a coverage claim because it (i) counts frames, not
events; (ii) includes masked dynamic bits (38.6 % of the CERN CLB records: LUT-RAM
and flip-flop capture cells of the test circuit, user state); (iii) assumes every
upset frame is detected; (iv) treats a whole 40.8 s readback as simultaneous;
(v) has no baseline. v2 computes the Frame-ECC syndrome of every frame (zero
syndrome = never registered), replays the RTL decision table of `RTL_AUDIT.md`
section 2 pass after pass, compares every write with the golden state, classes
each event as corrected / uncorrected-detected / undetected / mis-corrected,
reports static bits separately, defines single-particle events (connected
clusters in one readback), and runs two baselines on the same events: Frame-ECC
single-bit repair, and a model of SEM "enhanced repair" as documented in PG036
v4.1 (one bit, or two bits at consecutive bit-of-frame indices; everything else
detected by the frame CRC and left; no mis-repair assumed). **SEM IP was not
built or run.**

### 21.2 The figures to quote (CERN 2018, XC7Z020, static bits, single-particle events)

18,507 events; 27,657 upset frames, of which 841 multi-bit; 28,748 upset bits.

| scrubber | events corrected | % (95 % Clopper-Pearson) | uncorrected-detected | undetected | mis-corrected | multi-bit frames corrected / 841 |
|---|---:|---:|---:|---:|---:|---:|
| Frame-ECC only | 17,916 | 96.807 (96.543-97.055) | 452 | 13 | 126 | 0 |
| SEM-like enhanced repair | 18,357 | 99.189 (99.050-99.314) | 150 | 0 | 0 | 635 |
| 2-D, S = 1 | 18,041 | 97.482 | 424 | 2 | 40 | 151 |
| **2-D, S = 2** | **18,484** | **99.876 (99.814-99.921)** | 0 | 23 | 0 | 818 |
| 2-D, S = 4, S = 8, G = 32/64/128 | 18,484 | 99.876 | 0 | 23 | 0 | 818 |

* Increment of the 2-D code at S = 2: **+568 events = 3.07 % (2.83-3.33) over
  ECC-only; +127 events = 0.69 % (0.57-0.82) over enhanced repair.** Three
  quarters of the multi-bit increment are adjacent pairs, which enhanced repair
  also corrects; only the 2-D code corrects the 3-bit frames (158), the
  detectable 4- and 5-bit frames and the few non-adjacent pairs.
* GSI 2019 (5,824 events): ECC-only 5,822; enhanced repair 5,824; 2-D 5,824.
  Increment 2 events (0.03 %, 0.00-0.12) over ECC-only and 0 (upper limit
  0.06 %) over enhanced repair. The set has 2 single-particle multi-bit frames
  and cannot test a multi-bit code.
* S = 4, S = 8 and G give nothing beyond S = 2 on single-particle events. They
  differ only when a whole readback is taken as simultaneous, by one event
  (17,378 against 17,377 of 17,401). S = 1 is worse than enhanced repair and
  mis-corrects 40 events.
* The frame-level route from the old headline to this one (99.80 % → 99.642 %
  with detection and the decision table → 99.909 % static → 99.917 % of frames,
  97.27 % of multi-bit frames, 99.876 % of events, 99.68 % of bits) is the table
  of `COVERAGE_V2.md` section 3.1.

### 21.3 "100 %" is withdrawn: 23 undetected static frames

23 static frames (93 over all records), all 4-bit, have a zero Frame-ECC
syndrome: a run of four adjacent bits starting on an even bit. They are 23 of the
45 static 4-bit frames. The scrubber never registers them; no S or G changes
that. A per-frame signature, or a parity mismatch allowed to raise an event
without an ECC flag, would. The baseline's 150 residual events are flagged by its
CRC; the 2-D code's 23 are silent. On the old population (all records, capture
window) "100 % at S = 4" becomes 99.642 % of frames with 93 undetected and 24
mis-corrected frames (all involving masked dynamic bits).

### 21.4 Mis-correction as the model sees it

On static single-particle events at S = 2: mis-corrected 0; exposed to the
partial-view hazard of §20.1: 1 of 18,507. With masked bits included the
single-particle model has 16 mis-corrected events at S = 2 (a zero-syndrome
frame of user state copied into a registered frame of its subgroup), identical
with the syndrome-consistency veto, which cannot see this kind. The veto
converts the partial-view cases into "corrected on the next pass"
(`coverage_v2.py --selftest` reproduces the `CERN_0` capture and its repair
under the veto). Mechanisms and counts: `COVERAGE_V2.md` section 5.

### 21.5 Provenance: devices and frame pairing

* **CERN 2018 = XC7Z020** (10,009 frames; the thesis was right). **GSI 2019 =
  XC7Z045 / XC7Z035 die** (32,969 frames; the two share a die and cannot be told
  apart from frame data). Derived from the readback length against the public
  PL bitstream lengths (u-boot `zynqpl.h`); no other Zynq-7000 part gives 32,969
  frames. The thesis statement that the GSI data are from an XC7Z020 was wrong.
  This answers open item 8 of §20.9. GSI ion, energy, LET and fluence are not
  recorded in the repo. (`COVERAGE_V2.md` section 6; `out/provenance.json`.)
* **Adjacent-frame pairs occur only at minors (2k, 2k+1)**: 9,148 events against
  0 at (2k+1, 2k+2) in the CERN static data, in every column type (28, 30, 36,
  42 minors); 127 against 0 at GSI. Subgroup = minor mod 2 is therefore exactly
  the matched interleave, which is physical support for S = 2 and no support for
  S = 4 or 8. Measured on the XC7Z020 and the GSI part; carried over to the
  xc7z010 by identity of the tiles, an inference. (`COVERAGE_V2.md` section 7;
  `fig_pairing.png`.)

### 21.6 First-order reliability and break-even (`reliability.md`)

Metric: events that end in a reconfiguration (an uncorrected event, or a
scrubber-fatal self-upset). ratio = events the 2-D layer saves / events its
extra logic causes; independent of flux. Central value, and the range over the
stated boxes of the inputs (not confidence intervals):

| event shape | 2-D build | baseline | ratio | range |
|---|---|---|---:|---:|
| CERN-like | S2G64 | ECC-only, SEM-sized (509 LUT) | 3.92 | 1.20-19.4 |
| CERN-like | S4G64 | ECC-only, SEM-sized | 2.92 | 0.87-9.07 |
| CERN-like | S2G64 | SEM enhanced repair (863 LUT) | 1.03 | 0.29-7.73 |
| CERN-like | S4G64 | SEM enhanced repair | 0.73 | 0.20-2.55 |
| GSI-like | S2G64 | ECC-only, SEM-sized | 0.07 | 0.02-0.33 |
| GSI-like | S2G64 | SEM enhanced repair | 0.00 | at most 1.08 with the 95 % upper limit on the increment |

Reading. In a CERN-like environment the S = 2 design is a gain over an ECC-only
scrubber over most of the box. Against enhanced repair **break-even is not
established**. In a GSI-like environment the layer is a loss. S = 4 is never
better than S = 2 (same increment, more logic). The inputs are soft: essential
bits measured on one build (1,091,036 in the whole s4g64 test design; core share
823 k by an assumption on routed pips), the S2G64 core scaled (642 k; 436-675 k),
the SEM-sized baselines scaled from PG036 LUT counts at this design's
essential-bit density ± 50 % (113 k, 191 k), fatal fraction 0.10 (box 0.04-0.28)
from the supervised self-upset runs graded WEAK in §20.4 and applied unchanged
to the baselines. Weighting the residual by a device vulnerability factor of
5-10 % (UG116) lowers every ratio by 10-20; a supervisor that re-programs a dead
scrubber before the next upset moves it the other way. All 23 residual events of
the 2-D code are silent. Accumulation between passes is negligible at 6 ms and at
2.1 s in every environment considered. For scale (sea level, 74 FIT/Mb,
CERN-like shape): 16.8 / 5.47 / 5.37 / 6.71 FIT for ECC-only / enhanced repair /
2-D S2 / 2-D S4.

### 21.7 Confidence intervals for the silicon figures (`intervals.md`)

`intervals.md` gives exact binomial intervals for every claim of the methods
audit's ledger and repeats the audit's status of each. The ones the documents
now use: 148/150 95.3-99.8 %; 148/148 97.5-100 %; 147/150 94.3-99.6 %; 123/150
74.9-87.8 %; 12/12 73.5-100 %; 28/28 87.7-100 %; 16/16 79.4-100 %; 3/3
29.2-100 %; 18/20 68.3-98.8 %; 24/200 7.8-17.3 %; 14/200 3.9-11.5 %; 0/303
0-1.2 %; 1/42 0.1-12.6 %. None of the pass rates reaches 99 % at 95 %
confidence (299 clean trials would be needed).

### 21.8 What the documents now say, and what they must not

The abstract sentence (as in `COVERAGE_V2.md` section 8, used in the English and
Greek theses): replayed through a bit-level model of the implemented correction
algorithm, the static configuration upsets of the CERN 2018 heavy-ion campaign
are corrected in 99.88 % of single-particle events at S = 2 - 3.1 percentage
points more than Frame-ECC repair alone and 0.7 more than a repair that also
handles adjacent double-bit errors - while the remaining 0.12 % (four-bit
patterns with a zero Frame-ECC syndrome) go undetected.

Not to be claimed: 99.80 % / 100 % as coverage; "S = 4 closes the residual"; any
coverage figure from the GSI data beyond "almost no multi-bit frames"; "no
mis-correction"; that the silicon replay confirms the model; a measured
comparison with SEM IP; a reliability figure without its range.

In-place corrections made with this section (dated blockquotes): §4 (coverage
headline and the "essentially 100 %" scaling), §16.3 (coverage table), §20.9
item 8.

### 21.9 State of the fixes and re-runs on 24/11/2026

Unchanged from §20.9 in substance, recorded here because the documents quote it:
RTL fixes for the watchdog range (D9), the parity-calculator `start_calc` exit
(D1), a syndrome-consistency veto (D2), the check-bit decode (D3) and a
no-progress mark-and-skip exist on unmerged branches and have been simulated
only - not built, not on silicon. No silicon re-run has taken place. An
independent JTAG readback and harness landing checks were added
(`campaign/2026-11-23_harness/`); their results have not been reviewed and are
quoted nowhere in the documents.

## 22. Rev. 1.17–1.19d on silicon and the 2026-11-26 record run

Written 27/11/2026 from `campaign/2026-11-24_r117d_run/RESULTS.md`,
`2026-11-25_rev118/README.md`, `2026-11-25_pins/README.md`,
`2026-11-25_rev119/README.md`, `2026-11-26_r119d/README.md`,
`2026-11-26_r119d_run/RESULTS.md` (generated by `summarise.py` 27/11 07:55),
`docs/progress_report_2026-11-27.tex`, and two offline analyses outside the repo:
`thesis-extras/replay-model/replay_model.md` and `thesis-extras/field-rate/`
(`field_rate_r119d.out`, re-run today). One Zybo Z7-10. Every result is fault
injection through the on-chip AXI injector, adjudicated by whole-device JTAG
readback against the bitstream under the vendor mask; **none is a beam
measurement**. Intervals are Clopper-Pearson 95 %. NOTLANDED, REFUSED and VOID
rows are classes of their own and never enter a pass rate. This section
supersedes §21.9: the fixes are merged, built and on silicon.

### 22.1 What changed in the RTL (branch `integ/rev1.17`)

| rev. | change | why |
|---|---|---|
| 1.17 | watchdog counter range and hold-off (D9, D10); parity-calculator start/end-frame exits (D1, D7); no-progress mark-and-skip (D8); handler re-count, syndrome-consistency veto, check-bit decode (D2, D3); frame-buffer flush (D4); hit-storm self-fault (Rev. 1.16 design); correction-guard status at 0x14[13:4] | the §20 defects; the scan stalls and last-column mis-corrections of September |
| 1.18 | watchdog progress on the rising edge of pass-done; injector hold-off bounded by a 21.5 s absolute limit (8 x 2.68 s); escalation after 3 fires without a completed sweep to a sticky `wd_unrecoverable` (0x14 b14, ack CTRL b14); state in three replicas with voters; pin HEARTBEAT (= sweep count bit 0, 0x14[18:15]); SELF_FAULT = hit storm OR `wd_unrecoverable` | on 1.17 one upset could silence the watchdog (stuck injector grant) or trap it in resets that cannot repair a configuration bit |
| 1.18e | block design only: HEARTBEAT, SELF_FAULT to EMIO GPIO inputs 0, 1; SELF_FAULT to IRQ_F2P[0] (ID 61); HEARTBEAT clocks TTC0 | a PS supervisor without JTAG |
| 1.19 | fabric canary (CTRL b15 enable, b16 target load, b17 page at 0x1C, pages 0-3 by CTRL[9:8]); watchdog armed by the first `icap_ready` | detect a scrubber that scans but no longer corrects; a slow boot latched `wd_unrecoverable` on 1.18e |
| 1.19d | canary false-alarm fix (1.19 on silicon: 0 passes, FOREIGN every cycle, dead-man at 8 s) | |

Every new register bit above was checked against `rtl/v1.8/scrubber_wrapper.vhd`
(lines 234-236), `rtl/modules/fault_injection/fault_Injection_axi_interface.vhd`
(CTRL decode, `slv_reg5` assembly) and `rtl/modules/canary/scrubber_canary.vhd`
(page 0 layout) for the TRM rewrite of today. Note: hit storm and
`wd_unrecoverable` are **CAPFLAGS** (0x14) bits 3 and 14, not STATUS bits.

Cost (routed, whole design): r118_test 4150 LUT / 3764 FF (+172 LUT, +259 FF on
r117d; +172..192 / +259..271 over the three builds). Rev. 1.19d: test 4725 /
4189 / 20.5 BRAM, WNS +0.460 ns; prod 4701 / 4134 / 20.5, **WNS +0.055 ns**
(re-placed 27/11, same netlist, place directive ExtraTimingOpt: **+0.267 ns**,
WHS +0.021 ns; now the prod build, list A 172/172 on the board, 22.8);
S4G64 5488 / 4446 / 37.5, WNS +0.543 ns. The prod margin is placement variance on
the core's own path `attr_r_reg -> masked_hit -> syndr_handler/rc_abort_cnt_reg`
CE (11 levels; not the readback compare; the rest of the worst ten end in
`rc_abort_cnt` and `sm_last_*` of the handler, `T2_01_prod_worst10.txt`);
the same structure gave +0.516 on r119_prod; `phys_opt_design` gained nothing.
Canary about 322 FF; watchdog replicas 294 FF + 3 `wd_armed_x`.

### 22.2 Development runs, 24-26/11

* **r117d, unattended 24-25/11** (S1-S7): stratified list A 172/172 corrected
  [97.9, 100] with JTAG after; replay S = 2, 300 events fully planted, 297
  corrected, 3 failed (all `_p0`); self-upset 40/296 fatal (13.5 %).
* **r118, first light 25/11**: the watchdog fires on silicon for the first time.
  A 0x400D1F-type stall (stuck injector grant, NO_WD for ever on 1.17) now fires
  at the absolute limit. Two "findings" of the first screen were artefacts (a
  decode of live[7:3] as fire count; a 9 s window shorter than the 10.7 s episode
  limit). One real miss, 0x40131C w60 b15: configuration port dead, scan FSM
  cycling, watchdog silent by design (the scan is not stalled).
* **r118e pins, 25/11**: pass period from the HEARTBEAT pin 3.40-3.42 ms (TTC0,
  147-148 rising edges/s). On an escalating bit EMIO bit 1 rose ~10.7 s after the
  stall, after 3 fires, in the same poll as 0x14 b14 (0 disagreeing polls in 36
  s); ack clears it, re-arm works. ID 61 shows pending only once enabled.
  Pins-only coverage of real fatals 6/7 [42.1, 99.6]; the miss is BLIND with
  `skip_active` = 1 and a live heartbeat - the class nothing on 1.18 can see. Boot
  side effect: CTRL held 0 for >= 12 s gave 3 fires and the flag.
* **r119 / r119d, 25/11**: boot test (CTRL 0 for 30 s) 3/3 fires 0, flag 0. Canary
  on r119d_test: target 0x401B01 w48 b15, 20/20 plants corrected; idle 600 s 607
  passes, 0 misses, 0 pin alarms, raw 1821 = canary raw 1821, JTAG 0 bits. Pins
  block 5/5 fatals caught [47.8, 100]; 6 ALIVE_UNHEALED were a harness race of the
  canary counter (JTAG 0 bits), fixed with the seqlock `raw_snap` on 26/11.
* **26/11 morning, before the record**: list A canary_hw 0 and 1, 173 corrected
  each, JTAG 0 bits. Discriminating test on the two blind bits of this placement
  (0x401490 w47 b4, 0x40189A w46 b19), 3 runs each: canary ON -> SELF_FAULT from
  the canary (MISS_BUSY) at 1.74-1.87 s, 6/6; canary OFF -> no alarm in 10 s, 0/6,
  host canary confirms blind 6/6. **The canary is what catches this class.** Third
  bit 0x40148A w13 b19: canary ON -> hit-storm SELF_FAULT at 0.65-0.77 s (3/3);
  canary OFF -> no alarm and not blind. Correct alarm (an essential bit was
  upset), interaction not explained. Two harness mistakes that day (a driver dry
  run killed `S3_05`; a Tcl variable clash in `blind.tcl`) cost re-runs, no board
  result.

### 22.3 The record run, 26/11 12:15 - 27/11 07:55 (r119d)

Bitstreams `r119d_test` (sha256 9cde1411...), `r119d_prod` (63c93585...). Pass
criteria in `PLAN.md`, written before the run. **8 of 8 steps done, 0 failed;
every JTAG readback after a test block: 0 differing bits.**

| step | build | result | notes |
|---|---|---|---|
| S1 stratified list B (independent of A, 204 rows) | test | **172/172 corrected [97.9, 100]** | single 102/102, colend 30/30, w50ecc 30/30, w50hclk 10/10; ctrl 8/8, sham 16/16, neg_masked 4/4, neg_refuse 4/4; 0 mis-plants; guard counters all 0 |
| S2 capacity A-H, 3 repeats | test | 9 `_p1` cases 3/3 each | capE, capG (`_p0`): FAILED 3/3, skip engaged, only planted bits left, no wrong bit; model agreement 11/11 per repeat |
| S3 watchdog, 13 stalling bits (from 320 screened) x 5, 32 s | test | recovered 5/60 [2.8, 18.4] (one bit, 21.3-21.4 s); fired without recovery 50 (10 bits); NO_WD 5 (one bit) | ctrl/sham 26/26 quiet; 1 bit not stalled on re-test |
| S4 replay S = 2, 300 events | test | **295 corrected, 3 failed, 1 NOTLANDED, 1 VOID** | `_p1` 272/272 [98.7, 100]; `_p0` 23 corrected, 3 failed; 9 mis-plant lines (6 empty readbacks, 3 whole-frame); + 20 `_p1` end to end without reprogram 20/20 |
| S5 supervised self-upset, 500 trials | test, canary on | essential 274 healed, **25/299 fatal [5.5, 12.1 %]** (BLIND 17, DEAD 8), 1 VOID; non-essential 0/100; ctrl 50/50, sham 50/50 | ALIVE_UNHEALED 0; 25 reprogram + JTAG baselines, 25 clean, recovery 4.26-4.66 s |
| S5 pins-only verdict | | **25/25 [86.3, 100]**; false pin alarms 0/274, 0/100, 0/50, 0/50 | HB first in 16 (210-266 ms ub), SF first in 9 (8 canary, 1 hit storm); all 6 BLIND + `skip_active` fatals by SF from the canary |
| S6 list A | prod | 172/172 injected rows corrected | no JTAG possible on prod; row 149 (neg_masked) landed and PASS, as on every r119 build |
| S7 soak, 14 blocks (13 x 60 min + 34 min = 13.6 h) | test, canary on | 36,585 rows: **31,027 landed injections, all corrected**, + 4,305 control/sham rows OK, 1,253 not landed/refused; 0 failures, 0 VOID | JTAG 0 bits after every block; 0 debug-port recoveries |

Timing on list B: hw_cor_us median 56, p95 76, max 76 (n = 172; prod the same);
hw_scan_us median 1808, p95 3254, max 3443 (prod median 1648). The canary passes
of S5: 7 of the 17 BLIND fatals were flagged only by the canary, at 2.07-2.36 s,
with the heartbeat still toggling; on r118e exactly this class was the miss.

**Named exceptions.** (i) Two JTAG adjudications exited rc=2: `S2_04` capacity
positives and `S4_03` 20-event sample. Cause: a harness exit-status bug, not a
scrubber result (`vivado/rb_cycle.sh` ends with `[ -z "${HLOCK_OWNER:-}" ] && rm
-f $LOCK`, status 1 under a lock owner, so `rb_event_cycle.sh` exits 2 before
`rb_compare`). Compared offline on 27/11: **0 differing bits in both** (22.7).
(ii) The watchdog blind spot, bit **0x40169C w78 b4**: stall in 5/5, no fire in
32 s, `holds_end` empty in the screen line. Explained on 27/11 (22.7): a late
fire (38.3 s) and a blocked escalation with the canary on; the pins catch it.
(iii) The progress line `JTAG rc=0 (0 clean, 1 residual bits, 2 no readback)`
of S1 is the legend of the rc codes, not a result: the compare file says 0 bits.
(iv) S8_02 final idle check `IDLE_NOT_QUIET`: an artefact of the Rev. 1.17 idle
script's mask, which includes the Rev. 1.18 sweep count 0x14[18:15]; all error
and watchdog fields 0 (22.7).

### 22.4 Replay: model vs board, reconciled

The replay script's "model agreement" is the `_p0/_p1` tag of
`gen_replay.predict()` (every multi-bit frame alone in its subgroup), not the
coverage model. On r117d it read 277/300, on r119d 275/298 [88.6, 95.0] - both
times 23 events tagged uncorrectable that the board corrected, and the 3 failures
tagged correctly. `replay_model.py` (offline, on the r117d replay) tested the
suspicion that relocation to injectable columns caused it: refuted - relocation
moves whole events between columns, keeps minor/word/bit (300/300 identical
patterns), the tag is column-invariant, and 7 of the 23 were never moved. The 23
share one shape: at most one multi-bit frame per subgroup next to single-bit
frames; Frame-ECC repairs the singles first, parity then rewrites the multi-bit
frame. Re-evaluated with the RTL decision table iterated to a fixed point (the
`coverage_v2.classify_2d` model behind 99.88 %): **300/300 agreement [98.8,
100]**, including the 3 failures, which it predicts as mis-corrections from
zero-syndrome frames (CERN_45, CERN_204, CERN_391, all bottom column 55, none
moved); the "one multi-bit frame per subgroup" rule gives 299/300 (wrong on
CERN_204, whose 8-bit frame is ECC-invisible). Re-run on the r119d replay itself
(`replay_model_r119d.py`, 27/11): the RTL decision table agrees with the board
on **298/298 events with a verdict** [98.8, 100] (the other 2 of 300: CERN_285
NOTLANDED, CERN_286 VOID); tags 275/300; the 3 failures are the same predicted
column-55 events CERN_45, CERN_204, CERN_391. What this validates is the decision
table on real multi-frame patterns, not the model's other inputs (single-particle
window, static-bit selection, XC7Z020 -> XC7Z010 geometry). Housekeeping still
open: regenerate the `_p` tags from `classify_2d`.

### 22.5 Field estimate, recomputed with the record-run fatal fraction

`field_rate.py` re-run as `field_rate_r119d.py` (generated by `make_r119d.py`,
which adds the record run as an input and changes nothing else) ->
`field_rate_r119d.out`. N = 836,456 essential bits of the 1.19d **test** build in
the injectable columns - the whole design, not the scrubber alone; columns 19-24
and the scrubber's BRAM contents are outside it. λ as in §21 (sea level 74 FIT/Mb;
LEO 800 km quiet 1.16e-12 /bit/s, low 3.5e-13). First-order, not a measurement.

| quantity | record run only (25/299) | pooled, all runs (85/882) | before the record (60/583) |
|---|---:|---:|---:|
| fatal fraction p | 8.4 % [5.5, 12.1] | 9.6 % [7.8, 11.8] | 10.3 % [7.9, 13.0] |
| fatal self-failure, sea level | **5.2 FIT** [3.1, 8.2] | 6.0 FIT [4.4, 7.9] | 6.4 FIT [4.5, 8.8] |
| fatal self-failures, LEO quiet | **2.6 /y** [0.51, 3.7] | 2.95 /y [0.72, 3.6] | 3.2 /y [0.74, 4.0] |
| device upset events corrected per fatal | **97** | 84 | 79 |

Ranges are boxes (λ range x CP limits), not confidence intervals. Homogeneity:
all five runs χ² p = 0.079; without 1.17d p = 0.842 - 1.17d remains the outlier.
Detection: with the canary the pins missed 0 of 30 fatals (record 25/25 plus
first light 5/5; 95 % upper limit of the miss fraction 11.6 %), so the
undetected-fatal rate is <= 0.92 FIT at sea level and <= 0.42 /y in LEO (MTBF
>= 2.4 y), 95 % upper only; without the canary (1.18 + 1.18e, 11/15) it was
1.6 FIT and 0.79 /y. Silent class (alive, own bit not repaired) 2/781 = 0.3 %
[0.0, 0.9]. Reading unchanged from `field_rate.md` §4: in LEO about one fatal
self-failure every four to five months, so recovery cannot be left to the
scrubber; a PS supervisor acting on the pins plus periodic reconfiguration is
needed (the bare-metal PS supervisor now runs on silicon, 22.8).

### 22.6 What is open, and what may now be claimed

Open after the 27/11 follow-up (22.7) and board session 2 (22.8) (items 1 and 2
were closed afterwards by Rev. 1.20/1.20b, see 23.7):
1. Watchdog bound and escalation for 0x40169C w78 b4: mechanism found; fix
   (`wd_abs_sweep_fix.patch`) in progress as Rev. 1.20, not built.
2. Hit-storm threshold not demonstrated: a burst cannot reach 64 on G64. The flag
   has been seen only in self-upset trials (r118e trial 89 at 2.24 s; record
   trial 131 at 128 ms; 0x40148A with the canary on). Counting-rule revision and
   a low-threshold test build in progress (Rev. 1.20).
3. On-chip recovery: the bare-metal PS supervisor runs on silicon (22.8), but
   on small n (6/6 fatals recovered, CP 54-100 %); a larger PS-supervised block on
   Rev. 1.20; the PL image is loaded into DDR by JTAG (boot from SD open).
4. A measured SEM IP comparison (done 27/11 for correction, time and size, see 22.9;
   open: SEM's own fatal fraction and its detection latency with independent injection).
5. Targeted repeat of 0x4015A1 w55 b17 (BLIND in S5, healed in 22.8).
Closed on 27/11: S4G64 on silicon; the two rc=2 JTAG comparisons; the S8_02 idle
check; the replay model on the r119d log. Closed on 27/11 afternoon (22.8):
re-placed prod list A (172/172); the PS supervisor on silicon; the two harness
fixes.

May be claimed: correction of single-bit upsets on two independent stratified
lists (172/172 each, [97.9, 100]) with JTAG adjudication; 295/300 replayed CERN
2018 events with the 3 failures predicted; the decision-table model agreeing with
silicon on 298/298 replayed events with a verdict (300/300 on r117d); S4G64 list A
172/172 [97.9, 100] on 1.19d; a fatal self-upset fraction of 8.4 % [5.5, 12.1] of essential
bits of the design; detection of every observed fatal by the PS-facing pins
(25/25, [86, 100]) with 0 false alarms in 200 control and sham trials; the canary
as the cause of detection of the blind class (6/6 vs 0/6); on-chip recovery by
the PS supervisor of every fatal it saw (6/6, small n) with 0 false actions;
re-placed prod (+0.267 ns) list A 172/172.

Not to be claimed: "100 %" anything; that the watchdog bounds every stall or
escalates every unrecoverable one (0x40169C); that the hit-storm threshold works
as specified (not demonstrated); an on-chip recovery *rate* beyond what 6/6
supports; any beam or field measurement;
that the replay validates the model's event windows or geometry; prod results
equivalent to the test build's (no JTAG on prod), or S4G64 results beyond list A
and the last column; "first on-chip 2-D scrubber" (an
earlier University of Piraeus thesis reports one; the coding scheme was published
by Vlagkoulis et al., IEEE TNS 69(4), 2022).

### 22.7 Follow-up on the board, 27/11 (`campaign/2026-11-27_followup/README.md`)

r119d_test and r119d_s4g64, pass criteria written before each step. No STOP
condition; vivado/, rtl/ untouched.

* **Idle check (S8_02 IDLE_NOT_QUIET).** Only 0x14[18:15] changed - the Rev. 1.18
  sweep counter (`pass_count`, HEARTBEAT = bit 15) - on every ~1.02 s sample;
  frames_d 30.3 M in 30 s (~1.0 M frames/s); wd_unrecoverable, sf, vsticky, veto,
  recount, fbuf, wd_fires, raw_d all 0. With the counter masked (gmask 0x00F87FF8,
  `idle_pc.tcl`) and pass_count required to move: **IDLE_QUIET**. Artefact of the
  Rev. 1.17 idle script. Note: the follow-up README converts the samples to "309
  sweeps/sample, ~3300 frames/sweep, 3.3 ms", but its own mod-16 steps (-3/-4 per
  sample, i.e. ~300 sweeps per 1.02 s) and the TTC heartbeat measurement (147-148
  rising edges/s) give **3.40 ms**, which stays the figure; ~1.0 M frames/s implies
  ~3,430 frames read per sweep (3251 type-0 frames plus per-column overhead,
  not checked).
* **Hit storm (deliberate, limit 64).** ctrl 80, sham 80, below 24: PASS, no flag;
  above 80 x3: **no flag (0/3)**, 80/0/0 corrected/untouched/wrong each; 0/264 wrong
  writes, all recovered, IRQ 61 never pending, H0/H2 JTAG 0 bits. `hit_storm_p`
  counts writing *episodes*; an episode is per G = 64 group and corrects all its
  flagged frames, and the scan has ~51 groups, so no single burst can reach 64.
  The livelock purpose (repeated writes without a clean pass) is unaffected and the
  flag does fire in a real writing loop (record trial 131, 0x40158A w76 b13 BLIND,
  SF from `hs` at 128 ms); latency / pin / IRQ / ack under a controlled test still
  not measured. Counting-rule revision and a low-threshold test build: Rev. 1.20.
* **S4G64 on silicon (r119d_s4g64).** list A, canary ON (0x401B81 w26 b15):
  **injected 172/172 PASS [97.9, 100]** (single 102, colend 30, w50ecc 30, w50hclk
  10), sham 16/16, ctrl 8/8, neg_refuse 4/4, neg_masked 3/4 NOTLANDED + row 149
  landed and corrected exactly (list-label issue; 173/173 counting it); last-column
  set 35/35; canary candidates 20/20, idle 122 passes, 0 misses; every JTAG
  readback 0 bits. Three harness-side fixes in the copied script (canary variable,
  rb_cycle exit status, canoff before attach).
* **Watchdog blind spot 0x40169C w78 b4 (60 s window).** Canary ON (3/3):
  WD_FIRED_NOT_RECOVERED, fires at 38.3 / 59.8 s. The canary's ICAP request
  (`wd_inj`) holds the 2.68 s scan and 10.7 s episode timers; at the grant
  (<= 16.8 s) the hung par-calc pass ends with a `parity_calc_done` edge, taken as
  PROGRESS, which restarts the 21.47 s absolute timer. Each soft reset yields ~1.3
  sweeps before the same hang; the completed sweep clears the consecutive-fire
  count, so **no escalation, ever**. Canary OFF (3/3): fires 2.5 / 13.3 / 24.0 s,
  wd_unrecoverable + SELF_FAULT at ~36 s, as designed. PS-facing pins catch it in
  both: HEARTBEAT dead from t ~ 0, SELF_FAULT via the canary at ~8.5 s. The record
  S3's 50 WD_FIRED_NOT_RECOVERED rows (unrec 0 in 50/50) are inconclusive: the
  32.2 s window is shorter than the 4th expiry (>= 42.9 s). Fix proposed
  (`wd_abs_sweep_fix.patch`: abs timer cleared only by a completed sweep; fire count
  cleared only after `wd_recover_sweeps_c` sweeps; optional bounded grant hold-off),
  in progress as Rev. 1.20. W4 JTAG 0 bits.
* **Offline re-adjudication.** `S2_04_cap_pos_jtag` and `S4_03_replay_jtag20`:
  0 differing bits in both (`S5_*_compare_offline.txt`); rc=2 = `rb_cycle.sh` exit
  status under HLOCK_OWNER (22.3 i).
* **Replay model on r119d** (`thesis-extras/replay-model/replay_model_r119d.py`):
  298/298 with a verdict, tags 275/300 (22.4); on r117d 300/300.
* **Prod timing.** r119d_prod re-placed (same netlist, ExtraTimingOpt): WNS +0.267 ns
  (was +0.055 ns); list A on the board 172/172 (22.8).

### 22.8 Board session 2, 27/11 afternoon: PS supervisor on silicon, re-placed prod (`campaign/2026-11-27_board2/README.md`)

Pass criteria written before each step. Harness fixes of 22.6 item 5 applied first
(`rb_cycle.sh` exit status; `r117_idle.tcl` gmask 0x00F87FF8 + pass_count must
move): `rb_event_cycle` now compares by itself (0 bits, rc=0), idle 30 s
IDLE_QUIET (pc_moves 30, changes 0).

* **Re-placed prod is now the prod build.** r119d_prod, same netlist, place
  directive ExtraTimingOpt: **WNS +0.267 ns, WHS +0.021 ns** (bit sha256
  12621d98...; the record run's placement, +0.055 ns, is history). List A
  regenerated for this bitstream with the record generator line (204 rows, same
  kind counts): **injected 172/172 PASS [97.9, 100]** (single 102, colend 30,
  w50ecc 30, w50hclk 10), sham 16/16, ctrl 8/8, neg_refuse 4/4 REFUSED, 0 FAIL,
  0 VOID, 0 JTAG recoveries, canary end f0/m0. neg_masked: 2 NOTLANDED, 2 landed
  and were corrected exactly (0x40119F w39, as in the record S6, and 0x00141F
  w32) - the generator's "masked" label does not hold on this placement, a list
  expectation, not a failure (174/174 landed plants corrected). No JTAG
  adjudication on prod (no TEST_FREEZE).
* **PS bare-metal supervisor on silicon** (`sw/ps_supervisor/`, `sup.c`, no BSP,
  unchanged from the prepared sources). On A9 #0 it watches HEARTBEAT (100 ms
  quiet = alarm), SELF_FAULT (EMIO GPIO) and IRQ 61; on an alarm it logs the cause
  (STATUS / CAPFLAGS / canary source over UART), verifies the CRC of the PL image
  held in DDR, reloads the PL through PCAP, re-enables scrubber and canary and
  checks that the heartbeat returns. The image (r119d_test.pcap.bin, crc32
  0xE79CB8F4) is loaded into DDR once over JTAG with sup.elf; boot from SD is
  future work. Results on r119d_test, canary on:
  - idle 300 s: **0 alarms, 0 recoveries**; PS clock cross-checked against host
    time (ALIVE spacing 9999-10016 ms for 10000 ms).
  - 3 PCAP reloads on request + 65 before the block's trials: all READY, VERIFY
    ok=1, PCAP 21 ms; after every reload devcfg CTRL = 0x4600E07F (**PCAP_PR back
    to 0**) and a scrubber correction of a non-essential plant works (CORR 5/5
    checked: 3 after requests, 2 after the fatal recoveries). JTAG attach readback
    0 bits.
  - dead class, 0x40160E w78 b7: heartbeat alarm (hb_quiet 100 ms) -> PCAP ->
    READY, **detect->ready 468 ms**; JTAG 0 bits.
  - blind class, 0x401408 w17 b21: heartbeat alive, canary missed twice ->
    SELF_FAULT -> **IRQ 61** (ISR 5 us ahead of the pin poll), sf_src=can ->
    PCAP -> READY, **detect->ready 464 ms**; JTAG 0 bits.
  - three-arm block, 70 trials (50 essential / 10 sham / 10 control, record list
    and seed of S5, 8 s window): **46 ALIVE_HEALED** (scrubber corrected, no PS
    action), **4 fatal, 4/4 PS_RECOVERED** (all heartbeat alarms; detect->ready
    463 / 470 / 477 / 464 ms, of which ~0.3 s is the DDR image CRC check, PCAP
    21 ms, restart + verify ~80 ms); **0 false PS actions** (20 sham/control + 46
    healed + the 300 s idle); **0 host reprograms**; UART seq gaps 0; **JTAG attach
    readbacks 5/5 blocks 0 bits**. One discordant bit vs S5: 0x4015A1 w55 b17 BLIND
    in S5, ALIVE_HEALED here (state/timing-dependent; targeted repeat open).
  - Three harness bugs on the host side cost three block starts (ps7_init under a
    running A9 from DDR; a Tcl verdict error; a core stopped in Thumb mode); fixed
    in `host/psup_lib.tcl`, `psup_trial.tcl`, `psup.sh`, no board result lost.
    The harness-induced reloads showed the PCAP retry path works (rc=6, then OK).
* **Reading.** Detection *and* recovery of fatal self-upsets are now on-chip; the
  host only injects and observes. n is small: 4/4 fatals in the block plus the 2
  targeted ones, 6/6 recovered (Clopper-Pearson 95 % 54-100 %; 4/4 alone 40-100 %).
  A larger PS-supervised block is planned on Rev. 1.20. Recovery time ~0.47 s,
  ten times shorter than the host's JTAG re-program (4.3-4.7 s).

### 22.9 SEM IP head-to-head, 27/11 (`campaign/2026-11-27_sem_h2h/README.md`)

SEM IP v4.1 built twice, enhanced repair (SEM_ER) and repair (SEM_R), and run on
the same Zybo Z7-10 on the same rows and events as the scrubber's record run
(the scrubber was not re-run; its figures are those of 22.3/22.4). Criteria and
predictions written before the campaign (PLAN §8 P1-P5; predictions from the
coverage model's SEM rule).

* **Method.** Upsets planted with SEM's own injection port in Idle, then
  Observation until SEM reports. A row/event counts as corrected only if SEM
  says CORRECTED **and** the following JTAG readback is clean under the SEM
  build's .msk. Found on silicon: (a) SEM's injection command takes the
  *linear* frame address (FDRI frame order incl. the 2 pad frames per row);
  calibration 8/8 by SEM's own report, 3/3 JTAG-clean; (b) SEM 4.1 does not
  survive `readback_hw_device` (stays in initialisation until reprogrammed), so
  the harness reprograms after every readback (capacity events: plant, held
  readback, reprogram, re-plant, correct, readback); (c) with SEM's injection
  the error is already flagged when Observation starts. 600 s idle in
  Observation: 0 corrections, readback clean. 1 list-B row lies in a SEM-harness
  frame and was dropped (171 vs 172).

| campaign | scrubber r119d_test | SEM_ER | SEM_R |
|---|---|---|---|
| list B, planted single bits | 172/172 [0.979, 1] | 171/171 [0.979, 1] | 171/171 [0.979, 1] |
| last column 7x10 | 70/70 | 70/70 [0.949, 1] | 70/70 [0.949, 1] |
| capacity A-H x3 (36 runs) | 30/36 (capE_p0, capG_p0 fail, declared, no wrong bit) | **36/36** [0.903, 1] | 18/36 [0.329, 0.671] |
| replay, <=1 bit/frame | 271/271 (ER set) / 270/270 (R set) | 271/271 | 270/270 |
| replay, >=2 bits/frame | 22/25 / 23/26 | 14/25 [0.349, 0.756] | 0/26 [0, 0.132] |
| replay, all planted | 295/298 [0.971, 0.998] | 286/297 [0.935, 0.981] | 272/298 [0.875, 0.942] |
| replay HUNG | 0 | 2 | 4 |
| correction after detection | 56 us median, 76 max | 604 us/frame; 2.7-17.4 ms adjacent pair | 604 us; gives up on a DED in ~25 us |
| detection | 1.8 ms median (scan) | not comparable (5.5 us, flag pre-set) | same |
| core LUT / FF / BRAM | scrubber_ip 3,327 / 2,552 / 39 RAMB18 | 539 / 531 / 2 RAMB36 + 1 RAMB18 | 349 / 348 / 3 RAMB18 |

* **Multi-bit events.** On the 296 replay events planted in both arms the
  scrubber corrects every event SEM_ER corrects plus 8 (CERN_91, 159, 268, 287,
  291, 337, 365, 369), all >=2 bits/frame; SEM_ER corrects none the scrubber
  misses (P3 holds on the replay). SEM_R corrects no event with a 2-bit frame
  (DED -> stops, leaving even the 1-bit frames of the event).
* **Model.** Prediction agreement SEM_ER 297/297, SEM_R 298/298: the coverage
  model's SEM rule holds on this replay. The 99.19 % (21) stays a model figure
  on the CERN map; this measurement replaces it as the main comparison.
* **Counter-example (P3).** SEM_ER corrects capE_p0 and capG_p0 (adjacent 2-bit
  errors in 2 / 4 frames of one column), which the 2-D code fails by design:
  enhanced repair fixes each adjacent pair inside its frame alone, so it is not
  limited by how many such frames share a column. Cost: 2.7-17.4 ms per pair.
* **SEM wrong writes (miscorrection).** On 4 of 300 replay events (SEM_R: 3)
  SEM wrote 6 (5) bits that were not part of the upset, the same 5 in both
  arms: three or more upset bits in one frame had the same ECC syndrome as a
  single neighbouring bit, so SEM "corrected" that bit, as its own report shows
  (`SED OK PA .. WD .. BT .. COR`), before its CRC check declared the event
  uncorrectable (`FC 60`). Evidence: `campaign/2026-11-27_sem_h2h/WRONGBITS.md`.
  Scrubber on the same events: 0 wrong bits.
* **Time, size.** Correction 56 us vs ~604 us per frame. Detection latency not
  comparable (SEM's 5.5 us is from Enter-Observation with the error already
  flagged; the scrubber's 1.8 ms is release -> capture by the scan). SEM is ~6x
  smaller (SEM_R ~10x). The scrubber's case: multi-bit coverage, zero wrong
  writes, ~10x faster correction, self-protection - not size.
* **Open.** SEM's own fatal fraction (the break-even input of 21.6), its
  detection latency with injection independent of SEM.

## 23. 2026-11-27/28 — Rev. 1.20–1.20c: the open findings of 22.6 closed, and a golden-bank tool defect

At the time the record build was Rev. 1.19d (22.3); since 29/11 it is Rev. 1.20c (§24). Sources (the only
source of the numbers below): `fpgaMaster-r120/campaign/2026-11-27_rev120/README.md` (RTL + bench),
`fpgaMaster-r120/campaign/2026-11-28_r120_fl/README.md` (silicon), `fpgaMaster-r120b/campaign/2026-11-28_rev120b/README.md`
(RTL + bench), `fpgaMaster-r120b/campaign/2026-11-28_r120b_fl/README.md` (silicon), `fpgaMaster-bank/BANK.md`,
`thesis-extras/area/AREA.md`. Criteria were written before every board step; no STOP condition was hit;
every JTAG readback 0 differing bits.

### 23.1 Rev. 1.20 — watchdog timers and a hit-storm test limit (RTL 7ca2450)

* Watchdog (`wd_rep_g`, per replica): abs (8 x 2.68 s) cleared only by a completed sweep (`scan_wrap`),
  no longer by any pass-done edge; new `inj` timer: 1 timeout of continuous injector request/grant
  without a completed sweep = fire; fire count forgiven only after 15 completed sweeps (~50 ms) since the
  last soft reset (`wd_swc_x`, 4 bit, voted). Bug in the proposed patch fixed (forgiveness evaluated
  before the fire increment). Cost +99 FF.
* Hit storm: the rule "writing episodes since the last clean sweep" was reviewed and **kept** (a burst is
  legitimate load; a livelock never scans clean; "writes per sweep" would need a threshold of ~2; a count
  cleared at every sweep misses the one-group livelock). Testability: `HIT_STORM_TEST_LIMIT_G` = 16,
  selected by **CTRL bit 18** in test builds only (prod always 64; select pruned).
* Bench: core_tb sections 16 (a)-(c) and 17 (a)-(d); each fails with its change removed (`evidence.sh`
  r120_* variants). Regression: four core_tb configurations ALL CHECKS PASSED, 0 write-backs made a frame
  worse; alg_regress 48/0/4 XFAIL; axi_tb 65331/0.
* Builds: r120_prod 4,763 LUT / 4,232 FF, WNS +0.904 ns; r120_test 4,787 / 4,288, +0.163; r120_s4g64
  5,531 / 4,545, +0.546.
* Silicon (r120_test / r120_prod): list A 172/172 on both (wd 0 in every row); last column 35/35; canary
  idle 600 s 602 passes, 0 misses, **0 fires**; stuck AXI request (`r118_hold` A) **one fire at <= 2.78 s**
  (r119d ~21.5 s), request revoked, unrec 0; canary-off stalls escalate (3 types, unrec at 11.1-44.8 s).
  **Canary ON, 0x40169C-type stall** (on this placement 0x401820 w82 b9; 0x40169C is different logic here):
  first fire 21.3 s (r119d 38.3 s), escalation ~66 s (r119d never) - **FAIL against the 3.5 s / 20 s
  criterion: partial fix.** Mechanism: the canary's request is never granted, times out every 20 ms
  (`canary_op_timeout`), backs off and is raised again; each drop cleared `inj`, each request cleared the
  scan timer.
* Hit storm on silicon (CTRL b18 = 1): above 80 frames x3 -> **flag 3/3 within 3 ms** (host ub), sf_src hit
  storm only, SELF_FAULT pin 1 and IRQ 61 pending, 26-29 corrected / 51-54 untouched (inhibit), 0 wrong in
  488 planted frames, all clean after the ack; ctrl / sham / below arms correct; the same burst with b18 = 0
  (limit 64): no flag. First silicon measurement of flag -> pin -> IRQ 61 -> ack.
* Self-upset block (100 trials, canary on): 9 fatals (3 DEAD, 6 BLIND), **9/9 caught by a pin**; 0 false
  alarms in 40 control/sham/ctrl trials; trial 91 a real self-upset loop flagged by the hit storm at the
  production limit.

### 23.2 CTRL b18 and SCRUB_DIAG - not a bug

STATUS[22:17] read 0x00 in every arm with b18 set and 0x12 without. STATUS[22:17] = SCRUB_DIAG[6:1] = two
3-bit counters (correction-done and start pulses) that wrap mod 8: 0 / 8 / 16 episodes read 0, ~50
episodes read 2/2 (0x12). b18 only selects `storm_lim`; no read-mux overlap. `sim/axi_tb` section F
checks every register, debug select and control output with b18 set (65438 checks, 0 failed;
non-vacuous). The inhibit is judged on untouched frames while the scan moves.

### 23.3 Rev. 1.20b — the canary blind spot closed (RTL 501772a)

* `inj` **accumulates** request/grant time, cleared only by a completed sweep and the common clears (soft
  reset, pause, freeze, disarm, unrec); scan and ep timers **paused** (not cleared) while the injector holds
  the GRANT; a pending ungranted request has no effect. abs, voting, arming, forgiveness unchanged. 0 FF.
* Bench section 18 with the real canary (refused, timing out, re-requesting): production-timeout mode and
  a scaled mode (one timeout = 2^28/100): first fire 2.69 s, unrec 10.7 s silicon-equivalent; the Rev. 1.20
  timers fail it; no false fire on a healthy scan with injector sessions.
* Builds: r120b_prod 4,840 / 4,232, WNS +0.561 ns; r120b_test 4,870 / 4,288, +0.188; r120b_s4g64 5,638 /
  4,545, +0.181.
* Silicon (r120b_test / r120b_prod): list A 172/172 on both; canary idle 600 s 602 passes, 0 misses, 0 fires;
  `r118_hold` A one fire at <= 2.79 s; protocol stall **0x40141E w64 b5** (arbiter stuck, par-calc request
  pending, canary request pending and never granted):
  | | first fire | unrec=1 first seen | n |
  |---|---|---|---|
  | canary ON | **2.51-2.55 s** | **10.57-10.58 s** | 3/3 WD_UNRECOVERABLE, SF pin 3/3 |
  | canary OFF | 2.54-2.61 s | 12.06-12.13 s | 3/3 |
  Three episode-held stalls, canary ON: 6/6 WD_UNRECOVERABLE (unrec at 43.1-44.7 s; the canary does not
  request during an episode, so the episode timer fires at its own limit). sham/ctrl WD_QUIET throughout.
  Self-upset block 100 trials: 2 fatals, 2/2 caught by a pin; 0 false alarms in 40.
* **Verdict: the record run's watchdog blind spot is closed on silicon** (canary ON 2.5 s / 10.6 s, was
  38.3 s / never on r119d and 21.3 s / ~66 s on r120). Caveat: the exact r119d/r120 form (par-calc channel
  holding the grant) does not occur on the r120b placement; the request-pending form of the same class was
  confirmed.

### 23.4 Golden-parity bank count - a tool defect, latent on this device

* Found by the area analysis: every routed netlist has 8 golden-parity banks per (subgroup, half) where the
  RTL generates 12 (39 RAMB18 in S2 builds, 73 in S4, in all builds since r117 - already the 2026-09
  night builds).
* Cause (BANK.md): Vivado 2025.2 sizes the quotient of `conv_integer(col_wr_addr)/frames_per_mem` (6-bit
  column / 5, values 0..12) as **3 bits**; the 4th select bit is always 0, banks 8-11 are never written and
  are pruned as constant, with no "removed RAM" message; the read select is truncated the same way. Hardware:
  bank = (col/5) mod 8, columns 40-55 share golden storage with columns 0-15. RTL and every RTL simulation
  are correct; a synthesis/simulation mismatch. Gate-level proof (GHDL on the funcsim netlist): **96 failed
  slot checks** pre-fix (every read of column c in 0..15 returns column c+40), 0 after the fix.
* **Impact on the xc7z010: latent.** The golden init is one ascending sweep, so each shared slot ends up
  holding column c+40's correct parity; bottom columns 0-15 hold no configuration content (0 essential /
  0 unmasked / 0 nonzero bits; a write does not take), so no event arises there and their wrong reference
  is never consulted. Silicon bank probe on r120b_test: **48/48** singles in columns 40-55 (3 per column,
  both subgroups) corrected exactly; **8/8** pairs (phantom c + content c+40 in one event) exact, the phantom
  bit never landing; JTAG 0 bits. Consistent with list A/B 172/172, last column, replay 295/300.
* **Elsewhere: harmful and silent.** Any column >= 40 whose partner holds memory cells (another part or
  `cols_per_row`), another `frames_per_mem`, a changed scan/init order or a partial golden re-init would
  give a real column another column's parity; that value has Frame-ECC syndrome 0, so the D2 veto passes it
  and the parity correction writes it in.
* **Does not explain** 0x401405 (col 40) or 0x40169C (col 45): their golden parity is correct.
* **Fix (Rev. 1.20c):** elaboration-time constant tables `col_bank_c` / `col_offset_c` (codes 60-63
  clamped), ports/latency/generics unchanged, plus a post-synthesis bank-count guard. OOC cost: S2 32 -> 48
  RAMB18 (design 39 -> 55 of 120), +388 LUT cells, +221 FF; S4 64 -> 96 (73 -> 105 of 120). Regression
  identical (core_tb x4, alg_regress, axi_tb).
* Lesson (as 20.3 for the watchdog): a structure that synthesis removes is invisible to an RTL bench; only a
  netlist check finds it.

### 23.5 Rev. 1.20c

Rev. 1.20c = Rev. 1.20b + the bank fix + a slimmed golden read path + the post-synthesis bank guard
(`campaign/2026-11-28_rev120c/README.md`; first light `campaign/2026-11-28_r120c_fl/README.md`). Its record
run of 28-29 November (§24) made it the record build.

* **Content.** Bank fix merged (constant tables, 12 banks per set). Read path: stage 4 resolves set and bank
  and registers only the selected 36-bit word (was 12 x 33 FF); one byte-parity check in stage 5 instead of
  one per bank (48/96); write parity computed once; latency 5, `perr`/`word_rd_perr` unchanged. Golden store
  alone (OOC): S2 1,083 -> 605 LUT, 675 -> 269 FF; S4 3,196 -> 1,410 LUT, 801 -> 362 FF (below the defective
  8-bank store). Lockstep equivalence vs the bank-fix-only store: 0 mismatching cycles over 400k cycles at S2
  and S4 (mutants with perr or the select one stage early fail). `DONT_TOUCH` on `mem_wr_data`/`mem_wr_par`:
  Vivado had duplicated the shared write-data register once per bank without a message. Guard
  `vivado/gpm_guard.tcl` (TCL.POST of the OOC synthesis): self-test FAIL 32/64 on the pre-fix RTL, PASS
  48/96 on the fixed one. Regression identical to 1.20b (core_tb x4, sections 16-18, alg_regress, axi_tb);
  gate-level bank bench PASS at S2 and S4, 12 banks per set.
* **Builds** (routed): prod 4,758 LUT / 4,049 FF / 55 RAMB18, WNS +0.284 ns; test 4,803 / 4,121, +0.357;
  s4g64 5,742 / 4,384 / 105 of 120 RAMB18, +0.429. Against r120b: prod -82 LUT / -183 FF, test -67 / -167,
  s4g64 +104 / -161, for +16 / +32 golden RAMB18. Guard PASS 48 = 48, 48 = 48, 96 = 96.
* **First light (all 9 steps PASS).** List A 172/172 on test and prod (sham 16/16, ctrl 8/8, refused 4/4,
  wd 0 in every row); last column 35/35; bank probe 48/48 exact with banks 8-11 in use on silicon for the
  first time, 8/8 pairs exact, JTAG 0 bits; golden init completes, 0 golden perr at idle; canary idle 602
  passes, 0 misses, 0 fires; stuck request one fire at 2.795 s; protocol stall 0x40141E w40 b4: first fire
  2.52-2.56 s canary on and off, WD_UNRECOVERABLE with SELF_FAULT at 11.3-12.4 s (3/3 each); hit storm 3/3
  flagged, 8-frame burst quiet, 0 wrong writes in 488 frames; three-arm block of 200 trials: 10/10 fatals
  caught by pins, 0 false alarms in 80 non-essential trials; S4G64 list A 172/172, JTAG 0 bits (neg_masked
  2/4: two masked-but-writable rows landed and were corrected exactly).
* **Caveats.** The stall form differs by placement (on r120c_test: scan frozen, nothing requesting; neither
  the r120 nor the r120b form occurs). A harmful-direction check is not possible on this chip: bottom columns
  0-15 are phantom, so the old aliasing is not observable on silicon; the gate-level bench is the evidence.
* **Vivado finding (minimal reproduction, `sim/gpm_bank_tb/repro/`, 72 lines).** Any non-literal divisor
  (generic or constant, either conversion package, either target width) gets a 3-bit quotient: codes 40-59
  -> (c/5) mod 8, 20 of 60 codes wrong; a literal `/5` is correct. No warning inside a hierarchy (only
  `[Synth 8-3917]` when the quotient is a top-level port). To be reported to AMD (V7 vs V0: one line).

### 23.6 Area (Rev. 1.20 prod, AREA.md)

By function: core correction ~2,980 LUT (63 %), self-protection ~925 (19 %), observability ~60 LUT but ~337
FF (8 % of FF), injector + guard ~420, AXI protocol converter ~354 LUT / 426 FF. Ranked candidates without
loss of correction or single-upset self-protection: lean prod (harness-only counters behind an
`OBS_LEVEL_G` generic), per-replica prescaled watchdog timers, golden read-pipeline reorder -> together
~-7 % LUT, ~-17 % FF; removing the AXI converter is the largest further lever. Only the golden read-pipeline
reorder is built (Rev. 1.20c, 23.5). Side finding: the
canary dead-man's prescaler is shared by its three replicas (a single point; to be split).

### 23.7 What changes in 22.6

Closed: item 1 (watchdog bound and escalation; Rev. 1.20b on silicon, with the form caveat of 23.3) and
item 2 (hit-storm threshold demonstrated with the test limit; the production limit 64 only in self-upset
loops and in the bench). New, found and fixed: the golden-bank defect (23.4; Rev. 1.20c then not yet on
silicon; since: first light 23.5 and record run §24). Still open: items 3-5 of 22.6.

May now also be claimed: a canary-on scan stall of the blind-spot class bounded at 2.5 s and escalated at
10.6 s on silicon (Rev. 1.20b, 3/3); the hit-storm flag -> SELF_FAULT -> IRQ 61 -> ack path on silicon
(3/3 with the test limit, 0 wrong writes). Not to be claimed: that the production threshold of 64 was
demonstrated by a controlled test; that the exact r119d stall form was re-tested on 1.20b; that the
record-run builds had the full golden store (they had 8 of 12 banks per set; latent on this device).

## 24. 2026-11-28/29 — the Rev. 1.20c record run: Rev. 1.20c becomes the record build

Sources (the only source of the numbers below): `campaign/2026-11-28_r120c_run/RESULTS.md` (summarise.py,
2026-11-29 07:56), `PLAN.md` and `progress.log` there; compared with `campaign/2026-11-26_r119d_run/RESULTS.md`.
Derived: `thesis-extras/replay-model/replay_model_r120c.py` (+ `.csv`), `thesis-extras/field-rate/field_rate_r120c.py`
(+ `.out`, generated by `make_r120c.py`). **Rev. 1.20c is the record build from 29/11; Rev. 1.19d (22.3) is the
previous record.**

### 24.1 The run, 28/11 14:55 - 29/11 07:56 (17 h, r120c)

Bitstreams `r120c_test` (sha256 59fedbcf...), `r120c_prod` (bc274d9d...), `r120c_s4g64` (651bc6bd...). Pass
criteria in `PLAN.md`, written before the run; one step more than r119d (S6b, list A on S4G64). Driver pid
1380966, unattended, one attempt per step. **9 of 9 steps DONE, 0 FAILED, 0 ATTENTION lines; every JTAG
readback completed and showed 0 differing bits** (S1, S2_04 positives, S3, S4_02, S4_03, 26 S5 baselines,
S6b, 12 soak blocks, S8_01).

| step | build | result | notes |
|---|---|---|---|
| S1 stratified list B (204 rows) | test | **172/172 corrected [97.9, 100]** | single 102/102, colend 30/30, w50ecc 30/30, w50hclk 10/10; ctrl 8/8, sham 16/16, neg_masked 4/4, neg_refuse 4/4; 0 mis-plants; guard counters all 0; 0 VOID |
| S2 capacity A-H, 3 repeats | test | 9 `_p1` cases 3/3 each (27/27, frames exact) | capE, capG (`_p0`): FAILED 3/3, skip engaged; JTAG: residue exactly the planted bits (declared, no wrong bit); positives JTAG clean; model agreement 11/11 per repeat |
| S3 watchdog, 8 stalling bits (from 2 x 160 screened) x 5, 65 s | test | **35/35 stalled trials WD_UNRECOVERABLE [90.0, 100]**; recovered 0/35 [0, 10.0]; WD_FIRED_NOT_RECOVERED 0; NO_WD 0 | 7 bits stall in 5/5; 0x401423 w41 b27 NOT_STALLED 5/5; ctrl 8 + sham 8 WD_QUIET; 0 JTAG recoveries |
| S4 replay S = 2, 300 events | test | **297 corrected, 3 failed; all 300 fully planted** (0 NOTLANDED, 0 VOID) [97.1, 99.8] | `_p1` 274/274 [98.7, 100], 1,123/1,123 frames exact; `_p0` 23 corrected, 3 failed (CERN_45, CERN_204, CERN_391, bottom column 55, as on r119d); 0 mis-plants; tags 277/300 |
| S4_03 20 `_p1` events end to end | test | 20/20, 71/71 frames exact | **JTAG clean** (the r119d harness gap, 22.3 (i), does not recur) |
| S5 supervised self-upset, 500 trials | test, canary on | essential 271 healed, **25/297 fatal [5.5, 12.2 %]** (BLIND 18, DEAD 7), **ALIVE_UNHEALED 1**, VOID 3; non-essential 0/100; ctrl 50/50, sham 50/50 | 26 reprogram + JTAG baselines, 26 clean, recovery 3.24-4.55 s |
| S5 pins-only verdict | | **26/26 host-fatal [86.8, 100]**; false pin alarms 0/271, 0/100, 0/50, 0/50 | HB first in 17 (197-287 ms ub), SF first in 9 (8 canary, 1 hit storm); all 7 BLIND + `skip_active` fatals by SF from the canary |
| S6 list A | prod | 172/172 injected rows corrected (173 PASS) | no JTAG possible on prod; row 149 (neg_masked) landed and PASS, as on r119d |
| S6b list A | s4g64 | 172/172 injected rows corrected (174 PASS) | rows 61 and 108 (neg_masked) landed and PASS; **JTAG 0 bits** |
| S7 soak, 12 blocks (11 x 60 min + 36 min = 11.6 h) | test, canary on | 32,077 rows: **27,198 landed injections, all corrected**, + 3,779 control/sham rows OK, 1,100 not landed/refused; 0 failures, 0 VOID | JTAG 0 bits after every block; 0 debug-port recoveries |
| S8 final | test | JTAG 0 bits; `IDLE_QUIET` (30 samples, 0 changes, 0 wd fires) | the r119d mask artefact (22.3 (iv)) does not recur |

Timing on list B: hw_cor_us median 52, p95 76, max 80 (n = 172); hw_scan_us median 1698, p95 3188, max 3441.
Prod: hw_cor_us median 56, hw_scan_us median 2021. S5 alarm_ms_ub of the 25 dead/blind trials: median 1622,
p95 3226, max 5026.

**Named exceptions.** (i) **ALIVE_UNHEALED, trial 362, 0x401A9F w64 b14 (CLB, essential).** The host saw the
scan alive and the test upset unhealed at the end of the 6 s window. Not silent: the PSUP row has the first
pin `SF` at **123 ms** (ub), source `hs` (hit storm) at SF and at the end, heartbeat alive (HB -1), canary page
`e1v1p0f0c00/m0/PASS=1` throughout; live word shows wd=0, skip=0. The hit-storm flag (a writing loop) inhibits
correction by design, which is why the test upset stayed. The post-fatal JTAG baseline (S5_rb_b015) is clean.
PLAN S5 pass line "essential ALIVE_UNHEALED 0" is not met literally; its falsifiers ("an ALIVE_UNHEALED with a
JTAG residue", "a host-fatal trial with NO pin alarm") did not occur, and claim (a) "healed or detected, never
silent" holds. summarise.py counts it among the host-fatal trials (pins 26/26) but not in the DEAD+BLIND
fraction; counted as a loss of correction it gives 26/297 = 8.8 % [5.8, 12.6]. Worth a targeted repeat; compare
r119d trial 131 (hit storm at 128 ms, classed BLIND). (ii) The progress lines `JTAG rc=0 (0 clean, 1 residual
bits, 2 no readback)` of S1 and S6b are the rc legend, not a result (22.3 (iii)); the compare files say 0 bits.
(iii) RESULTS.md was generated at the start of S8 (its S8 row shows `-`); S8 is DONE in `progress.log`
(07:56:33, JTAG 0 bits, `IDLE_QUIET`, "ALL STEPS VISITED: 9 DONE, 0 FAILED").

### 24.2 Against the previous record (r119d, 22.3)

| | Rev. 1.19d (26-27/11) | Rev. 1.20c (28-29/11) |
|---|---|---|
| run | 20 h, 8/8 steps | 17 h, 9/9 steps |
| list B | 172/172 [97.9, 100] | 172/172 [97.9, 100] |
| list A prod / S4G64 | 173 (172/172 inj.) / - (172/172 on 27/11, 22.7) | 173 / 174 (172/172 inj. each), S4G64 JTAG clean |
| replay S = 2 | 295/298 planted [97.1, 99.8]; 1 NOTLANDED, 1 VOID | 297/300 planted [97.1, 99.8]; same 3 failures |
| RTL decision table vs board | 298/298 with a verdict | 300/300 [98.8, 100] |
| watchdog, stalled trials | 60: 5 recovered, 50 WD_FIRED_NOT_RECOVERED, 5 NO_WD (one bit); 32 s | 35: 35 WD_UNRECOVERABLE, 0 NO_WD; 65 s |
| self-upset fatal (DEAD+BLIND) | 25/299 = 8.4 % [5.5, 12.1] | 25/297 = 8.4 % [5.5, 12.2] (+1 ALIVE_UNHEALED, flagged) |
| pins coverage | 25/25 [86.3, 100] | 26/26 [86.8, 100] |
| false alarms (ctrl + sham) | 0/200 | 0/200 |
| soak | 14 blocks, 13.6 h; 31,027 corrected | 12 blocks, 11.6 h; 27,198 corrected |
| JTAG adjudications | 0 bits; 2 compared offline | 0 bits; all completed |
| final idle | IDLE_NOT_QUIET (mask artefact) | IDLE_QUIET |
| test LUT / FF / WNS | 4,725 / 4,189 / +0.460 ns; 39 RAMB18 | 4,803 / 4,121 / +0.357 ns; 55 RAMB18 |

What changes: the watchdog. With the canary running, every stall found was bounded and escalated within 65 s
(the 1.20b fix, 23.3, now confirmed in a record run); nothing else moves outside its interval. The window
differs (65 s vs 32 s), so the r119d 50 fired-not-recovered trials say nothing about escalation (22.7) and the
two rows are not a like-for-like test of the escalation itself, only of its outcome.

### 24.3 Field estimate (`field_rate_r120c.out`)

Same fraction, larger population: the r120c test build has 921,700 essential bits in the injectable columns
(`lists/selfupset_targets_r120c_test.out:3`; r119d 836,456, x1.10). Record run (25/297): **5.75 FIT** at sea
level [3.46, 9.05], LEO quiet 2.84/y [0.57, 4.11], ratio device events / own fatal 87. Pooled over all runs
(110/1179 = 9.3 % [7.7, 11.1]; homogeneity p = 0.11): 6.38 FIT [4.85, 8.28], LEO quiet 3.15/y, ratio 79. Pins
with canary pooled 56/56 (95 % upper miss 6.4 %); silent class 2/1078. The change against 22.5 comes from the
population, not the fraction.

### 24.4 What changes in 22.6 / 23.7

Closed: the Rev. 1.20c record run (23.5); the golden-bank fix is on silicon in a record run. Still open:
items 3-5 of 22.6; the canary on/off test, the PS-supervised block and the SEM comparison were run on Rev. 1.19d
only; the exact r119d stall form (23.3 caveat); trial 362 (targeted repeat).

May now also be claimed: Rev. 1.20c is the record build; in its record run every JTAG readback was clean, list B
172/172, replay 297/300 with only the predicted failures, every stalled-scan trial escalated (35/35), the fatal
fraction 25/297 with every host-fatal trial flagged by the pins (26/26) and no false alarm (0/200), and 27,198
soak injections all corrected. Not to be claimed: that no essential trial ended alive but unhealed (one did,
flagged by SELF_FAULT); that the canary-cause, PS-recovery or SEM results were re-measured on 1.20c.
