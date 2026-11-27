# FIX1_NOTES — branch `fix/wd-pcalc-bench`

Scope: RTL_AUDIT defects D9 (watchdog), D1 (parity_calculator pass exit), D8 (mark-and-skip
keying), bench hardening in `sim/core_tb`, D7/D10 assessment. GHDL simulation only — nothing
here was synthesised, built or run on a board.

History: a first agent worked on this branch and was cut off by a usage limit without a
report; its uncommitted state was saved as `f3ac530` ("WIP checkpoint"). A second agent
(this log) resumed from there on 2026-11-24. Entries below are appended as work completes.

## Log (chronological, appended as work proceeds)

- 2026-11-24 resume: notes file created before anything else. State at resume: HEAD f3ac530,
  WIP diff vs 27db99a = 846 added lines in parity_calculator.vhd, scrubber_ip.vhd,
  scrubber_ip_pkg.vhd, core_tb.vhd, build.sh, run_matrix.sh. No sim logs were left in
  `sim/core_tb/` (only a stale `core_tb` binary from 23 Nov 16:21, older than the sources).
- 2026-11-24 resume, first build of the WIP as found: it builds and `./build.sh` ends with
  `==== CORE CLOSED-LOOP TB: ALL CHECKS PASSED ====` at S=2/G=64 (4 min 15 s wall, 31.2 ms
  simulated; summary line `AUDIT: 144 write-backs; 3 made a frame worse (3 of them in 2 XFAIL
  check(s)); 14 changed nothing; XPASS: 0`). So the WIP was functionally complete for D9, D1,
  D7, D8, D10 and bench items (a) (b) (c) (d) (e); what was missing was every piece of
  before/after evidence, the matrix, a TEST_FREEZE check, and these notes.
- Added `sim/core_tb/evidence.sh`: copies rtl/ + sim/ to a scratch directory, puts ONE defect
  back by regex (the worktree is never edited) and runs the bench section that must catch it.
  `./evidence.sh list` names the variants. All FAIL lines quoted below come from it.

## Evidence table (S=2, G=64 unless stated; "before" = defect put back by evidence.sh)

