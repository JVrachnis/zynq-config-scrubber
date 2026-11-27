# FIX2 — correction algorithm: syndrome-consistency veto, check-bit decode, frame-buffer flush (Rev. 1.17)

Branch `fix/alg-veto`, worktree `../fpgaMaster-fix2`, based on c60f688.
Simulation only (GHDL 6.0.0, Python 3). Not synthesised, not built, not on
silicon. Nothing was pushed or merged.

Two agents worked on this branch. The first was cut off (WIP f16d6d3); the
second re-ran everything on 2026-11-24, corrected these notes where a claim
did not reproduce, and added cases k1-k5, the lint fixes and the trial merge.
What reproduced and what did not: §11.

Defects addressed: D2, D3, D4 (the part inside the algorithm files) of
`campaign/2026-11-23_audit/RTL_AUDIT.md`. D1 (parity calculator) and D8/D9
belong to the sibling change set; D1 matters here, see §9.

Files changed:

| File | Change |
|---|---|
| `rtl/modules/syndrome_handler/syndrome_handler.vhd` | new decode (D3); re-count of the compare pass and episode drop (D2); raw-syndrome output |
| `rtl/modules/edc_algorithm/algorithm_state_machine.vhd` | two verify states and the streaming syndrome calculator (D2); located syndromes go through the parity-bit check first |
| `rtl/modules/edc_algorithm/algorithm_icap_if.vhd` | frame buffer flushed when idle, count check before a write (D4) |
| `rtl/modules/edc_algorithm/edc_algorithm.vhd` | ports only |
| `rtl/v1.8/scrubber_ip.vhd` | 3 lines of wiring (§7) |
| `sim/alg_regress/**` | new regression suite |

---

## 1. Decision table after Rev. 1.17

Rows numbered as in RTL_AUDIT §2. "Located" = the stored syndrome is the
syndrome of exactly one of the 3232 bit positions of a frame (data bit, one of
the 12 Hamming check bits, or the overall-parity bit).

Before any entry is processed:

| # | Check | Where | On failure |
|---|-------|-------|------------|
| 0a | Re-count: the handler's own compare pass must show the same flagged frames, in order, with the same 13-bit syndromes, as the stored entries of the group | `syndrome_handler`, state `parity_calc` | episode dropped, algorithm not started, nothing written |
| 0b | Syndrome consistency, per subgroup that holds entries: Frame-ECC syndrome of `calc[sg]` (101 words) = XOR of the stored syndromes of the subgroup's entries, all 13 bits | `algorithm_state_machine`, `VERIFY_SYN_S` / `VERIFY_PAR_S` | subgroup vetoed: none of its entries reaches the Error Correction FIFO; other subgroups proceed |

Then, per entry:

| # | Condition | Written |
|---|-----------|---------|
| 2 | located, `calc[sg][w][b] = 1` (now also when the frame is alone in its subgroup) | the one bit `(w,b)`; calc bit cleared |
| 1 | alone in its subgroup, and either not located (even, or odd without a position) or located but the parity bit is 0 (odd error of ≥ 3 bits whose syndrome aliases to a position) | whole frame := readback XOR `calc[sg]` |
| 3 | not alone, located, parity bit 0 | queued for phase 2 |
| 4 | not alone, not located | nothing; subgroup marked uncorrectable |
| 5 | two queued entries with the same `(w,b)` | that bit in both frames |
| 6 | one queued entry left, subgroup not uncorrectable | whole frame := readback XOR `calc[sg]` |

Changes against the audit's table: rows 0a/0b are new; row 2 takes priority
over row 1; "odd" is replaced by "located"; check-bit syndromes are located at
word 50.

## 2. Design

### 2.1 Syndrome-consistency veto (0b)

*Why it is valid.* The 7-series Frame ECC is linear and every golden frame has
syndrome zero, so the syndrome a frame raises is the syndrome of its error
pattern (difference from golden). `calc[sg]` is golden parity XOR current
parity, i.e. the XOR of the error patterns of **all** frames of the subgroup as
the compare pass read them. Its syndrome is therefore the XOR of the syndromes
of all of them. If the stored entry list is complete and current, that equals
the XOR of the stored syndromes of the subgroup's entries. This holds for any
multiplicity: single, double (ECCERROR without ECCERRORSINGLE still delivers a
13-bit syndrome with S[12]=0; the handler stores it for every flagged frame),
check bits, and any mix of frames. It is one check per subgroup, made before
the first entry is processed, and it covers every later write of the episode
in that subgroup: each row-2 write removes the same single-bit pattern from
`calc[sg]` and one syndrome from the list, a row-5 pair removes two equal
ones, so the invariant still holds when row 6 reconstructs the last frame.

*Where the syndrome of the pattern is computed.* Not in `MERGE_S` (the audit's
sketch): by then the frame has been fetched, the ICAP has been requested and
`ep_had_write` in `scrubber_ip` is already set. The check runs in the state
machine before anything is queued and needs no frame fetch:

* `VERIFY_SYN_S` reads the group's entries once (2 cycles per entry, same read
  handshake as `FETCH_SYNDROME_S`) and XORs the raw syndromes per subgroup.
  The raw 13 bits come from the handler on the new port `err_frame_syndrome`.
