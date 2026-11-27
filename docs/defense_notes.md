# Defense notes — speaker guide & anticipated Q&A

*Companion to `scrubber_defense.pdf`. Target: ~20 min talk + questions.*

> **Note, 2026-11-23 (audit; FINDINGS §20).** The deck was corrected today and is now
> 28 pages: 24 main frames, "Thank you", three backup frames. Three frames are new and have
> no speaker notes yet: 21 "What does not hold (audit, 2026-11-23)", 22 "Threats to validity",
> 23 "Against the vendor baseline: Xilinx SEM IP". The notes below were written in
> August–September and are **superseded where they say any of the following**:
>
> * *"errors in dynamic (LUTRAM/SRL) frames … this design has none, verified by census"*
>   (Q: what does the 2-D code not cover). False: the AXI interconnect's SRL FIFO frames
>   in columns 19–24 are dynamic; the census could not see them (FINDINGS §18.6). Add to the
>   answer: BRAM contents are not scrubbed; ECC-invisible patterns (zero syndrome) are not
>   detected; and a partial-view **mis-correction** exists (one ILA capture on a guard-less
>   build, 2026-11-23; reproduced in simulation; no fix on silicon yet).
> * *"1613 LUT / 1746 FF / 36 RAMB18"* (Q: resource cost). Historical 28 August figure.
>   Use: whole test design, Rev. 1.12 S2G64, 3289 LUT / 3114 FF / 20 BRAM tiles, WNS +0.97 ns;
>   scrubber wrapper alone with test logic off, 2911 LUT / 2577 FF / 20 BRAM (out-of-context
>   synthesis, Rev. 1.10). Vendor SEM IP for comparison (PG036 Table 2-9, controller + example
>   design, post-synthesis): 509 LUT / 361 FF / 3 RAMB18 minimal; 863 / 681 / 3 RAMB18 +
>   2 RAMB36 with all options on the XC7Z010.
> * *"The corrected design is strictly better than having no watchdog"* (Q: the watchdog).
>   The corrected watchdog is bench-only: the counter stayed 24 bits wide while the timeout
>   became 2^28 cycles, so synthesis removes it (Synth 8-6014) in every Rev. 1.8–1.15
>   bitstream. The 84 ms watchdog of 29 August (2^23 cycles, which fits the counter) did act
>   on silicon by that week's bisect — it is the one that caused the golden re-learn.
>   Fix in progress; not merged, not built, not on silicon.
> * *"The deck is now 22 slides"* (rehearsal notes) — 28 pages; slide numbers after 20 moved.
> * Any quoted "5 ms detection latency", "299/300 replay", "4–12 % of essential-bit hits",
>   "the injector's failure" for the two never-landing vectors, or "no mis-correction":
>   use the wording of deck frame 21.
>
> Fixes for D1/D2/D3/D9 exist on unmerged branches, simulated only, and silicon re-runs have
> not happened; do not present either as done.
>
> **Note, 2026-11-24 (coverage model v2; FINDINGS §21).** The deck is now 29 pages: frame 24,
> "Coverage model v2: what the second dimension buys", is new and has no speaker notes. Use:
> on the static bits of the CERN 2018 data (XC7Z020), per single-particle event, the model
> corrects 99.88 % of events at S = 2 (95 % interval 99.81-99.92) against 96.81 % for ECC-only
> repair and 99.19 % for a modelled SEM enhanced repair (+3.07 % and +0.69 %). 23 events are
> undetected (zero syndrome), so never say "100 %". S = 4 adds nothing on single-particle
> events; adjacent-frame pairs occur only at minors (2k, 2k+1), 9,148 to 0. The GSI data are
> from an XC7Z045-class device and show no increment. First-order break-even, soft inputs:
> 3.9 (1.2-19) against ECC-only in a CERN-like environment; 1.03 (0.29-7.7) against SEM
> enhanced repair, not established; a loss in a GSI-like one. The answer below to "Why
> internal scrubbing instead of the Xilinx SEM IP?" was wrong about SEM and is corrected.

---