| Item | Command | Before (defect back) | After (this branch) |
|---|---|---|---|
| D9 static | `evidence.sh d9_range -gSECTION_G=1` | elaboration: `scrubber_ip: wd_cnt (max 16777215) cannot reach wd_timeout_cycles = 268435456 - the watchdog could never fire` | elaborates |
| D9 bench (b) | `evidence.sh d9_noassert -gSECTION_G=1` | `./core_tb:error: bound check failure at ../../rtl/v1.8/scrubber_ip.vhd:1401` (the preload of the production count into a 24-bit-range counter) | `PASS: watchdog fired (timeout 268435456 cycles), core recovered with golden PRESERVED (down 150000000 fs)` |
| D1 + audit (a) | `evidence.sh d1 -gEND_BACK_G=0 -gSECTION_G=2` | `FAIL: write-back made frame idx 36 (far 128) WORSE: 1187 bit(s) that were correct are now wrong, first at word 0 bit 2 (wrong bits before 2, after 1188)` | `PASS: D1: adjacent double-bit, first frame of the last column (idx 36) corrected` + `PASS: last column: one write-back per frame, the last two frames are scrubbed (END_BACK_G=2)` |
| D1 hunks alone | `evidence.sh d1_only -gSECTION_G=2` | PASSES (see note 1) | same |
| D7 | `evidence.sh d7 -gSECTION_G=2` | `TIMEOUT waiting for correction: D7: frame AT silicon's end_frame_addr position (idx 70, last-1)` | `PASS: D7: frame AT silicon's end_frame_addr position (idx 70, last-1) corrected`, `PASS: D7: LAST frame of the scan range (idx 71) corrected` |
| D8 | `evidence.sh d8 -gSECTION_G=5` | `FAIL: no-progress livelock NOT ended by mark-and-skip: 64 write-backs (64 of them changing nothing) in 6000000000000 fs after the re-init, self_fault='1'` | `PASS: no-progress loop ended by mark-and-skip after 2 write-back(s) that changed nothing (167380000000 fs after the re-init); no self-fault` |
| D10 | `evidence.sh d10 -gSECTION_G=6` | `FAIL: watchdog blind to a hang inside a correction episode (handler busy for 2300020000000 fs, held off) - audit D10` | `PASS: episode watchdog fired on a hang with the handler busy; golden preserved` |
| bench (d) | `evidence.sh tb_mid -gSECTION_G=1` (old `scrub_diag(4)` key back in stimulus (a)) | `FAIL: (a) upset in another frame did NOT land mid-episode (handler busy = '0', write-backs since the first upset: 1)` | `PASS: all mid-correction interleavings handled, each landing verified` |
| (e) partial view V3 | `evidence.sh none -gSECTION_G=3 -gEXPECT_ALG_FIX=true` | `FAIL: write-back made frame idx 5 (far 5) WORSE: 1 bit(s) that were correct are now wrong, first at word 30 bit 6 (wrong bits before 1, after 1)` | default (`EXPECT_ALG_FIX=false`): `XFAIL (known: audit D2, needs the algorithm fix): same-subgroup upset between detecting and compare pass: 1 write-back(s) made a frame WORSE; then frames_dirty=0, skip='0'` |
| (e) CERN_0 | `evidence.sh none -gSECTION_G=4 -gEXPECT_ALG_FIX=true` | `FAIL: write-back made frame idx 24 (far 24) WORSE: 1 bit(s) that were correct are now wrong, first at word 50 bit 2 (wrong bits before 1, after 1)` | default: `XFAIL (known: audit D2, needs the algorithm fix): cern0 pattern, partial view after HOLD release: 2 write-back(s) made a frame WORSE; then frames_dirty=4, skip='1'` |

Note 1 — D1 cannot be shown on its own once D7 is in. The D7 fix restricts the
`end_frame_addr` exit to the init sweep and to legacy unbounded passes, so a bounded compare
pass never leaves through the exit that forgot `start_calc`. With the three D1 hunks removed
and D7 kept, section 2 passes. The D1 hunks are therefore defence in depth on this branch
(they are the whole fix if the integrator takes D1 without D7); the `d1` variant puts BOTH
back, which is the code as audited.

Further evidence rows (added after the table above was first committed):

| Item | Command | Before (defect back) | After (this branch) |
|---|---|---|---|
| (e) 16-frame burst at S=4 | `evidence.sh d1 4 -gEND_BACK_G=0 -gSECTION_G=1 -gAUDIT_WARN_G=true` (audit downgraded to a count so the run reaches the burst) | `TIMEOUT waiting for correction: hit-storm (b): SIXTEEN simultaneous single-bit frames`; 22 `AUDIT WORSE (counted)` lines on the way, first `frame idx 36 1117 new wrong bit(s)`, last `frame idx 52 651 new wrong bit(s)` | `PASS: 16-frame burst at S=4: 16 write-backs, none made a frame worse` (matrix, see below) |
| watchdog vs TEST_FREEZE | `evidence.sh wd_freeze -gSECTION_G=7` | `FAIL: watchdog fired while the scan was parked by TEST_FREEZE (a commanded silence, not a hang)` | `PASS: TEST_FREEZE holds the watchdog off (700 us frozen against 200 us left on the counter)` |
| section 7 (b) freeze inside an episode | `evidence.sh d8_freeze -gSECTION_G=7`, `evidence.sh d1_only -gSECTION_G=7` | PASSES in both (not discriminating, see D8 "not covered") | `PASS: episode interrupted 5 times by TEST_FREEZE: no skip, one write-back, none worse` |
| section 7 (c) / section 1 HOLD assertion | `evidence.sh d8_hold -gSECTION_G=7`, `... -gSECTION_G=1` | PASSES in both (not discriminating) | `PASS: HOLD_CORRECTION raised inside 1 episode(s): no skip, corrected with 1 write-back(s), none worse` |
| (c) check bits | `evidence.sh none -gSECTION_G=8` | n/a (model change, no defect to put back) | `PASS: single check-bit upsets (bits 3, 11, 12 of word 50): one write-back each, none worse (ECC_REAL_G=true)` |