* `VERIFY_PAR_S` streams the 101 words of `calc[sg]` of each subgroup that
  holds entries through the existing state-machine read channel of
  `calc_mem_read_arbiter` (one word per cycle after the grant, ~110 cycles per
  subgroup) into `fecc_word_syn`, a function in the architecture:
  five 16-input XOR trees for the bit-position field, one 32-input XOR for the
  word parity, the word field `w + 25 | 26 | 27` (w ≤ 6 | 7..37 | ≥ 38 — the
  two skips at Hamming positions 0x400 and 0x800), and the word-50 special
  case (bits 11:0 contribute `2**n`, bit 12 only the overall parity). The
  accumulator is 13 flip-flops.
* Mismatch: `sg_veto(sg)` is set, the subgroup's `single` flag is dropped and
  `odd_errors_in_frame` is masked for its entries, so they all take the
  existing "even, not single" branch (row 4). No new write path, no abort
  logic in the ICAP interface.

The arithmetic is checked against the reference encoder (validated on
`bitstream/night_prod.bit`, 1212 non-zero frames) by `syncalc_tb`: all 3232
single-bit patterns and 600 random 2..7-bit patterns are accepted with their
reference syndrome and vetoed with any one syndrome bit flipped.

### 2.2 Re-count (0a)

During its own compare pass (`parity_calc`, after `pass_accepted`) the handler
compares every flagged SYNDROMEVALID pulse of the group with the stored entry
of the same rank: frame address and 13-bit syndrome, same sampling point as
the store states. Entries are stored in scan order and the compare pass visits
the column in the same order, so this is an exact comparison of the two
lists, not a signature. The syndromes memory read port is free in that state
(the algorithm is idle) and is muxed to `first + rc_idx`. At the pass end
(`parity_calc_done` with `pass_accepted`, not poisoned) any mismatch, missing
entry or extra flagged frame sets `rc_abort`.

Flagged frames of another group are ignored (the bounded pass reads none; a
frame another ICAP client reads while the pass waits for its grant says
nothing about this group). A flagged frame of the same group read by another
client in that window makes the lists differ and costs one retry.

### 2.3 What an abort does

*Re-count abort.* The handler enters `error_correction` for one cycle with
`rc_abort` set: `start_error_correction` is never raised, the group is popped
from the FIFO and the first-entry index advanced exactly as after a completed
episode, and the state returns to `idle` (or to `parity_calc` if another group
is queued). Syndromes memory: untouched; the next detection in `idle` restarts
at entry 0 as always. The algorithm never leaves `IDLE_S`, the ICAP is not
requested, `ep_had_write` stays 0. The scan driver had yielded in `SCAN_RUN`
without advancing, so it re-issues the same column: the group is re-detected
from minor 0 by the next pass (~40 µs in the bench).

*Veto.* The episode runs to `error_correction_done` through the normal path.
If every subgroup with entries is vetoed nothing is queued, the ICAP is not
requested and the episode is write-less. If another subgroup is consistent it
is corrected in the same episode (then the episode counts as one that wrote).

*Mark-and-skip.* Unchanged and not edited. A dropped or fully vetoed episode
is write-less in its terms, so three in a row on the same group engage the
skip (5.4 s) and `beyond_capacity`, then the group is retried. A transient
cause (partial view, upset between the passes) gives one write-less episode
followed by a writing one, which clears the streak. Measured: `c1`, `i2`,
`h1` below.

### 2.4 Located syndromes are written as one bit

A frame that is alone in its subgroup used to be rebuilt from the whole
subgroup parity whatever its syndrome. It now goes through `CHECK_PARITY_S`
first when its syndrome is located: if the parity bit at that position is
set, only that bit is written. Nothing else that the subgroup parity may
contain can then be copied into the frame. If the parity bit is 0 the frame
is rebuilt from the parity as before (row 1; this is the odd ≥ 3-bit error
whose syndrome aliases to a position — the case in which ECC-only correction
would flip a fourth bit). This is the "additional cheap check" for the
residual hole of §3; it costs no logic beyond one registered flag.

### 2.5 Check-bit decode (D3)

`syndrome_decode_p` in the handler replaces the three concurrent assignments:

| Stored syndrome | Decode |
|---|---|
| `1 & (w+25/26/27) & b`, a data-bit position (field ≥ 25, ≠ 32, ≠ 64, not word 50 bits 0–12) | `(w, b)`, located |
| `1 &` one-hot `n` (0x1001 … 0x1800) | `(50, n)`, located |
| 0x1000 | `(50, 12)`, located |
| any other odd syndrome (864 of them) | not located; index outputs `(0, 0)` |
| even | not located (as before) |

`odd_errors_in_frame` keeps its name and now means "located". Word 50 is
written by every correction anyway (both write paths rewrite the whole
frame), so correcting a check bit in place adds no new kind of write. The
index outputs can no longer exceed 100. Exhaustive proof: `dec_tb` +
`fecc_ref.py check` (§4, case d1).

### 2.6 Frame buffer (D4)