## Per-slide speaker notes

**1 — Title** (30s). One sentence: "This is the story of a radiation-hardening design
that was almost finished in 2021, and what it took to make it *provably* work in 2026."

**2 — Outline** (30s). Flag the structure explicitly: half design, half verification —
"the verification half is where the surprises live."

**3 — The problem** (90s). Key phrase: an SRAM FPGA *is* its configuration memory.
Emphasize persistence: a data upset is transient, a configuration upset rewires the
circuit until repaired. Numbers to have ready: 5153 frames × 101 words × 32 bits ≈ 16.6 Mb.

**4 — Why a second dimension** (2 min). This is the data-driven design argument — spend
time here. ~100k upsets from two beam campaigns, bit-level differencing against golden
readback. The punchline: the MBUs the built-in ECC cannot fix are overwhelmingly
*adjacent bits in one frame* — so an interleave that separates adjacent bits into
independent parity equations is aimed at precisely the observed failure mode.

**5 — The 2-D code** (2 min). Walk the diagram. The one technical subtlety worth saying
aloud: for two bits in the same word, the Hamming *word* fields XOR-cancel — the
syndrome says "something happened" but cannot say where. That is the case the vertical
dimension exists for.

**6 — Architecture** (90s). Point at the arbiter: one physical ICAP, three clients.
Point at the scan driver: "the design was reactive — it waited for syndromes that
nothing was producing. The 2026 scan driver is what makes it autonomous."

**7 — History** (90s). The reverse-engineering story earns credibility: the ICAP's
transaction behaviour (status windows, bit-swap, fetch-ahead, dummy frame) is not in
any vendor document — it was measured from silicon in 2020 and re-measured in 2026.

**8 — Closed-loop simulation** (2 min). Stress *what the model is*: not a stub — a
behavioral ICAP + configuration memory + Frame-ECC that parses the real command stream.
Faults are injected by flipping model memory — exactly what radiation does. The two
timing facts (4-cycle latency, FAR/pulse phase) were *required* to close the loop and
later confirmed by ILA — the bench and silicon agree because they were forced to.

**9 — The verification lesson** (2 min). Deliver this one slowly; it is the
methodological heart. The old rechecks were honest measurements of a dishonest setup:
the ack sequence silently paused the scan, so an uncorrected error *could not* recur.
Live-scan verification — captures polled while the scan counter demonstrably advances —
is the only recheck that means anything. Expect questions here (see Q&A).

**10 — 0x0653** (2 min). The XOR-forensics is the strongest single piece of evidence in
the talk: each captured syndrome equals the XOR of the encodings of *every bit planted
so far*. That is bit-exact accounting, not statistics. And the moral: the earlier
diagnosis fit all the evidence available at the time — it was wrong anyway. Say that
plainly; examiners respect it.

**11 — Eight bugs** (2 min). Don't read the table; pick two: #4 (stale syndrome-memory
entries → corrections rewrote the wrong, clean frame — invisible without live-scan
verification) and #8 (the overrun flood that manufactured the 0x653 mythology).
Emphasize each fix was reproduced in the bench first.

**12 — Silicon result** (90s). The headline: every observed injection detected exactly
once, then absent. Zero recurrences. The 2-D double-bit case — the thesis' defining
claim — on hardware.

**13 — Hardening** (60s). Measured column map = the device geometry is now data, not
assumption. Validity filter = background events provably outside configuration space.

**14 — Conclusions** (90s). Three sentences: the scrubber works and is proven;
the verification campaign is itself a contribution; the design's data-driven premise
closed its loop — the upsets the beam data predicted are the upsets the hardware corrects.

**15 — Thank you.** Stop talking. :)

---

## Anticipated examiner Q&A

**Q: Your original campaign claimed 100% correction and you now say the recheck was
blind. Why should we trust the new numbers?**
A: Because the new protocol is falsifiable where the old one was not: correction is
claimed only when the error's capture *stops recurring while the scan counter provably
advances* — and the same protocol caught real failures (the persistent 0x1483 error
survived 60 s of live scanning on the pre-fix build). A verification method that can
say "no" is the reason the eight bugs were found at all.