## Per item

### D9 — watchdog could not fire — DONE (simulation)
- `scrubber_ip.vhd`: `wd_cnt` is `subtype wd_cnt_t is integer range 0 to wd_timeout_cycles`
  (was `0 to 16777215` against 2**28). Concurrent static assertion next to `watchdog_p`:
  `wd_cnt_t'high >= wd_timeout_cycles`, severity failure (GHDL evaluates it at elaboration;
  Vivado evaluates static concurrent assertions at synthesis — not checked here, no Vivado).
- `scrubber_ip_pkg.vhd`: `wd_timeout_cycles_c := 268435456`; the entity generic defaults to it,
  so the bench runs the DUT with the production value (`WD_TIMEOUT_G`), not the old private
  20000. A second instance `prod_elab` (all generics at default, silicon scan range, clock
  stopped) exists only to be elaborated with the values that go to silicon.
- New sim-only input `sim_wd_near` (inside `translate_off`): a rising edge preloads the counter
  20000 cycles short of the limit, so compare / fire / recovery are the production path and
  only the 2.7 s of counting is skipped. Port default '0'; the wrapper needs no change.
- `wd_fires` now wraps explicitly (`mod 256`).
- BEHAVIOUR CHANGE the integrator must know: on silicon the watchdog has never been able to
  fire (audit D9: register removed by synthesis). After this fix it can. `test_freeze` was added
  to its hold-offs for that reason (a scan parked by software for > 2.7 s would otherwise be
  soft-reset mid-injection; section 7 (a) proves the need: FAIL line in the table). Any OTHER
  commanded silence longer than 2.7 s that is not `enable=0`, `test_freeze`, or an injector
  request/grant will now cause a soft reset. The bench provokes none (the final check fails if
  the watchdog fired more often than the bench asked for); `scrubber_ip.vhd` was not searched
  exhaustively for one, and the wrapper and the AXI software were not reviewed at all.
- Other counters of the same class in the files I own (searched every `integer range` and
  every counter compared with a generic/constant):
  - `wd_fires : integer range 0 to 255`, incremented without wrap: range error in simulation
    at the 256th fire, silent wrap in hardware. Fixed (`mod 256`). Mild form of the class.
  - `wd_ep_cnt` (new, D10): range `0 to 4*wd_timeout_cycles`, with its own assertion.
  - `storm_cnt : integer range 0 to hit_storm_limit` — derived from the generic, compared with
    `hit_storm_limit - 1`: correct. `wd_hold 0..31` (uses 16), `fx_n 0..words_per_frame`,
    `tf_wait_cnt` (saturates on its own MSB), `skip_timer` (29 bits, counts down from all-ones),
    `fail_cnt` (2 bits, max 3): correct.
  - `parity_calculator.vhd`: no integer-range counters; `pass_frames` is 20 bits against a
    per-column frame count that fits the 7-bit minor field: correct.
  - One stale comment corrected: the mark-and-skip mask is 2**29 cycles (~5.4 s), not 2**28.
  - None found beyond these. `edc_algorithm/**` and `syndrome_handler/**` were NOT searched
    (not mine).

### D1 — `end_frame_addr` exit left `start_calc` set — DONE (simulation)
- `parity_calculator.vhd`, three hunks: (1) the `end_frame_addr` exit clears `start_calc`;
  (2) `idle` clears `start_calc` on every visit, so no exit can leave the read-address counter
  running; (3) sibling found: `read_mem` re-phases `calc_word_rd_addr_i` when it sets
  `start_calc` at word 98 of the dummy frame — a pass that stalled there (grant withdrawn)
  and is read again would otherwise run on from the first attempt.