`algorithm_icap_if`: the frame buffer is held in reset whenever the interface
is in `IDLE_S`, and a new one-cycle state `CHECK_BUF_S` between the fetch and
either write path starts the write only if the buffer holds exactly 101 words;
otherwise the frame is dropped unwritten (`fbuf_abort`) and re-detected.

What this does not fix: with `FREEZE_CLK` asserted inside the write burst the
free-running controller keeps writing from the frozen data word **while the
core is frozen** (2 bad writes in the bench, case j2). The algorithm files are
on the gated clock and cannot act. The fix belongs in the wrapper or
`scrubber_ip` (gate the freeze request in hardware on `icap_idle and not
sh_busy`, RTL_AUDIT §8 D4). After the thaw the residue is gone and the frame
is repaired (j2: 0 bad writes after the thaw; before: 35).

### 2.7 How a persistent veto is surfaced

* It ends in mark-and-skip: `skip_active` (core_live bit 3) and
  `beyond_capacity` — existing bits, no edit.
* `alg_dbg(7)` (was constant '0') is a sticky "a subgroup was vetoed" flag,
  cleared by the core reset. `alg_dbg` already carries `mark_debug` in
  `scrubber_ip`, so it is an ILA net without any edit; it is **not** on AXI
  (core_live shows `alg_dbg(4:0)` only).
* New output ports, left open in `scrubber_ip`: `edc_algorithm.veto_event`
  (pulse per vetoed subgroup), `veto_count` (4 bits, wraps), `fbuf_abort`
  (pulse); `syndrome_handler.recount_abort` (pulse), `recount_abort_cnt`
  (4 bits, wraps). The two counters have no reset (initial value 0), so they
  survive the watchdog's soft reset. Proposed AXI bits: §8.

---

## 3. Guarantees and non-guarantees

Assumptions: the golden parity store is right; every unmasked golden frame has
syndrome zero; the calc memory is not upset between the verify states and the
write (~100 µs).

**Guaranteed (and shown in simulation, §4):**

1. No write is issued in a subgroup whose parity difference does not have the
   syndrome its listed frames account for. A whole-frame write (rows 1, 6)
   therefore XORs into the frame a pattern `E_frame XOR O`, where `O` (the
   contribution of everything not listed) has syndrome zero.
2. An episode whose compare pass does not show exactly the stored flagged
   frames writes nothing at all.
3. A frame with a located syndrome that the parity confirms gets exactly that
   bit written, independent of `O`.
4. No index above 100 leaves the handler; a check-bit syndrome is corrected
   at word 50 or not at all.
5. The legitimate capacity is unchanged (§5).

**Not guaranteed — the residual hole.** A whole-frame write can still import
`O ≠ 0` when the syndrome of `O` is zero:

* **An ECC-invisible error in another frame of the subgroup.** The code has
  distance 4, so this needs ≥ 4 bits in one frame with zero syndrome. Such
  patterns exist with simple structure: four adjacent bits of a word starting
  at a multiple of 4 (0x000F, 0x00F0, … — FINDINGS §14.1 "adj4: not seen" is
  one), or two words × two bit positions. For a random 4-bit pattern the
  chance is about 2.4·10⁻⁴. Neither the ECC flag, nor the re-count, nor the
  veto can see such a frame; only the vertical parity holds the information.
  It is imported into a neighbour of the same subgroup only if that neighbour
  later needs a whole-frame reconstruction (even or unlocated syndrome).
  Within one word, 1240 of the 35960 four-bit patterns (3.4 %) and 8 of the
  29 runs of four adjacent bits (28 %) have syndrome zero.
  Demonstrated with a masked frame (`i3`) and with an ordinary frame carrying
  0x000000F0 in word 20 (`k2` double, `k5` unlocated triple; all XFAIL, 1 bad
  write each: the four bits are copied into the corrected frame, after which
  both frames carry the same pattern, the vertical parity cancels too, and
  the 8 wrong bits are invisible to both codes). Row 2 closes it for a
  located single-bit frame (`i1`, `k1`: one-bit write, no import) **except**
  when the single hits one of the bit positions of the invisible pattern
  (`k4`, XFAIL): the two cancel in the parity, row 2 is not confirmed, the
  frame is alone, and the parity fallback of §2.4 imports the other three
  bits. Chance per single-bit upset in such a subgroup: weight of the
  invisible pattern / 3232 (0.12 % for a nibble). The invisible frame on its
  own is never detected and never written (`k3`).
* **Random garbage in `calc[sg]`** (D1-type phase slip, a gated clock, an
  undetected golden error, a masked dynamic frame whose content changed):
  passes with probability 2⁻¹³ per vetoed subgroup and episode. With a
  persistent source the skip logic allows three attempts per 5.4 s, so the
  expected time to one false pass is about four hours of continuous garbage
  (8192 / 3 × 5.4 s). The veto is a filter with a 13-bit signature, not a
  proof.
* **Several unlisted frames whose syndromes cancel while their patterns do
  not** (e.g. two unlisted double-bit frames with equal syndromes at
  different positions). Each is ECC-visible, so the re-count sees them unless
  both arrive after the compare pass has read them — and then they are not in
  `calc[sg]` either. Closed by 0a.