**Q: How do you know the injector emulates a real SEU faithfully?**
A: A real SEU flips a stored bit and leaves the frame's embedded ECC stale — that is
exactly what the injector's read-XOR-write does. Syndrome XOR-accounting proves the
planted pattern is bit-exact; the corrected-frame verification in simulation proves
the write-back touches nothing else.

**Q: What does the 2-D code *not* cover?**
A: Even-numbered multi-bit patterns split across both subgroups of a group in the same
bit columns; more than two erroneous frames per subgroup between corrections; and
errors in dynamic (LUTRAM/SRL) frames, which must be masked — this design has none,
verified by census. Cross-section-wise, the beam data says adjacent-pair MBUs dominate
the residual risk, which is what the interleave targets.

**Q: Why is correction latency bounded? What is the worst case?**
A: Detection is bounded by the sweep period (every frame is read each sweep — including,
after the bounded-pass fix, column-last frames); correction is a fixed fetch+write
cycle plus arbitration. Measured on hardware: most injections corrected faster than a
40 ms polling loop could observe; hardware timers (µs resolution) are in the current
build for exact distributions.

**Q: The Frame-ECC/FAR timing facts — measured or from documentation?**
A: Measured. The frame-attribution identity ((1-cycle-delayed FAR) − 1) was established
with a known injected error under ILA; the column map came from SYNDROMEVALID-qualified
capture of the init sweep. Both are archived as data in the repository.

**Q: Why did nobody see the column-last coverage hole for six years?**
A: Because nothing measured per-frame coverage: the scan counter proves *activity*, not
*coverage*. The hole surfaced only when the testbench gained the measured multi-column
geometry and a check that injected into a column-last frame. It is also a clean example
of why the bench and the silicon must share the same geometry ground truth.

**Q: Resource cost / could this scale to bigger devices?**
A: 1613 LUT / 1746 FF / 36 RAMB18 on the xc7z010 — dominated by the golden-parity BRAM,
which scales with frames-per-group, not device size. Porting needs: the device's
IDCODE/geometry constants, a measured column map (the capture method is reusable), and
the same golden-init flow. UltraScale would need the ICAPE3 protocol re-verified —
the closed-loop bench is the tool for exactly that.

**Q: Why internal scrubbing instead of the Xilinx SEM IP?**
A: *(corrected 2026-11-24)* Not because SEM cannot do it. SEM's enhanced repair corrects
single-bit and adjacent double-bit errors, the class the beam data shows dominating, in
about a third of the logic; SEM was not built here. What the 2-D code adds, by a model on
the CERN static data, is 0.69 % of events (3-bit frames, detectable 4- and 5-bit frames,
non-adjacent pairs), and its 23 residual events are silent where SEM's are CRC-flagged.
By a first-order estimate that gain is not established to repay the extra logic. The
honest reasons are: the thesis realises the group's published code on-chip; needs no
external flash for multi-bit frames; and the stack is open and instrumented, which is what
made the verification campaign and the audit possible.

**Q: What would you do differently?**
A: Live-scan verification from day one, and geometry as measured data from day one.
Both are cheap; both would have saved years of mythology about a "fixed syndrome."

---

---

## Added 2026-09: the hardening arc (slides 14–17)

**14 — Hardening the scrubber** (90s). Open with the framing sentence: *the scrubber lives in
the memory it repairs, and nothing repairs it.* Then make the selection argument explicitly —
full TMR would roughly triple the area for protection largely redundant with scrubbing, so the
question is **which state fails silently**. That is why exactly three registers are triplicated
and why golden gets parity: a corrupted golden word doesn't fail to correct, it corrects
*wrongly*. The 36-bit = native RAMB18 point is worth landing: the whole golden-protection scheme
costs one block RAM.