- Sibling exits checked: the group-change exit and the bounded-pass (op completion) exit both
  already cleared `start_calc`; the `end_frame_addr` exit was the only one that did not.
- Evidence: table, rows "D1 + audit (a)" and "16-frame burst at S=4". See note 1: with D7 in,
  bounded passes no longer take that exit, so the hunks cannot be discriminated separately.
- Not covered: hunk (3) has no stimulus that reaches it (section 7 (b) passes without it).
  Silicon status unchanged from the audit: "the code path is taken", frame-level mis-write
  never observed on a board.

### D7 — frames 0x401BA9 / 0x401BAA never read — ASSESSED: REAL in simulation, FIXED (simulation)
- Assessment: confirmed. With the bench's range end placed as on silicon (`END_BACK_G=2`:
  `end_frame_addr` two frames short of the last frame of the last column) and the old range
  test, an upset in the frame AT `end_frame_addr` is never corrected (table, row D7). The old
  calculator compared the Frame-ECC FAR output — which leads the streamed frame by one — with
  `end_frame_addr`, so every pass over the last column and the init sweep ended after frame
  0x401BA8.
- Fix (`scrubber_ip.vhd` `scan_range_p`, `parity_calculator.vhd`): the range ends with the
  complete column that `end_frame_addr` points into, from the measured geometry
  (`top/bot_col_minors`). The calculator receives the last frame inclusive (`scan_last_addr`)
  and compares the frame just streamed (`locked_far`), init sweep and unbounded passes only;
  the syndrome handler receives the address after it (`scan_end_excl`) on its unchanged port.
  `prod_elab` prints what silicon's value resolves to:
  `IPDBG scan range: end_frame_addr=4201385 -> last frame 4201386 (column of 43 frames)`,
  i.e. 0x401BA9 -> 0x401BAA.
- Not covered / doubts: (i) simulation only; the audit's own open point stands — one injection
  at 0x401BAA with a readback verdict settles it on a board. (ii) The golden store is now
  built over two more frames in that column; the bench geometry has 36-frame columns, the
  43-frame silicon column was elaborated but not simulated. (iii) `syndrome_handler.vhd` was
  not edited, only fed a different end address; its use of that port was verified by the
  straddling-pair check in section 2, not by reading it.

### D8 — mark-and-skip re-keyed on "the episode changed nothing" — DONE (simulation), with one deviation
- `scrubber_ip.vhd`, new `alg_fx_p`: CRC-32 of the 101 words the algorithm FETCHES and of the
  101 words it WRITES BACK, both tapped where they pass the arbiter. Equal = the write-back
  was a no-op. `mark_skip_p` now resets its streak only when a write-back of the episode
  differed from what was fetched (`ep_changed`); an episode that wrote nothing or only no-ops
  counts. Three in a row on the same group (half & column) -> group masked for 2**29 cycles,
  `beyond_capacity` raised — limit, mask time and flag unchanged from Rev. 1.13. The verdict is
  taken three cycles after the episode ends so that its last write-back is included.
- DEVIATION from the brief ("same group/subgroup, same signature, N times"): the key is
  group + "no bit changed", not a stored syndrome signature. Reason given in the code comment
  and kept: it needs no per-subgroup state and it is exactly the property that separates the
  two detectors. Consequence to be aware of: a loop that changes the frame every time
  (A->B->A) is NOT mark-and-skip's; it runs into the hit-storm limit (64 writing episodes
  without a clean pass -> sticky `self_fault`). That split is written out above `mark_skip_p`
  (the hit-storm relation the brief asked for). Granularity is the group, not the subgroup.
- Legitimate convergence: every episode of section 1 that corrects something changes the
  frame; `PASS: mark-and-skip stayed quiet` and the storm check's
  `assert skip_seen = '0'` (the storm changes the frame at every write-back) hold.