* A row-2 or row-5 write on an odd ≥ 3-bit error whose alias position
  coincides with another frame's error (audit V12). Unchanged, negligible.
* `FREEZE_CLK` inside a write burst (test builds), §2.6.

**The "same bit position in two frames" case is not a hole.** Identical
patterns cancel in the parity, so `O = 0`:

* both frames listed: parity bit 0 for both → row 3 → row 5, both corrected
  (f1; with three frames f5);
* one listed, one not: stored syndrome `S`, syndrome of `calc` 0 → vetoed and
  re-count abort → next pass lists both → row 5 (f6). Before: one no-op
  write, then the pair rule;
* the CERN_0 aftermath (pairs of frames with identical check-bit syndromes
  0x1004 / 0x1002): previously decoded to word 103 and rewritten unchanged
  for ever (base: 120 no-op writes in 2 ms, 20 per ms) or, for bits 10/11,
  flipped word 6 / word 37 bit 0 in both frames; now row 5 at word 50 (f2,
  f3, f4, f7: corrected, one write per frame).

### 3.1 Mitigations evaluated (2026-11-24)

| # | Mitigation | Verdict |
|---|---|---|
| M1 | located frame: one-bit write before any whole-frame write (row 2 first, §2.4) | **in the RTL.** Closes the located case (`i1`, `k1`; FAIL on c60f688) except the bit coincidence `k4`. |
| M2 | weight parity of `calc[sg]` against the ECC class (single flag -> odd, double -> even) | **adds nothing.** Bit 12 of the Frame-ECC syndrome *is* the weight parity of the 3232 bits, and check 0b compares all 13 bits; an invisible pattern has even weight by definition. |
| M3 | weight bound on the difference a whole-frame write applies (rows 1, 6): refuse above 5 bits | **specified, not implemented** - it is a capability decision. Proof of effect: an invisible pattern has weight >= 4 (code distance 4) and a frame that needs a whole-frame write has >= 2 wrong bits, so an import with disjoint bit positions applies >= 6 bits; a bound of 5 refuses every such import (`i3`, `k2`, `k5`) and turns a silent 8-bit corruption into a declared beyond-capacity group. It does not catch overlapping positions (`k4`: 3 bits). Price: a genuine error of >= 6 bits confined to one frame is no longer corrected (the third stage of `e-chk3` is such a frame and is corrected today). Implementation: saturating popcount beside `fecc_word_syn` in `VERIFY_PAR_S` into a 4-bit sticky-saturating weight per subgroup, minus one at each row-2 `calc_word_write`, tested where `i_err_corr_single_frame` is raised (FETCH_SYNDROME_S, parity fallback, row 6); on refusal set `uncorr_frames_in_subgr`. About 45 LUTs, 4·S flip-flops (estimate). The bound must be tested on the residual, not at verify time, or four located singles plus one double would be refused. |
| M4 | bound the written difference to "the words the syndrome implies" | **not possible.** A double in one word has syndrome bits 11:5 = 0 (no word information); a double across two words gives only the XOR of the two word codes. |
| M5 | scan-side detector (below) | **specified, not in this change set's files.** The only complete answer. |