**15 — The watchdog that ate the reference** (2–3 min). This is the best story in the deck; give
it room. Structure it as a detective beat: symptom (one frame, same syndrome forever, moves
between builds) → two captures → the one-line deduction. Say the deduction slowly: *parity is
golden XOR current; the pass ended with parity identically zero while the frame was in error;
therefore golden already contained the error.* Then the mechanism, then the bisect as the
closing argument. Do not rush to the fix — the reasoning is the content.

**16 — The fix** (90s). Parts 1 and 2 are engineering hygiene; part 3 is the one to dwell on.
The sentence that matters: *had this fired in orbit with an upset pending — precisely the
circumstance it exists for — it would have canonised that upset permanently.* Then the results
table: 0/5 → 5/5, 10/28 → 28/28. Note the middle column exists to show the two earlier race
fixes were real but not sufficient.

**17 — Two lessons** (90s). Deliver both plainly and do not over-claim. The first is that the
defect came from a hardening feature, and that layers 1–3 survived precisely because they were
fault-injected while the watchdog was not. The second — the bench check passing for the wrong
reason — is the one examiners will remember: it *watched the init bit dip*, but the reset clears
that bit regardless, so the check could not distinguish "recovered correctly" from "rebuilt the
reference from corrupted memory". It now times the dip. Close with the general form: a test that
cannot tell the correct outcome from the dangerous one is not a test.

---

## Additional anticipated Q&A

**Q: You added a watchdog and it caused a permanent failure. Isn't that an argument against
self-recovery mechanisms?**
A: It is an argument against *unverified* ones. The watchdog's trigger logic was correct and
tested; what was never tested was its recovery action under service conditions. The corrected
design is strictly better than having no watchdog — it still escapes a permanent hang, but now
resumes against a reference it already trusts instead of rebuilding one from possibly-corrupted
memory. The general rule the project adopted is that a recovery mechanism belongs inside the
fault-injection campaign.

**Q: Would this defect have appeared in flight, or is it an artifact of your JTAG-paced injector?**
A: The *trigger* was bench-specific — only the injector holds the configuration port for tens of
milliseconds. The *defect* was not: any watchdog fire with an upset pending would have re-learned
that upset as golden, and a watchdog fires exactly when things are already going wrong. So the
bench provoked it, but the failure mode was real and flight-relevant.

**Q: Why detection-only parity on the golden store rather than SECDED?**
A: Because golden is regenerable. SECDED(39,32) would have doubled the memory per bank; byte
parity is 36 bits, which is the native RAMB18 aspect, so it costs one block RAM in total. On a
detected error the pass is discarded and golden is rebuilt from scrubbed frames in under 15 ms.
The one residual — an upset present *during* a rebuild being absorbed — is documented, and a
readback-CRC layer would close it.

**Q: How do you know the two correction-path races were real bugs and not your instrumentation?**
A: Both were caught in the logic analyzer with the mechanism visible, both were reproduced in the
closed-loop testbench once the episode phase shifted, and both fixes moved the silicon numbers:
10/28 → 26/28 for the races, then 28/28 with the watchdog fix. The parity-merge one also had a
confession in the source — a comment in capitals saying the two paths *must* be synchronised.

**Q: Only S must be a power of two — why not remove that constraint too?**
A: The state machine selects a subgroup from the low bits of the frame address while the handler
computes a modulo; those agree only for powers of two. Making them agree for arbitrary S is
straightforward but was not needed for any configuration of interest (S ∈ {2,4} covers the
adjacency statistics from the beam data), so it is documented as a constraint rather than hidden.

---

## Rehearsal notes

- Time the talk to 18 min; questions will eat the rest. The deck is now 22 slides
  (14-17 are the hardening arc); if short on time, compress 14 and 16 and keep 15 and 17 --
  the watchdog story and its two lessons are the strongest material in the talk.
- If pressed for time: compress slides 6–7 (architecture/history) to 90 s total;
  never compress 9–11 (the verification arc) — it is the differentiator.
- Greek delivery: technical terms may stay English (scrubbing, frame, syndrome,
  readback); the Greek thesis (κεφ. 6) has the vetted Greek phrasing for the
  verification-lesson and diagnosis-revision paragraphs if needed verbatim.