- Evidence: table row D8 (64 no-op write-backs and the hit-storm self-fault before; 2 no-op
  write-backs, skip, no self-fault after). Section 4 (cern0) also ends in the skip now instead
  of writing for ever: `IPDBG mark-and-skip: group skipped after 3 episodes without effect
  (last one had_write='1')`.
- Not covered: the "forget the streak under HOLD / TEST_FREEZE" clause (unchanged from Rev.
  1.13) is not reached by any stimulus I could build: with the core clock running TEST_FREEZE
  stalls an episode rather than aborting it, and HOLD withholds new flags but lets a running
  episode finish with its write-back. Sections 7 (b), 7 (c) and the HOLD assertion in section
  1 are therefore guards that pass with the clause removed (`d8_freeze`, `d8_hold`). The
  clock-gated freeze of the wrapper (audit D4) is not modelled in this bench. A CRC collision
  (wrong "unchanged") is possible in principle at 2**-32 per write-back; a wrong "changed"
  only delays the skip. `alg_fx_p` adds two 32-bit CRC registers fed from the ICAP data paths:
  NOT synthesised, timing unknown.

### D10 — hang inside an episode invisible to the watchdog — DONE (simulation); brief asked only for an assessment
- Assessment: real once D9 is fixed — with `sh_busy` as a hold-off, a hang that starts inside
  an episode is never timed (table row D10: handler busy 2.3 ms with the counter 200 us from
  its limit, no fire).
- `watchdog_p`: second timer `wd_ep_cnt`, cleared only by a completed pass and by the
  commanded silences (enable low, test_freeze, injector request/grant); episodes do NOT clear
  it. Fires at 4 x `wd_timeout_cycles` (10.7 s). Section 6: a hang with the handler busy is
  recovered, golden preserved, the frame then corrected.
- Doubt: 10.7 s is a judgement (the code comment cites ~1 s as the longest handler-busy stretch on record, FINDINGS 14.3; I did not re-check that figure).
  A legitimate stretch of > 10.7 s without one completed pass would be soft-reset. Still not
  covered, as the comment says: a hang while enable is low, test_freeze is high or an injector
  request is stuck; the other single-event waits of D11.

### Bench (`sim/core_tb/core_tb.vhd`) — generics: `WD_TIMEOUT_G`, `AUDIT_WARN_G`, `EXPECT_ALG_FIX`, `ECC_REAL_G`, `END_BACK_G`, `SECTION_G`
- (a) per-write audit — DONE. Every committed frame is compared with golden before and after;
  any bit that was right and is now wrong is `FAIL: write-back made frame idx N ... WORSE`,
  immediately. `-gAUDIT_WARN_G=true` downgrades it to a counted `AUDIT WORSE (counted)` line
  and a summary `AUDIT:` line. No-op commits on a frame that is still wrong are counted too.
- (b) watchdog through the production path — DONE, see D9. Final check: the watchdog fire
  count must equal what the bench provoked (a recovery nobody asked for is a failure).
- (c) word 50 as real check bits — DONE as a model option, default on (`ECC_REAL_G=true`):
  bits 11:0 give a one-hot syndrome, bit 12 only the overall parity. Section 8 checks single
  check-bit upsets; section 4 uses them in the cern0 pattern. Not done: the model is still the
  bench's own position code for data bits, not the Xilinx H-matrix (audit section 5 / D3 is
  about the real decode and belongs to the algorithm branch).
- (d) mid-correction checks — DONE. Placement by handler-busy (`pcalc_dbg(7)`), FAR position
  and the algorithm's ICAP request; every landing asserted by `assert_mid`. Table row (d).
  The same-subgroup variant of the old (a) is a real mis-correction (audit D2) and moved to
  section 3 as XFAIL.
- (e) permanent checks — DONE: section 2 (D1 column, D7 last frames, straddling pair),
  16-frame burst at every S (the old S=4 skip is gone), section 3/4 (partial views, gated by
  `EXPECT_ALG_FIX`), section 5 (no-progress skip + D6 documented), section 6 (D10),
  section 7 (TEST_FREEZE), section 8 (check bits).