**M5, the detector that would close the hole.** Not from inside the episode:
once `O` has syndrome zero nothing the ECC provides distinguishes it. What
would close it is a detector on the scan side: a scan pass that raised no
flag in a column but left a non-zero word in `calc[sg]` has found a
difference the ECC cannot see ("silent parity mismatch"). Latched per
column/subgroup, it should (a) raise a status bit and (b) forbid whole-frame
writes in that subgroup until re-initialisation or a supervisor decision.
The non-zero test is one OR over the calc write data in `parity_calculator`
(not in this change set's files) plus S bits of state per pass; the
per-column latch is the cost. It requires the parity to be compared on every
scan pass, which the present design does only after a flag.

---

## 4. Evidence

`sim/alg_regress/run.sh` (≈ 6 min on 8 cores). One line per case; every frame
write of every bench case is audited against the bench golden image. "Before"
= `REF=c60f688 ./run.sh`, the same benches on the unfixed RTL. In both runs
the audit's one-line D1 fix is applied to the scratch copy of
`parity_calculator.vhd` (not to the repository), so that only the algorithm
differs; case h1 runs without it. Full outputs:
`sim/alg_regress/results/after_fix.txt`, `before_c60f688.txt`.

Legend: commits = frame writes, worse = writes that turned a correct bit
wrong, noop = writes that changed nothing in a wrong frame, dirty = frames
still wrong at the end, rate = writes in the last 0.5 ms, skip = mark-and-skip
seen.

| Case | Before (c60f688) | After |
|---|---|---|
| a1 CERN_0 partial view (26,27 seen; 8,9 check bits unseen) | FAIL commits=163 worse=2 noop=161 dirty=4 rate=21 | PASS commits=4 good=4 worse=0 dirty=0, recounts=1 |
| a2 same, 8,9 data bits | FAIL commits=6 worse=2 | PASS commits=4 worse=0 dirty=0 |
| a3 same, 8,9 check bits 10/11 | FAIL commits=6 worse=6 dirty=4 skip | PASS commits=4 worse=0 dirty=0 |
| b1 single-bit upset between detecting and compare pass | FAIL commits=3 worse=1 | PASS commits=2 worse=0 dirty=0 |
| b2 double-bit upset there | FAIL commits=1 worse=1 dirty=2 skip | PASS commits=2 worse=0 dirty=0 |
| b3 two-frame event while the scan is inside the column | FAIL commits=3 worse=1 | PASS commits=2 worse=0 dirty=0 |
| c1 skip expiry mid-column (beyond-capacity pair, 6 ms of retries) | FAIL commits=4 worse=1 noop=3 | PASS commits=0 worse=0 dirty=2 skip=1, recounts=18 |
| d1 exhaustive decode | FAIL located=3219/3232 aliases=864 index>100=1600 | PASS located=3232/3232 aliases=0 index>100=0 |
| d2 streaming syndrome calculator, 3832 patterns | (no calculator) | PASS consistent_refused=0 inconsistent_accepted=0 |
| f2 same check bit 2 in two frames | FAIL commits=66 noop=66 dirty=2 rate=11 | PASS commits=2 dirty=0 |
| f3 same check bit 10 in two frames | FAIL commits=2 worse=2 dirty=2 | PASS commits=2 dirty=0 |
| f4 overall-parity bit in two frames | FAIL commits=0 dirty=2 skip | PASS commits=2 dirty=0 |
| f6 same data bit, one frame seen, one not | FAIL commits=3 noop=1 | PASS commits=2 noop=0 |
| f7 CERN_0 aftermath (0x1004 ×2, 0x1002 ×2) | FAIL commits=120 noop=120 dirty=4 rate=20 | PASS commits=4 dirty=0 |
| e-chk2 double + check-bit single, same subgroup | FAIL commits=0 dirty=2 skip | PASS commits=2 dirty=0 |
| h1 garbage parity, D1 left active (last column) | FAIL commits=22 worse=20 | PASS commits=0 worse=0 dirty=2 skip=1, vetoes=3 |
| i1 masked frame changed (zero-syndrome), then a single | FAIL worse=1 dirty=1 | PASS commits=1 dirty=0 |
| i2 masked frame changed (non-zero syndrome), then a double | FAIL commits=34 worse=1 noop=33 | PASS commits=0 worse=0 vetoes=3 skip=1 |
| j1 core clock gated 3 µs in the compare pass | FAIL commits=2 worse=1 | PASS commits=1 worse=0 dirty=0 |
| j2 core clock gated in the write burst | FAIL (35 bad writes after the thaw) | PASS after the thaw: 0 bad, frame repaired; 2 bad writes while frozen remain (§2.6) |
| a1v, b1v, b2v, c1v, j1v: the same with the re-count disabled in the scratch copy (veto alone) | FAIL | PASS, vetoes=2 / 1 / 1 / 18 / 1 |
| i3 zero-syndrome change in a masked frame, then a double | worse=1 | XFAIL worse=1 — the residual hole of §3 |
| k1 invisible nibble in an ordinary frame, then a single in its subgroup | FAIL commits=1 worse=1 dirty=2 | PASS commits=1 good=1 worse=0 dirty=1 (the invisible frame itself stays) |
| k3 invisible nibble alone | PASS commits=0 dirty=1 | PASS commits=0 dirty=1 — not detected by design of the ECC (not discriminating; documents the blind spot) |
| k2 invisible nibble, then a double in its subgroup | worse=1 dirty=2 | XFAIL worse=1 dirty=2 |
| k4 invisible nibble, then a single at one of its positions | worse=1 dirty=2 | XFAIL worse=1 dirty=2 |
| k5 invisible nibble, then an unlocated triple | worse=1 dirty=2 | XFAIL worse=1 dirty=2 |

Non-regression cases (pass before and after): a4 (CERN_0 at S=4), e-A, e-B,
e-C2, e-C4, e-D, e-F, e-E1, e-H (corrected, one write per frame), e-E, e-G
(beyond capacity: 0 writes, skip), e-odd3, e-chk, e-chk3 (doubles on word
50 bits 13:12 and 12:11, six spread bits in one frame), e-adj4, the S=4 variants,
f1, f5, h2.

Totals after (re-run 2026-11-24, 53 cases): **49 PASS, 0 FAIL, 4 XFAIL**.
Per-write audit: 129 frame writes audited, 6 made a frame worse — 2 in j2
while the core clock was gated, 1 each in i3, k2, k4, k5; none outside the
documented exceptions. Before (c60f688): 23 PASS, 26 FAIL, 4 XFAIL; 740
writes audited, 98 made a frame worse. (The first agent's "19 PASS, 27 FAIL"
for its 47 cases was a miscount; the re-run gives 21 / 25 / 1.)

Bench limits that apply to every line above: the model has two 36-minor
columns, so case A is N = 2 and case H is two columns, not eight; the
Frame-ECC flags come from the bench model (validated arithmetic, §2.1), not
from a FRAME_ECCE2 primitive.

Stock bench, unmodified `sim/core_tb` (run in a scratch copy, S/G set as
`run_matrix.sh` does):

```
this RTL + D1 one-line fix   S=2 G=64   ALL CHECKS PASSED   27 commits (base: 47)
                             S=4 G=64   ALL CHECKS PASSED   31 commits
                             S=4 G=128  ALL CHECKS PASSED   31 commits
this RTL, D1 unfixed         S=2 G=64   TIMEOUT waiting for correction: cross-column frame (idx 36, far 0x80)
```

The last line is the veto doing its job: on the unfixed RTL that check
"passed" after ten garbage writes of ~600–1200 wrong bits each (audit §4.2);
the veto refuses them, so the frame is not corrected until D1 is fixed.
**This branch must be merged together with the D1 fix.**

VHDL-93 (`ghdl --std=93 -fsynopsys -frelaxed -fexplicit`, GHDL 6.0.0): the
five RTL files now analyse with no message beyond the existing
`mark_debug`-on-port warning. This was **not** true at f16d6d3:
`syndrome_handler.vhd` failed with `port "start_error_correction" cannot be
read` (its simulation-only debug process, inherited from c60f688, read the
out port). Fixed with an internal shadow signal; `fecc_syndromevalid_d`,
read by the combinational `state_machine` process, was added to its
sensitivity list (also inherited). With `-Wall` no warning is new against
c60f688. `ghdl --synth --std=93` elaborates `syndrome_handler`,
`algorithm_state_machine`, `algorithm_icap_if` and `edc_algorithm` without
error and without a latch report; its only messages are unhandled Vivado
attributes and the unused `crc_only` port (inherited).

---

## 5. Legitimate correction capability

Lost: none found. Cases A–H of FINDINGS §14.2 and the stock bench behave as
before (same frames corrected, E and G declared beyond capacity with zero
writes).

Gained: check-bit upsets inside a multi-frame subgroup (e-chk2, f2–f4, f7);
the stock bench needs 27 writes instead of 47 once D1 is fixed.

Delayed by one pass (~40–100 µs), not lost: any episode whose stored view
differs from the compare pass. That includes the harmless partial views (a4:
at S=4 the four CERN_0 frames are in four subgroups and the old RTL corrected
the two it saw at once; now the episode is dropped and all four are corrected
in the next one).

Declined where the old RTL wrote: every case in which it wrote from an
inconsistent view. Of those, the only ones that ended well before were
single-bit frames that happened to take row 2 with a garbage parity bit that
was right by chance (50 % each).

A design with a masked dynamic frame whose content changes: frames sharing its
subgroup can still be corrected when their syndrome is located (i1); a frame
that needs the parity is vetoed, permanently (i2) — a coverage loss that is
the correct outcome until D5 is fixed (exclude masked frames from both
parities).

## 6. Added resources — ESTIMATE, not synthesised

Counted from the VHDL by hand, 6-input LUTs, S = 2 / G = 64:

| Block | LUTs | FFs |
|---|---|---|
| `fecc_word_syn` (6 XOR trees, word-field select, word-50 case) + accumulator | 60–80 | 13 |
| verify control (per-subgroup syndrome XOR, counters, compare, veto flags) | ~60 | ~75 (~105 at S = 4) |
| handler re-count (comparators 6+13+20 bits, read-address mux, counters) | ~35 | 13 |
| decode (one-hot detect, priority encode, range checks; replaces 3 subtractors) | ~25 net | 0 |
| frame-buffer flush, `CHECK_BUF_S`, parity fallback | ~8 | 4 |
| **total** | **≈ 190–210** | **≈ 105 (≈ 135 at S = 4)** |

Flip-flops counted in the unoptimised `ghdl --synth` netlists at the entity
defaults, new minus c60f688: handler +13, state machine +79, ICAP interface
+2 = **+94** (hand estimate ≈ 105). LUTs cannot be measured here (no mapper
installed); the LUT column stays a hand count.

No block RAM, no DSP. About 1.1 % of the LUTs of an xc7z010. Longest new
path: calc BRAM output → 3 XOR levels → accumulator XOR → flip-flop (4 LUT
levels after an unregistered BRAM output); I expect it to meet 100 MHz but it
has not been timed.

Time: 2 cycles per entry + ~115 cycles per subgroup with entries per episode
(≤ 2.5 µs at S = 2, ≤ 5 µs at S = 4); a single-bit correction now skips the
404-cycle `MERGE_S`, so the commonest episode is ~3 µs shorter than before.

## 7. Lines touched in `rtl/v1.8/scrubber_ip.vhd`

Three added lines, no process edited:

```vhdl
signal err_frame_syndrome         : std_logic_vector(log2(words_per_frame)+log2(bits_per_word) downto 0);  -- Rev. 1.17 (D2 veto)
...
syndr_handler: ...   err_frame_syndrome            => err_frame_syndrome,   -- Rev. 1.17
algorithm: ...       err_frame_syndrome            => err_frame_syndrome,   -- Rev. 1.17
```

`edc_algorithm.err_frame_syndrome` has no default on purpose: left unwired it
would veto everything, so an unwired instance must not compile.

## 8. AXI bits proposed (not wired — integrator)

CAPFLAGS, register 0x14 (`slv_reg5`): bits 18:4 are zero at c60f688; the
hit-storm branch takes bit 3 only, and CTRL bit 14. No CTRL bit is needed
here.

| CAPFLAGS bit | Source | Meaning |
|---|---|---|
| 4 | `alg_dbg(7)` | VETO_STICKY, cleared by core reset |
| 8:5 | `edc_algorithm.veto_count` | vetoed subgroups, mod 16 |
| 12:9 | `syndrome_handler.recount_abort_cnt` | dropped episodes, mod 16 |
| 13 | sticky latch of `edc_algorithm.fbuf_abort` | frame dropped by the buffer check |

Wiring needed: connect the open ports in the two port maps of `scrubber_ip`
(`veto_event`, `veto_count`, `fbuf_abort`, `recount_abort`,
`recount_abort_cnt`), one new `scrubber_ip` output (e.g. `corr_guard_dbg(9
downto 0)`), pass it through `scrubber_wrapper`, assign `slv_reg5(13 downto
4)` in `fault_Injection_axi_interface`. A veto that persists is already
visible without any of this as `skip_active` / `beyond_capacity`.

## 9. Merge instructions (trial merge done 2026-11-24)

Tried in a throw-away clone (no worktree touched): `fix/alg-veto` (ddcef5b)
merged with `fix/wd-pcalc-bench` at b9d5064 (which contains
`feature/hit-storm`). **No textual conflict**; git merges
`rtl/v1.8/scrubber_ip.vhd` on its own (the three lines of §7 fall between
the sibling's hunks). The sibling was still a WIP checkpoint at that commit:
repeat steps 3-5 on its final head.

1. `git checkout <integration branch> && git merge --no-ff fix/wd-pcalc-bench`
2. `git merge --no-ff fix/alg-veto` — expect no conflict. If
   `scrubber_ip.vhd` does conflict, keep the sibling's side and re-add the
   three lines of §7 (one signal, one association in each of the port maps
   `syndr_handler` and `algorithm`).
3. Apply `sim/alg_regress/merge/core_tb_mid_write_race.patch` (two lines in
   the sibling's `core_tb.vhd`, stimuli (a2) and (b2)). Without it the merged
   bench stops at
   `FAIL: (b2) second upset in the same frame during the write-back did NOT land mid-episode (handler busy = '0', write-backs since the first upset: 0)`.
   That is a race in the stimulus, not an RTL fault: (a2)/(b2) wait for
   `core_live(5)` (algorithm ICAP request) to be '1', and start 10 ns after
   the previous check's `wait_clean`, which returns ~0.8 us after the commit
   while the request of the *previous* episode is still up (the pad frame is
   still being written). On the sibling alone the polling phase happened to
   fall later. The patch waits for the old request to drop first.
4. In `sim/core_tb/core_tb.vhd` make `EXPECT_ALG_FIX : boolean := true` the
   default (the audit is then hard in the two partial-view sections).
5. Run `sim/core_tb/run_matrix.sh` and `sim/alg_regress/run.sh`. Measured on
   the trial merge with steps 3 and `GEN=-gEXPECT_ALG_FIX=true`:
   * core_tb S=2 G=64: `==== CORE CLOSED-LOOP TB: ALL CHECKS PASSED ====`,
     `AUDIT: 131 write-backs; 0 made a frame worse (0 of them in 0 XFAIL check(s)); 0 changed nothing; XPASS: 0`
     (sibling alone, its notes: 144 write-backs, 3 worse, 14 changed nothing);
   * core_tb S=4 G=64 and S=4 G=128: both `ALL CHECKS PASSED` (audit lines in §11)
   * alg_regress: `SUMMARY: 47 passed, 0 failed, 4 known limitation (XFAIL), 1 skipped`
     (run before e-chk3 was added: 48 expected now)
     — h1 reports SKIP because D1 is fixed in the tree and cannot be staged;
     run.sh prints `D1 one-line fix on the scratch copy: not-needed`.
6. `alg_tb.vhd` is a frozen derivative of `core_tb.vhd` at c60f688 and uses
   only `scrubber_ip` ports that exist there; it elaborates unchanged against
   the sibling's `scrubber_ip` (new ports and generics have defaults). If a
   later change adds a port without a default, add it to the port map in
   `alg_tb.vhd`.
7. Without the sibling's D1/D7 change this branch is safe but the last
   scanned column is uncorrectable (§4, stock bench timeout). Do not ship it
   alone.
8. Mark-and-skip (sibling's D8 re-keying): nothing to do; a dropped or fully
   vetoed episode never requests the algorithm channel, so it is write-less
   under either keying. Verified by c1, c1v, e-E, e-G, h1, i2 on c60f688 and
   by c1/c1v/e-E/e-G/i2 on the trial merge.
9. Wire the status bits of §8 (still free in the merged
   `fault_Injection_axi_interface.vhd`: `slv_reg5(18 downto 4)` are zero).
10. Test builds: gate `FREEZE_CLK` in hardware (§2.6).
11. First Vivado build: check the timing of the calc-BRAM -> `vfy_acc` path
    and the utilisation delta against §6.

## 10. Not done, open

* No synthesis, no silicon. The re-count relies on the compare pass meeting
  the same SYNDROMEVALID pulses, at the same sampling point, as the detecting
  pass. That is the same assumption the store path already makes (it is what
  makes the column-last frame work, which the stock bench checks), but it has
  only been exercised in the bench model.
* A group with 2^log2(G) flagged frames wraps the count field to 0 (existing
  limitation); the re-count then never matches and the group ends in the
  skip. Not reachable on this device (largest column < 64 minors).
* The silent-parity-mismatch detector of §3.
* Why the handler missed frames 8/9 in the ILA capture of 2026-11-23 is still
  unknown; whatever the cause, that episode would now be dropped and retried.
* D5, D6, D7, D8 are untouched.
* `CHECK_BUF_S` drops a frame after the ICAP has been requested, so such an
  episode counts as one that wrote for the mark-and-skip logic. A persistent
  cause would retry without ever engaging the skip. Only reachable with a
  gated clock or a broken fetch; `fbuf_abort` is the signal to watch.
* M3 (weight bound) and M5 (silent-parity-mismatch detector) of §3.1.
* The stock and sibling benches never trigger 0a or 0b (0 vetoes, 0 re-count
  aborts in every stock run); only `alg_regress` exercises them.

## 11. Verification pass of 2026-11-24 (second agent)

Everything below was re-run from scratch; outputs in
`sim/alg_regress/results/` (`after_fix.txt`, `before_c60f688.txt`,
`stock_core_tb.txt`).

Reproduced exactly:

* `run.sh` on the fixed RTL: 46 PASS / 0 FAIL / 1 XFAIL for the first
  agent's 47 cases, every measured value in the §4 table identical.
* `REF=c60f688 run.sh`: every "Before" line of §4 identical.
* Every required case is discriminating (FAIL on c60f688, PASS here): a1-a3,
  b1-b3, c1, d1, f2-f4, f6, f7, e-chk2, h1, i1, i2, j1, j2, the five
  veto-alone variants, and the new k1. Not discriminating by nature: the
  capacity cases A-H and f1/f5 (correct before and after), k3 (blind spot),
  d2 (no calculator before).
* Stock `sim/core_tb` in scratch copies: c60f688 PASS with 47 commits; this
  RTL + D1 one-liner PASS at S2G64 / S4G64 / S4G128 with 27 / 31 / 31
  commits; this RTL without D1: `TIMEOUT waiting for correction:
  cross-column frame (idx 36, far 0x80)` with 3 vetoes.
* No legitimate correction lost in any case.

Did not reproduce / corrected in these notes:

* "Before: 19 PASS, 27 FAIL" - it is 21 / 25 (miscount).
* "The five RTL files analyse with --std=93 with no message" - the handler
  did not analyse at all under --std=93 (out port read, inherited). Fixed.
* `sim/alg_regress/results/` was cited but did not exist. Now committed.
* "Row 2 closes it for the frames with a located single-bit syndrome" - not
  when the bit coincides with the invisible pattern (k4). §3 corrected.
* A `__pycache__` directory had been committed; removed.

Added: cases k1-k5, §3.1, the trial merge and the bench patch of §9, the
`ghdl --synth` run and the flip-flop count of §6.

Trial merge, `sim/core_tb` of the sibling with `-gEXPECT_ALG_FIX=true` and
the two-line patch of §9 step 3 (last lines of each run):

```
S=2 G=64   AUDIT: 131 write-backs; 0 made a frame worse (0 of them in 0 XFAIL check(s)); 0 changed nothing; XPASS: 0
           ==== CORE CLOSED-LOOP TB: ALL CHECKS PASSED ====
S=4 G=64   AUDIT: 135 write-backs; 0 made a frame worse (0 of them in 0 XFAIL check(s)); 0 changed nothing; XPASS: 0
           ==== CORE CLOSED-LOOP TB: ALL CHECKS PASSED ====
S=4 G=128  AUDIT: 135 write-backs; 0 made a frame worse (0 of them in 0 XFAIL check(s)); 0 changed nothing; XPASS: 0
           ==== CORE CLOSED-LOOP TB: ALL CHECKS PASSED ====
without the patch, S=2 G=64:
           FAIL: (b2) second upset in the same frame during the write-back did NOT land mid-episode (handler busy = '0', write-backs since the first upset: 0)
```

Lint summary (my four RTL files): no out port read; no latch (`ghdl --synth`
reports none; every combinational process assigns defaults or all branches);
every `report` is inside `synthesis translate_off/on` (scanned); reset or
initial value on every new register (`rc_abort_cnt` and `i_veto_count` have an
initial value only, on purpose, to survive the soft reset); counters checked
against their limits: `rc_idx` log2(G)+1 bits, saturates at G, compared with
a count <= G-1; `vfy_addr`/`vfy_didx` 7 bits for 0..101 / 0..100;
`frame_buffer_data_count` 8 bits for 101; `fecc_word_syn` word field
w+27 <= 127 in 7 bits, 13-bit accumulator; `vfy_cnt` same width as
`err_frame_count`.