- D6 (golden re-init with an upset present learns it) — DOCUMENTED, not fixed. Section 5
  prints `KNOWN (audit D6, not fixed): golden re-init with an upset present LEARNED it -
  frame 13 is still upset and will stay so; its column is skipped (beyond_capacity)`; if the
  frame ever comes out clean it prints a NOTE asking for the expectation to be updated.
- `build.sh`: full log in `work/core_tb.log`, exit status is the simulator's, default
  `--stop-time` 120 ms (the run ends by itself at ~33 ms). `run_matrix.sh`: `LOGDIR`, 120 ms.
- `evidence.sh`: described at the top of this file.

## Findings beyond the audit

1. Fixing D9 exposes TEST_FREEZE: with a watchdog that can fire, a scan parked by software
   for longer than the timeout is soft-reset in the middle of the test. Made a hold-off;
   section 7 (a) is the check (FAIL line in the table).
2. `wd_fires` (0..255) had no wrap: a range error in simulation at the 256th fire.
3. D1 and D7 are not independent: the D7 fix removes bounded passes from the exit D1 lives in.
4. HOLD_CORRECTION and TEST_FREEZE do not abort a RUNNING episode when the core clock keeps
   running: the freeze stalls it (handler stays busy for the whole freeze, then one normal
   write-back), HOLD lets it finish with its write-back. The comment in `mark_skip_p`
   ("hold/freeze abort the handler") describes something this bench cannot produce; that
   clause has no check.
5. With D8 fixed the cern0 pattern no longer writes for ever even WITHOUT the algorithm fix:
   two worse write-backs, then the group is skipped with four frames still upset
   (`frames_dirty=4, skip='1'`). That is a bounded failure, not a correction — the frames stay
   wrong until the mask expires and the pattern is retried.
6. The V3 route (same-subgroup upset between the detecting and the compare pass) makes one
   frame worse by one bit and then ends clean (`frames_dirty=0`): the bench could only ever
   see it through the per-write audit.
7. The G axis of the matrix exercises nothing in this bench: the S4G64 and S4G128 logs are
   identical to the nanosecond (columns are 36 frames, below both G values). Three
   configurations, two distinct behaviours.
8. Bench frame idx 40 is the masked "dynamic" frame; `frames_dirty` does not count it, so a
   check that injects there passes vacuously. Section 8 uses idx 45 for that reason.
9. `run_matrix.sh` traps TERM without exiting: a SIGTERM runs `restore` and the script
   carries on. Harmless for results, but it cannot be stopped with a plain `kill`.

## Not done / open

- Nothing was synthesised. Unknown: whether Vivado accepts the static assertions as written,
  what it builds for `wd_cnt` / `wd_ep_cnt` (29- and 31-bit counters), timing of the two CRC-32
  registers in `alg_fx_p`, and resource cost of all of it.
- No board run. D1, D7, D8, D9, D10 fixes are simulation results only.
- D6 not fixed (documented by section 5). D2/D3/D4/D5/D11 are not this branch's.
- Bench item (c): check bits only; the data-bit syndrome is still the bench's own code.
- The clock-gated freeze (`FREEZE_CLK`, audit D4) is not modelled; section 7 covers the
  parked-scan freeze only.
- The audit's own reproducer (`campaign/2026-11-23_audit/repro/run_audit.sh`) was not re-run
  against this branch; the sections above re-implement its scenarios inside `core_tb`.

## Merge notes for the integrator

- Files touched: `rtl/modules/parity_calculator/parity_calculator.vhd`,
  `rtl/v1.8/scrubber_ip.vhd`, `rtl/v1.8/scrubber_ip_pkg.vhd`, `sim/core_tb/{core_tb.vhd,
  build.sh, run_matrix.sh, evidence.sh}`, `FIX1_NOTES.md`. Nothing under `edc_algorithm/**` or
  `syndrome_handler/**`.
- Interface changes: `scrubber_ip` has one new input, `sim_wd_near` (default '0', used only
  inside `translate_off`); `parity_calculator.end_frame_addr` now means "last frame,
  inclusive" (it is fed `scan_last_addr` by `scrubber_ip`; any other instantiation — e.g.
  `parity_calculator_tb.vhd`, not updated, not run — must follow); `syndrome_handler` is
  fed `scan_end_excl` on its unchanged port; package constant `wd_timeout_cycles_c` is new.
  The wrapper keeps passing `end_frame_addr = 0x401BA9`; the scan now covers 0x401BA9 and
  0x401BAA.
- When `fix/alg-veto` is merged: run `GEN=-gEXPECT_ALG_FIX=true ./build.sh`. Expected then:
  sections 3 and 4 print `PASS: ... no write-back made a frame worse` instead of `XFAIL`. If
  that holds, make `EXPECT_ALG_FIX` default `true` in `core_tb.vhd`. Before flipping, the
  default run already tells you: an `XPASS:` line means the fix is in and the generic is
  stale. If the algorithm fix changes how many write-backs an episode issues, the exact-count
  assertions (16 for the burst, 1/3/2 in section 2, 3 in section 8, 1 in section 7) are the
  first to complain.
- Other generics: `AUDIT_WARN_G` stays `false` (hard failure). `ECC_REAL_G` stays `true`.
  `END_BACK_G` stays 2 (silicon-like range end). `WD_TIMEOUT_G` stays at the package value.
  `SECTION_G=n` runs init + one section and ends without the ALL CHECKS line (evidence runs).
- Conflicts to expect: `core_tb.vhd` if the sibling added checks (this branch wraps the whole
  old body in `if sec(1) then ... end if;` and appends sections 2-8 before the summary);
  `scrubber_ip.vhd` only if the sibling touched `mark_skip_p` / `watchdog_p` / the port maps of
  the calculator and the handler.
- After the merge: `cd sim/core_tb && ./build.sh` must end with
  `==== CORE CLOSED-LOOP TB: ALL CHECKS PASSED ====`, then `./run_matrix.sh` (about 5-9 min
  per configuration on this machine).
- First silicon build with this branch: watch `core_live(2:0)` (watchdog fire count) — it can
  be non-zero for the first time. A fire during an idle soak means a hold-off is missing.

## Final bench and matrix result (RTL + bench as of commit 9adbc4f; later commits touch only this file)

How it was run: the committed tree (`git archive HEAD rtl sim/core_tb sim/injector_tb/unisim_stub.vhd`)
was unpacked three times into a scratch directory and `./run_matrix.sh <S> <G>` (which calls
`build.sh`) was run in each copy, in parallel. The script itself was not run in its
three-in-sequence form in the worktree.

```
S          G          RESULT
2          64         PASS
4          64         PASS
4          128        PASS
```

Each log ends with `==== CORE CLOSED-LOOP TB: ALL CHECKS PASSED ====`; S=2/G=64 at 33.8 ms
simulated: `AUDIT: 149 write-backs; 3 made a frame worse (3 of them in 2 XFAIL check(s)); 14
changed nothing; XPASS: 0`. The three worse write-backs are the two XFAIL sections (3 and 4),
which is what `EXPECT_ALG_FIX=false` is for. The same three configurations also passed one
commit earlier (dfaec6b, before section 7 (c)). Two XFAIL and one KNOWN (D6) line are printed
in every passing run — "ALL CHECKS PASSED" does not mean the device ended clean in sections 4
and 5.

VHDL-93 check (side note): `ghdl -a --std=93c` on `parity_calculator.vhd` gives the same error
profile as the base version at 27db99a (overloaded `=` / `/=` on std_logic_vector, pre-existing,
GHDL strictness); nothing new from this branch. `scrubber_ip.vhd` cannot be analysed in that
mode because its sub-units do not analyse, so its VHDL-93 status rests on reading the diff
(no 2008-only construct seen) — not on a tool.
