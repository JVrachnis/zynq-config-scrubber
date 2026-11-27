# Test-methodology audit — 2026-11-23

Scope: every headline number in `campaign/2026-09-01_validation/FINDINGS.md` §13–19 and
`campaign/2026-09-03_matrix/MATRIX.md`, held to the project's own rule: *a figure whose
verdict cannot fail is not a measurement*. Read-only: no board, no edits, no git writes.
Method: read the scripts and the injector RTL, then **recount every figure from the raw
CSV rows in the logs** (not from summary lines or FINDINGS). Scratch parsers are not kept
in the repo; each recount below names the log and the rule so it can be redone in minutes.

Legend. **[V]** = verified by me from logs/code today. **[I]** = inferred, not proven.
Grades: SOLID / WEAK / VACUOUS / WRONG / UNVERIFIABLE. 95 % intervals are Clopper–Pearson.

Already known from today's other agents (verified where cheap, not re-argued here):
(1) `replay.tcl` has no landing check and the Rev 1.15 guard refuses columns 19–24;
(2) `selfupset_ebd.py` is one frame early, test-build list from another placement, 05/05b
identical targets; (3) stale AXI reads after a DAP wedge, `hits/800ms=36` is a poll ceiling;
(4) ten internal inconsistencies in FINDINGS. Corrections to those: item 1's counts are
**113 of 355** (run 06) and **85 of 300** (run 07) by FAR column of every event [V], not
"≥48"; item 2's 05/05b identity is confirmed 200/200 targets in the same order [V].

---

## 0. The eight findings that are new today

| # | finding | evidence | status |
|---|---|---|---|
| N1 | **Beam replay: planting was observed in 20 of 955 events; both failures are among those 20.** `seen_held` is 0 for 289/300 (§16.3 run, *before* the guard existed), 352/355 (06) and 297/300 (07). It is non-zero only in the first 3–11 events after each `board_up`, and in every single-event fresh re-run. | `replay_S2_300.log`, `06_replay_S2.log`, `07_replay_S4.log`, `14_replay_405a/b/c.log`, column 6 | [V] |
| N2 | **The detection-latency figure (5 ms median, 6–8 ms max) is the JTAG poll floor.** `first_hit` starts its clock after `inject` has already slept 20 ms past the release; the hardware counter says the capture happens 33–44 ms after Start, i.e. inside that sleep. Distribution of `first_ms` is {4: 73, 5: 73, 6: 3}. | `lib.tcl:118-123,126-133`; `hw_det_us` in all night campaign logs; `S2G64/campaign.log` | [V] |
| N3 | **The watchdog A/B (§17.1, "0 recoveries") could not have shown a recovery in 9 of 16 DEAD trials**: the verdict is taken ≈1 s after injection, the watchdog timeout is 2^28 cycles = 2.68 s, and the board is reprogrammed at once. | `scrubber_ip.vhd:40`; `selfupset.tcl:49-54,62`; 9 DEAD rows with `det=1` | [V] |
| N4 | **"corrected" (no re-capture) is satisfied by a dead scrubber.** Nine self-upset rows read `detected=1, corrected=1, scanning=0`. `campaign_honest.tcl` (all of §13 and §15) has no scan-alive check and no readback, so that state is a PASS there. | `selfupset_S2G64_300.log`; `campaign_honest.tcl:35-40` | [V] |
| N5 | **Supervised self-upset re-injects every "alive" target a second time, unobserved**, and blames the outcome on the next target. Plus a 2.5 s window when the measured failure latency reaches 4.6 s. | `selfupset_sup.tcl:51` | [V] code, [I] size of effect |
| N6 | **The coverage model counts ECC-invisible upsets as corrected, and silicon already contradicts it.** 23 CERN frames with `masked_bit=0` (93 with masked bits) are aligned 4-bit nibbles whose Frame-ECC syndrome is zero — the exact `0xF000` pattern §14.1 found "not seen". The model's "S=4: 100 %" is therefore wrong by construction. | `coverage.py:95-98`; beam CSVs; §14.1 | [V] count, [I] ECC mapping across words |
| N7 | **61 % of the frames the scrubber scans can never be sampled by the campaign list** (1255 of 3251 eligible). 32 % are "not injectable" columns where the *same ICAP write path the scrubber corrects with* does not take — nobody has shown that corrections take there. | `gen_vectors.py:29-30,50`; `device_geometry_pkg.vhd`; §13.5 | [V] numbers, [I] consequence |
| N8 | **The "soak" never ran more than 7.2 minutes without a reprogram** (median 1.2–1.8 min), is the same 150 vectors recycled, and run 09 was killed by the step timeout (no summary line). ≈200 of its 1225 "misses" are the two non-landers once per pass, not a blind stretch. | `09*_soak*.log`; `soak.tcl:13,19`; `step.sh:29` | [V] |

---

## 1. Claims ledger

Every count in the "recount" column was re-derived from CSV rows today and **matches FINDINGS
unless marked ≠**. "Can it fail?" names the concrete false-pass path.

### 1.1 §13 — honest campaign, scan, freeze

| # | claim | script → log | verdict observable | can it fail? false-pass path | n, 95 % CI, recount | grade |
|---|---|---|---|---|---|---|
| 1 | 147/150 detected and corrected (§13.1) | `campaign_honest.tcl` → `campaign_honest_geomscan.log` | capture at FAR+2 ≤2.5 s; ≤1 capture in 800 ms; init/drops/wd-parity unchanged | Detection can fail. "Corrected" cannot fail if the scan dies after the first capture (N4), or on a silent mis-correction (no readback before Rev 1.14). `wdpar` is 1 bit and `initdrops` 2 bits: two fires / four drops read as "unchanged". Every PASS row has `rehits=1` — that 1 is the original capture still in the latch, so the real rule is "zero re-captures". | 147/150 = 98.0 % [94.3, 99.6] ✓. 44 of the 150 vectors sat in columns 19–24, later declared corrupting to inject. | WEAK |
| 2 | detection latency 5 ms median / 8 ms max (§13.1); 4–6 ms "everywhere" (§15, MATRIX) | same; `S*/campaign.log` | host ms from end of `inject` to first poll that sees the latch | No. See N2. Any true latency from 0 to ~20 ms reads 4–6 ms. It did discriminate 2013 ms from "fast", nothing finer. | n=148–149/run; `first_ms` ∈ {4,5,6} only | VACUOUS (valid only as "< ~25 ms") |
| 3 | pass 2.127 s → "<17 ms measured, ≈6 ms by construction" (§13.2) | `period3.tcl` → `period_geomscan.log` | re-capture on every JTAG poll | Upper bound is real; 6 ms is arithmetic, never measured. Independent bound from the hardware counter: `hw_det_us` spans 33.07–43.71 ms over ~1100 PASS rows, so release→capture ≤ 10.6 ms. | — | SOLID as a bound |
| 4 | post-thaw clean ×5, ×8, ×8 (§13.3) | `thaw_char.tcl` → `thaw_char.log` | as #1 | as #1 | 8/8 → [63, 100] | SOLID, small n |
| 5 | injector: one upset per grant 15/16; request-first 16/16 (§13.4) | `pair*.tcl` → `pair_*.log` | capture seen while held | fails visibly | 16/16 → [79, 100] | SOLID |
| 6 | N = 2…8 planted and all seen under HOLD, 8/8 (§13.4) | `multi.tcl` → `multi.log` | `collect 1500` under HOLD | fails visibly; frames in distinct columns | ✓ | SOLID |
| 7 | 40/40 on the Rev 1.10 list (§13.7) | `campaign_honest.tcl 40` → `campaign_honest_rev110_40.log` | as #1 | as #1; 12 of 40 in cols 19–24 | 40/40 → [91.2, 100] | WEAK |
| 8 | 2911 LUT / 2577 FF / 20 BRAM, 0 BUFG with TEST_MODE off (§13.7) | OOC synth → `prod_util_testmode_off.rpt` | tool report | — | ✓ read from the report | SOLID |

### 1.2 §14–15 — capacity, matrix

| # | claim | script → log | observable | can it fail? | recount | grade |
|---|---|---|---|---|---|---|
| 9 | multiplicity table: adj2/sep2/adj3 "corrected", adj4 "not seen" (§14.1) | `precheck.tcl` → `precheck_multiplicity.log` | as #1 | n = 1 per mask, no readback. adj3 raises `ECCERRORSINGLE` (flags 1,1,0): a single-bit ECC "repair" of a 3-bit error yields a 4-bit ECC-consistent frame that is never captured again — indistinguishable from "corrected" here. | 5 rows | WEAK |
| 10 | capacity positives B, C, F, E′, H "corrected" (§14.2) | `campaign_conc.tcl` → `conc_A_to_H.log` | `dirty` = capture at F+2 in the last 1.5 s of 6 s | Cannot fail if a frame never landed, or the scan stopped. The log's own columns: B 1/2, C 1/2 and 1/4, F 1/2, E′ 1/2 seen while held, and after release only the lowest minor ever shows a time; the others are `-1` (never captured). E′ ("single first, then the adj2 alone") is equally "the single never landed, case D". `freeze_held`'s return value is ignored (`campaign_conc.tcl:25`). | ✓ | WEAK |
| 11 | "A: N = 1…16 singles in distinct columns, all corrected in the first pass" | same | same | Seen while held: **3/4, 5/8, 8/12, 7/16**. Distinct columns, 2 s collect — §14.5's same-column aliasing argument does not apply (`multi.log` gets 8/8 the same way). After release 15 of 16 are `-1`. At most 7 of 16 are shown to exist. | ✓ | UNVERIFIABLE |
| 12 | capacity negatives E, G: two even-multiplicity frames in one subgroup stay dirty, 3/3 (§14.2) | same + `conc_E_G_live.log` | DIRTY | A dirty frame proves it was planted. Replicated on four matrix builds. | 3/3 → [29, 100], plus 4 builds | SOLID |
| 13 | "livelock, the algorithm channel never requests — no write, so no mis-correction" (§14.3) | `conc_E_G_live.log` | live word sampled every ~10 ms | A sampled bit cannot prove "never". `S4G64/conc.log` `adj2_S_per_col_x4cols` shows `alg_req_samples = 40` at the limit: writes do occur. | ✓ | WEAK |
| 14 | matrix campaign PASS 148/149/149/149 (§15.1) | `campaign_honest.tcl` → `S*/campaign.log` | as #1 | as #1. One list for all four (good), but it is **not** the §13 list nor the §19 list (three different 150-vector sets; 41 of these 150 in cols 19–24). | ✓ 149/150 → [96.3, 100] | WEAK |
| 15 | "S even-multiplicity frames per column, one per subgroup": S=2 holds 2, S=4 holds 4 (§15.2) | `campaign_conc_S.tcl` → `S*/conc.log` | `dirty` only | Each case run **once** per build. No "planted" column at all in this script. The k = S+1 failures are real (2 dirty, 89–94 % busy, on 2 builds each). The k ≤ S passes have no evidence that minors 5, 6, 7 ever existed. On Rev ≥ 1.13 the same script under-counts: `conc_S2_rev113.log` reports 1 dirty where Rev 1.12 reported 2, because mark-and-skip masks the captures the verdict counts. | ✓ | negatives SOLID, positives WEAK |
| 16 | "the 2·G syndrome store is the cross-group capacity" (§15.3) | same | 4 dirty on S4G64 vs 0 on S4G128 | One run each. Set includes column 20 (AXI-dynamic). The S4G64 run is the one with 40 algorithm-request samples, i.e. something other than a write-less livelock. | n = 1 vs 1 | WEAK |
| 17 | LUT/FF/BRAM/WNS per configuration (MATRIX) | `matrix.sh` → `S*/util.rpt`, `timing.rpt` | tool reports | — . These are whole-design numbers (PS wrapper, AXI interconnect, injector, scrubber), not the scrubber's cost; only the deltas between configurations are the code's. | 3289/3114/20 ✓ | SOLID |
| 18 | coverage 99.45/99.46 % (S2), 99.80/99.73 % (S4) in MATRIX; 99.80/100 %, 100/100 % in §16.3 | `coverage.py` → `coverage_by_S.csv` | model | See §4. MATRIX.md still prints the pre-§16.3 figures; FINDINGS §15.1 too. "S=4: 100 %" contradicts §14.1 (N6). Half of the beam upsets (BRAM frames) and the masked-bit question are outside the stated denominator. | CSV ✓ vs MATRIX ≠ | WRONG |

### 1.3 §16–18 — self-upset, replay, hardness ledger

| # | claim | script → log | observable | can it fail? | recount, CI | grade |
|---|---|---|---|---|---|---|
| 19 | "essential-bit self-upset: 85 % self-corrected, 6–7 % fatal" (§16.1, still in §16.5 and §17.6) | `selfupset.tcl` → `selfupset_S2G64_300.log` | capture + re-capture + `sc` moving + canary after a not-seen | Target list is not "essential" (known item 2). 105 of 300 trials are in cols 19–24, where the RMW itself hangs the PS bus (§18.6). "corrected" has no readback and passes on a dead scan (N4). A kill that shows after the 1 s verdict is charged to the next bit. No sham arm (mask-0 RMW on the same frames). | 249/293 = 85.0 % [80.4, 88.9]; fatal 19/293 = 6.5 % [3.9, 9.9] ✓ | WRONG as stated |
| 20 | "healed ~88 %, fatal ~4 %" after dropping AXI columns (§18.6) | same → `selfupset_S2G64_noAXIcols_300.log` | same | ILA build ≠ the placement the list came from (FINDINGS says so); list offset (item 2). **Control arm: 1 BLIND in 14 = 7.1 % [0.2, 33.9] — not lower than the essential arm.** The 7 % "no observable effect" class cannot exist for implemented bits (any single flip changes the frame syndrome); it is most simply 20 bits that are not real cells [I]. | 253/286 = 88.5 % [84.2, 91.9]; fatal 11/286 = 3.8 % [1.9, 6.8] ✓ | WEAK |
| 21 | "the watchdog gives no measurable protection against configuration upsets: 0 recoveries of 19" (§17.1, §17.6) | `selfupset.tcl`, wd on vs off | `wd_recover` only if `scanning` and `wd>0` | **No** for 9 of 16 DEADs (N3): judged and reprogrammed 1.7 s before the watchdog can fire. `DEAD` is tested before `wd>0` (`selfupset.tcl:54`), so a core that was reset and is still re-initialising at the 60 ms heartbeat is DEAD. Two DEAD rows carry `wd=7` and `wd=4`. `wd` itself is `(live & 0xF) − (live & 0x7)`: bit 3 is the skip flag (`selfupset.tcl:47,51`). | 7 of 16 eligible at most | VACUOUS |
| 22 | "37 of 300 targets changed verdict → fatality is stochastic per bit" (§17.1) | paired logs | per-bit verdict | Two different builds/placements against one map (acknowledged); attribution slip of one trial (#19) moves verdicts between neighbours without any stochasticity. | — | WEAK |
| 23 | mark-and-skip proven end to end (§16.2) | `markskip_proof.log` | live word `skip`, busy % | One run; state transitions are logged step by step and could have failed. | n = 1 | SOLID (existence) |
| 24 | **beam replay 299/300 corrected at S = 2** (§16.3) | `replay.tcl 2 300` → `replay_S2_300.log` | `dirty == 0 && busy < 50 && !skipped` | **Cannot fail for an event that was never planted, for a scan that stopped, or for a mis-correction** (no readback, no landing check, no scan-alive check). `seen_held` = 0 for 289 of 300 (N1). 85 of 300 events were re-targeted into cols 19–24. `freeze_held` fails silently here (no `puts`, return ignored: `replay.tcl:18,28`). | 299/300 ✓ as a count; evidence of planting in 11 | UNVERIFIABLE |
| 25 | "correction is sequential; the model was wrong on 26 events; refined rule agrees 297/300" (§16.3) | same | model vs `obs` | The rule was relaxed to match 26 "passes" from verdict #24. Only one of the 26 (`CERN_2_f4_b6_p0`) has any held observation (1 of 4 frames). Supporting case E′ is #10. Circular until re-run with landing checks. | 26 → 1 with evidence | UNVERIFIABLE |
| 26 | golden parity and TMR demonstrated by bench A/B (§17.2, §18.1) | `core_tb.vhd`, generics → `bench_*.log` | check fails with the feature off | Discriminating by construction. Bench only; not re-run by me. `sim/core_tb/results_final_run.log` (the archived "final" run) has five checks and predates both. | — | SOLID (bench) |

### 1.4 §19 — night run

| # | claim | script → log | observable | can it fail? | recount, CI | grade |
|---|---|---|---|---|---|---|
| 27 | test build 148/150, exact restore 150 (run 02) | `campaign_v2.tcl` → `02_campaign_v2.log` | #1 + frame readback before/after identical + guard not tripped | Best verdict in the project: a stale buffer fails safe (the buffer is post-XOR, `fault_Injection.vhd:152`), `rejected` is latched per Start. Residual: `exact` checks only frame F; readback is the injector's own path. Vector 93 passed "on a coin toss" (FINDINGS). | 148/150 = 98.7 % [95.3, 99.8] ✓ | SOLID |
| 28 | prod 146–147/150 and s4g64 147/150 with re-program after a failed vector | `campaign_v3.tcl` → `19*.log`, `20*.log` | same | Counts ✓. The protocol was written the same morning to turn 123 into 146; `03d` removes the two loop bits from the list after the fact. Legitimate as a diagnosis, not as an a-priori pass rate: the pre-registered number for prod is **123/150 = 82.0 % [74.9, 87.8]**. | ✓ | SOLID (post hoc) |
| 29 | "exact restore" column: 149/150 on prod runs 03/03b | `03*.log` | `framediff` empty | In 03, **26 rows have `exact=1` with `detected=0`**: 2 non-landers and 24 vectors injected while the scrubber was in the `0x401405` loop — garbage compared with garbage (or nothing landed). In `15_campaign_S4b.log` two different frames return the identical 10-word "diff". The column is self-consistency, not truth. | 26/150 [V] | WEAK |
| 30 | hardware correction latency 60 µs median / 88 max | `cor_cnt` → STATUS[31:24] | µs from capture latch to next change of the correction-done counter, 4 µs steps | Real counter, freezes between events, ~1100 rows, identical distribution on three builds. Stops on *any* change of the done counter. ≠ : §19.1's "64 / 80" for runs 20/20b; PASS rows give 60 / 88 in both. | ✓ except one cell | SOLID |
| 31 | "`0x40111B w33 b27`, `0x001308 w50 b18` are injector-side non-landers" | `landcheck.tcl` → `12_landcheck.log` | readback unchanged, 2/2 | The readback is the injector. "Bit has no memory cell" fits as well (w50 b18 is outside the 13 ECC bits of word 50) [I]. | 11/11 | UNVERIFIABLE (cause) |
| 32 | loop / freeze bits deterministic: `0x401405` 6/6, `0x400D16` 5/5 | `campaign_v2/v3`, `loop401405.tcl` | rehits, garbage readback | fails visibly | 6/6 → [54, 100] | SOLID |
| 33 | supervised fatal rate: test 5.5 % / 2.5 %, prod 11.9 %, s4g64 7.0 % | `selfupset_sup*.tcl` → `05*.log` | heartbeat 60 ms + canary 300 ms for 2.5 s | N5: each "alive" target is flipped again at `selfupset_sup.tcl:51` and left unobserved; 47 of 54 fatal trials follow an "alive" one. Window 2.5 s vs alarms measured up to 4.6 s. Seven canary injections per trial are an unmodelled second stressor. No sham trials (the header promises a false-alarm count; none is computed). **n = 200, not 201** (the summary prints the loop index after the break). 05 vs 05b, same 200 targets: fatal at 11 and 5 indices, 4 in common. 05c/05d each contain JTAG hard recoveries inside trials (one "BLIND" alarm at 10 712 ms). | 11/200 [2.8, 9.6]; 5/200 [0.8, 5.7]; 24/200 = 12.0 % [7.8, 17.3]; 14/200 [3.9, 11.5] | WEAK |
| 34 | "DEAD alarms in 66 ms, BLIND in 1.2 s" | same | host ms at the failing check | 65–66 ms is the first heartbeat call: it equally reads "already dead before this injection". All alarm times sit on the loop grid (65, 450, 1215, 1602, 1988, 2370 ms) and are spread over the whole window, not bunched after the hit. | [V] | VACUOUS as fault latency |
| 35 | recovery 4.3 s median, 4.36 max | `recover` = `board_up` + canary | host ms | It times `fpga` over JTAG, `ps7_init`, and fixed sleeps (`after 60`, `after 1500`). Range 4288–4363 ms in every run: a script constant. Says nothing about a PS/PCAP recovery. | ✓ | VACUOUS as a system figure |
| 36 | "no failed recovery in 303 directed trials" | `sup_known.tcl` → `*sup_known*.log` | `recover_ms ≥ 0` | fails visibly | 0/330 by recount (303 + 27 on nine other bits) → failure ≤ 1.1 % | SOLID |
| 37 | directed rates: prod col-42/43 bits 67–71 % BLIND, test v93 53 %, s4g64 `0x001508` 17 % | same | 4 s supervise, fresh board per trial, `canary_before` | Cleanest self-upset design in the repo (fresh board, pre-check: 0 of 330 pre-checks failed). But "alive" is censored at 4 s: `0x001508` alarms have median 3340 ms, max 4469; prod bits alarm as late as 4566. True rates are ≥ the printed ones. | 42/63 [53.7, 78.0]; 45/63 [58.7, 82.1]; 36/68 [40.4, 65.2]; 11/63 [9.1, 29.1] ✓ | WEAK (lower bounds) |
| 38 | replay 06: 354/355; 07: 300/300 | `replay.tcl` → `06*.log`, `07*.log` | as #24 | As #24, plus the guard: 113 of 355 and 85 of 300 events refused outright. `seen_held` = 0 in 352 and 297. Events 07 are byte-identical to the §16.3 events (same retargeting for S = 2 and S = 4: 655/655 equal), so 07 is not an independent sample. `wd_delta = 3` on `CERN_405` is three real watchdog fires, not a "one-off" label. | plantable: 241/242, 215/215 — with planting observed in 3 + 3 | VACUOUS |
| 39 | soak counts (15280 / 1225 / 46 …) | `soak.tcl` → `09*.log` | detection only | Counts ✓ from the last CSV row. No correction check per injection. | ✓ | SOLID (counts) |
| 40 | "no other vector ever raised the canary in 4 h 39 min of soak" as endurance evidence | same | canary every 40 | N8. Longest stretch without a reprogram: 7.2 / 7.0 / 2.3 / 2.0 min. Same 150 bits, 102 times. | [V] | VACUOUS as endurance |
| 41 | "4 h 39 min"; "misses are entirely the blind stretch" | text | — | 119+60+60+60 = 299 min = 4 h 59. In 09, 185 misses fall in 180 windows that have no alarm: vectors 37 and 115 (the non-landers), once per pass. | [V] | WRONG |
| 42 | cern0 ILA hunt: 0 captures in 50 | `hunt13.sh` | trigger | known: never planted, 7 probes missing | — | VACUOUS |

**Distribution (42 rows): SOLID 15 · WEAK 13 · VACUOUS 7 · UNVERIFIABLE 4 · WRONG 3.**
Of the fifteen SOLID rows, eight are small-n existence results, tool reports or bench A/Bs.
The quantitative headlines of the thesis chapter — latency, capacity positives, replay,
coverage, self-upset rates, watchdog verdict, soak — are all in the other four grades.

---

## 2. Vector-set validity

**How the 150 are chosen** (`gen_vectors.py`) [V]: fixed seed 20260903; uniform over half,
then over an allowed column, then minor in `[0, n−3]`, word 0–100, bit 0–31; single-bit
only. Regenerating today reproduces the checked-in `campaign_vectors_reachable.tcl`
byte for byte. Good. What follows is what that sample can and cannot speak for.

**Fraction of the device covered** (geometry from `device_geometry_pkg.vhd`: 3251 type-0
frames, 1317 top + 1934 bottom) [V]:

| population | frames | share |
|---|---|---|
| scanned by the scrubber | 3251 | 100 % |
| "never injectable": bottom cols 0–17, cols 28–33 both halves | 1049 | 32.3 % |
| excluded by choice: cols 19–24 (AXI SRL), bottom cols 43–55 ("soft spot"), last two minors of every column | 947 | 29.1 % |
| **eligible for the night list** | **1255** | **38.6 %** |
| eligible for the matrix-era list (cols 19–24 still in) | 1647 | 50.7 % |
| distinct frames actually hit by the 150 | 145 | 4.5 % |

In bits: 150 of 4.06 M eligible (3.7 × 10⁻⁵), of 10.5 M scanned (1.4 × 10⁻⁵). A 148/150
result bounds the miss rate below 4.7 % **for the eligible 38.6 %** and says nothing about
the rest. BRAM-content frames (block type 1) are neither scanned nor injectable; 48 % of
the CERN upset rows are in them.

Holes, in order of weight:

1. **The 32 % "not injectable" region is an untested region of the scrubber, not just of the
   harness** [I]. §13.5: there "the injector's write does not take". The injector and the
   scrubber's corrector share the ICAP controller and the frame-write sequence. No experiment
   shows a correction write taking in bottom columns 0–17 or in 28–33. If writes do not take
   there, a real upset there is detected every pass and never repaired. Nobody has even run
   the Rev 1.14 `readframe` landing test on one frame in those columns.
2. **Column boundaries are excluded by construction.** `MARGIN = 2` (and `need = max+3` in
   `gen_replay.py:43`) keeps every vector off the last two minors, because the capture FAR is
   F+2 and crosses the column. Those are the frames where this project's historical defects
   lived (2026-08-28/29: "column-last", first-episode). 39 eligible column-halves × 2 = 78 frames (188 device-wide, 94 groups).
3. **Bottom columns 43–55 were dropped for an unexplained injectability "soft spot"**
   (`gen_vectors.py:14`, 1 of 4 sweeps). In the prod build the scrubber itself sits in bottom
   19–51. (`COLS_BOT_ONLY` is in fact the top-only set — bit 22 = 0 — a naming slip.)
4. **Three different lists carry the name "the 150"**: §13 (44 vectors in cols 19–24, flat
   minor cap), §15 (41 in cols 19–24, per-column table), §19 (none in 19–24). Pass counts
   across sections are not on the same vectors. The list was regenerated each time failures
   were explained (minor cap, AXI columns), so every denominator is post-selected. There is no
   held-out list and no second seed.
5. **Word 50 is sampled once** (`0x001308 w50 b18`) and that one never lands. The ECC word
   itself, the HCLK row and the 13 check bits have zero passing campaign vectors; §16.4's
   word-50 checks are a separate hand run.
6. **Single-bit only.** Multi-bit-in-frame behaviour rests on §14.1 (n = 1 per mask), the
   capacity cases (two masks: `0x18`, `0x8`) and the replay (#24). 2-bit non-adjacent in
   different words, 3-bit, and the ECC-invisible nibble are untested with readback.
7. **Masked / dynamic bits**: no vector is classified against the `.msk`; a flip in an
   LUT-RAM/SRL cell is rewritten by the design itself.
8. 2 of 150 picks (1.3 % [0.2, 4.7]) do not land. Extrapolated, ~50 k of the eligible bits
   behave this way; the cause is unknown (#31).

## 3. Injection-mechanism validity

What the injector is: read frame through the ICAP → XOR one word → write the frame back,
as an arbiter client, with the scan stopped while it holds the port (`fault_Injection.vhd`,
`lib.tcl:118-123`). The host holds the request ≈33 ms per injection (N2).

| real-SEU scenario | can the harness stage it? |
|---|---|
| upset in a quiescent frame between scan passes | yes — the only case tested |
| upset while that frame is being read, or while the corrector is writing | no: the port is exclusive; the upset always appears with the scrubber parked at an arbitration point. The per-bit "stochastic" self-upset outcomes are sampled at one phase only |
| upset during a correction of another frame in the same group | only through HOLD/freeze, which changes the state machine it is testing (§16.4: `CERN_0` passes or fails depending on whether readbacks are interleaved in the planting) |
| MBU across adjacent frames from one particle | approximated by sequential single plants, tens of ms apart, under HOLD |
| upset in the ICAP primitive, arbiter state, flip-flops, BRAM contents | no (bench hooks only; block-1 writes do not take) |
| upset in masked/dynamic cells | no; and the RMW itself restores a stale snapshot of every LUT-RAM/SRL cell in the frame (§18.6). That was fixed for the AXI FIFO columns only. Any scrubber frame holding distributed RAM or an SRL has the same exposure; there is no sham arm to measure it |
| accumulation over hours | no (N8) |
| temperature / voltage / second device | no; one board (JTAG serial ending `…81AFCA`) |

**Is "exact restore" independent truth? No** [V]. `readframe` is a mask-0 run of the same
injector through the same arbiter, controller and ICAP; it also *writes the frame back*.
Demonstrated failure of independence: rows with `exact=1` on a blind or looping scrubber
(#29), an identical "diff" returned for two different frames, and §18.6's own stale-snapshot
finding. It also inspects one frame: a wrong write to a neighbour in the group is invisible.

**Is there any independent golden comparison? No** [V, by search of `vivado/` and the logs].
Nothing reads the device back through JTAG or PCAP and compares it to the bitstream under
the `.msk`. No campaign ends with a whole-device verify, so damage outside the target frame
accumulates unseen from vector to vector (the campaigns re-use one configuration for 150
vectors; only `campaign_v3` reprograms, and only after a failure).

**Negative controls**: none in `campaign_honest/v2/v3` (no mask-0 sham vector, no
must-fail vector), none in `replay.tcl`, none in `selfupset_sup.tcl`, 7 and 14 control
trials in `selfupset.tcl` (and those from a mis-aligned list). `sup_known.tcl` has the only
pre-trial check in the repo (`canary_before`).

## 4. Coverage model (`coverage.py`) against silicon

Recomputed today from `/home/jvra/Unipi/fpgaCern/temp/{CERN2018,GSI2019}/*_UPSETS.csv` with
the csv module (the system Python has no pandas, so `coverage.py` and `gen_replay.py` do not
run as checked in) [V]. Frame totals match the model's: 32 691 and 7 101.

**Assumptions the model makes, and their standing**

| assumption | standing |
|---|---|
| any single-bit frame is corrected, any number per column | silicon: yes for what was seen planted; no limit from the 2·G syndrome store is modelled (§15.3 says there is one) |
| a multi-bit frame is corrected if it is the only multi-bit frame in its subgroup ("sequential rule") | fitted to verdict #24; evidence #25 |
| every multi-bit frame is *detected* | **false**: an even pattern whose position codes XOR to zero has zero syndrome. §14.1 saw exactly that (`0xF000`, "not seen"). CERN has 23 such frames among unmasked bits — all aligned nibbles in one word, e.g. w22 b24–27 — and 93 counting masked bits; GSI has 2. The model books all of them as corrected. The single-word cases are exact; cross-word cases rely on the published 7-series position mapping [I]. |
| odd multiplicity ≥ 3 is corrected by the parity, not mis-located by the ECC | 198 CERN frames, 2 GSI. The `ecc` row calls them mis-corrected; the `both` row calls them corrected. Silicon evidence: one adj3 trial without readback (#9) |
| the group is (capture, half, row, column) | the capture interval is 40.8 s (CERN) and 13.1 s (GSI) median, against a pass under 17 ms: coincidence between *frames* is over-stated by three orders of magnitude (stated in FINDINGS); multi-bit within a frame is not affected |
| all CLB-type rows are upsets to correct | **38.6 % of CERN CLB rows have `masked_bit = 1`** (18 064 of 46 812; 5 138 frames consist only of masked bits); GSI 18.9 %. `load()` does not filter them and FINDINGS §4 does not mention them. Whether dynamic cells belong in the denominator must be decided and stated; both figures should be printed |
| the data describe this part | **they do not**. CERN has row addresses 0–1 and columns up to 63+, GSI rows 0–5; 46 of 124 (CERN) and 108 of 192 (GSI) (half, column) groups do not fit the xc7z010 table (missing column, or minors beyond this part's count). It is a model of the *code* on another 7-series device's upset map. That is a legitimate thing to report, under that name |

**Was the re-targeting onto this part valid?** For the code's algebra, yes: Frame ECC and
vertical parity are linear, so the column a pattern sits in does not matter, and minors,
words and bits are preserved (`gen_replay.py:76-83`). Three caveats [V]: 72.5 % (CERN) and
79.5 % (GSI) of upset bits are in columns not injectable here, so almost every event is
moved; the choice `need = max(minor)+3` funnels every high-minor event into top column 55
(31 of the first 300 events), the 43-minor I/O column; and 28 % of events were moved into
columns 19–24.

**What the replay confirmed once unobserved events are removed** [V]: 20 events have any
held observation (11 + 3 + 3 + three single-event re-runs). 18 were "corrected", 2 failed
(`CERN_0`, `CERN_405`), both predicted correctable. Two of the 18 were predicted
uncorrectable (`CERN_2_f4_b6_p0`, `CERN_404_f4_b5_p0`), each with one of four frames seen.
So on the evidenced subset the model erred twice in the *optimistic* direction
(2/20 = 10 % [1.2, 31.7]) and its claimed conservatism rests on two partly observed events.
"The model stays conservative" (§19.3) is not supported. Probability that both failures fall
among those 20 by chance if all 955 events were equally exercised: C(20,2)/C(955,2) = 4 × 10⁻⁴.

## 5. Process holes

1. **Not reproducible from a clean clone** [V]. `.bit` files are archived for the matrix and
   night builds; the `.ll`, `.ebd`, `.msk` and routed `.dcp` are not (`*.runs/` is ignored,
   `map_build.sh` writes to `/tmp/map_<name>/`, which no longer exists). The Rev 1.13
   self-upset runs name no bitstream: `bitstream/scrubber_injection_wrapper.bit` is
   overwritten by every build and by `step.sh:27`. Beam data and the loader live outside the
   repo (`gen_replay.py:17,49`). Paths and the Vivado 2025.2 location are absolute.
2. **No log records what it ran on.** No bitstream hash, git revision or script revision in
   any log header. Configurations are produced by `sed -i` on tracked RTL (`matrix.sh:36-37`,
   `map_build.sh:13-16`) with a restore trap and the XDC backup in `/tmp`.
3. **Silent mid-run reprogramming.** `lib.tcl:53-66` reconnects, resets and reprograms on any
   JTAG error and carries on; rows around it are not marked. Present in 09 (2), 09c (1),
   05c (2), 05d (1) and the Rev 1.13 self-upset log (10 JTAG lines).
4. **Protocol changed while the data came in.** `campaign_v3`, the `noself` list,
   `sup_known`, the 2.5 → 4 s window and the 20 → 60 trial extensions were all written or
   chosen from the night's own results by an unattended agent (`GUIDE_NOTES.md`). Fine for
   diagnosis; the resulting pass rates are post hoc and should be labelled so.
5. **n = 1** board, one placement per configuration, room temperature, nominal voltage,
   one seed. Every "hot spot" and every per-bit rate is a property of one placement.
6. **Run 09 was killed** by `timeout 7200` (`step.sh:29`) with the soak set to 120 min; its
   numbers come from the last CSV row. Run 09c ended with `init=0 scan=0` uncaught.
7. Working tree is dirty today (`syndrome_handler.vhd`, `scrubber_ip.vhd`, wrapper `.dcp`
   modified, uncommitted): commit before the next bitstream or the re-runs inherit hole 2.
8. Only remote is a bare repository on a local disk.
9. `MATRIX.md` is generated (`matrix_report.py`) and still prints the pre-§16.3 coverage.

---

## 6. Top 10 holes, ranked by impact on thesis claims × likelihood

| rank | hole | claims hit | cheapest closing step | board time |
|---|---|---|---|---|
| 1 | Replay has no evidence of planting for 935 of 955 events; guard refuses 28–32 % outright; verdict passes on nothing/dead/mis-corrected (N1, #24, #38) | 299/300, 354/355, 300/300, sequential rule, 99.80 %/100 % | `replay.tcl`: after each plant `readframe` and require the diff = the mask; abort the event on a failed hand-off or `rej≠0`; log the `seen` list and each frame's last-capture time; after the watch, `readframe` every frame and require the pre-plant content; add scan-alive. First a 30-event probe to learn why `seen_held` dies after ~10 events. Then 300 events × S=2 and S=4, plantable columns only | 10 min probe + ~1.5 h per S |
| 2 | 32 % of scanned frames are "not injectable" through the write path the corrector also uses; nobody checked that corrections take there (N7) | every "detected and corrected" statement about the device as a whole | Landing test with `readframe` on 30 frames in bottom 0–17 and 28–33, plus one JTAG readback of a frame after a plain injection there. If writes do not take: it is a scrubber limitation and must be stated; if they do: the "not injectable" map is a capture-attribution artifact and the list can be widened | 30 min |
| 3 | No independent golden comparison anywhere; "exact" is the injector reading itself, one frame (§3, #29) | exact-restore column, absence of silent mis-correction | End every campaign with the scrubber disabled and a JTAG readback-verify of the whole device against the `.bit` under the `.msk`; log the mismatch count | 15 min to prove out, +2 min per run |
| 4 | Capacity positives and "N = 16" have no landing evidence; one run per case; verdict blinded by mark-and-skip on Rev ≥ 1.13 (#10, #11, #15, #16) | "S frames per column", "16 simultaneous upsets", "2·G store" | Same landing/readback wrapper as rank 1 in `campaign_conc_S.tcl`; add `skip` to the verdict; 3 repeats per case; S2G64 and S4G64 | ~1 h |
| 5 | Self-upset rates: wrong list, no sham arm, double exposure, short window, "corrected" passes on a dead scan (N4, N5, #19, #20, #33) | 85 %/88 % healed, 4–12 % fatal, per-build comparison, "stochastic per bit" | Corrected `.ebd` list per build; three arms of 300 (essential, non-essential, mask-0 sham on the same frames); fresh board per trial as in `sup_known.tcl`; delete the re-injection at `selfupset_sup.tcl:51`; window ≥ 6 s; readback of the target frame | ~2.5 h per build |
| 6 | Watchdog verdict taken before the watchdog can fire (N3, #21) | §17.1, §17.6 and §18.5 ledger rows "config hits: no" | Re-run the 19 fatal bits ×5 with the DEAD verdict delayed to 6 s, or a test build with `wd_timeout_cycles = 2^24`; test `wd>0` before `scanning`; mask `wd` with 0x7 | 20 min (+5 min build) |
| 7 | Latency is a poll floor (N2, #2) | "5 ms median, 6 ms max", MATRIX latency column | Zero board time: report "within one pass; pass < 17 ms; ≤ 10.6 ms from the hardware-counter spread". For a real figure: drop the request as soon as `Busy` falls and read `det_cnt`, or timestamp injector-done in RTL | 0, or 12 min for 150 vectors |
| 8 | Coverage model books undetectable and unverified classes as corrected, includes masked bits silently, and is for another device (N6, §4) | 99.45–100 % | Offline: print results with and without `masked_bit`, add an "ECC-invisible" and an "odd ≥ 3" row, name the device. Silicon: aligned-nibble and adj3 masks on 10 frames each with readback | 0 + 10 min |
| 9 | Campaign list speaks for 38.6 % of frames, never touches column ends, word 50 once, one seed, three lists called "the 150" (§2) | 147–149/150 as a device-level rate | New seed; stratify (≥ 30 vectors in word 50, last two minors attributed by readback instead of FAR+2, bottom 43–55); 600 vectors with the v2 verdict + scan-alive + 10 % sham vectors | ~45 min per build |
| 10 | "Soak" and "supervisor" are not what the words say (N8, #34–35, #40) | 4 h 39 min soak, 66 ms / 1.2 s alarm, 4.3 s recovery, "caught and recovered" | Reword now. If an endurance figure is wanted: overnight plain run on the test build, fresh random bits each pass, known self-upset bits excluded, no reprogram, readback-verify every 30 min | 8 h unattended |

Zero-board fixes worth doing first (an afternoon): log header with `sha256(bit)`, git
revision and script revision; archive `.ll/.ebd/.msk/.dcp` per build next to the `.bit`;
make every `freeze_held` failure fatal to the trial; replace `incr i; if {$i > $N} break`
summaries with a real count; regenerate `MATRIX.md`.

## 7. Withdraw or re-word now, pending re-runs

**Withdraw**

* "299 / 300 real beam events corrected on silicon" (§16.3, §16.5) and "354/355", "300/300"
  (§19.3). Supported statement: *planting was observed in 20 events; 18 were corrected and
  2 were not.*
* "The model had predicted 274 … correction is sequential … 297/300 agreement", and the
  coverage table that follows from it (99.80 % / 100 %; S = 4: 100 %). Fall back to the
  pre-replay rule (99.45/99.46 %, 99.80/99.73 %), labelled as a model on another device's
  data, with the ECC-invisible class named.
* "The model stays conservative" (§19.3).
* "The watchdog gives no measurable protection against configuration upsets in the
  scrubber's own fabric" (§17.1) and the matching ledger cells. Not tested.
* "A: N = 1 … 16 … all corrected within the first pass, every N" (§14.2). Shown: N = 1; at
  most 7 of 16 seen planted.
* "The DEAD class already alarms in 66 ms" (§19.6) and the alarm-latency columns as
  properties of the design.
* "85 % / 6–7 %" and "~88 % / ~4 %" *as essential-bit rates* (§16.1, §16.5, §17.6, §18.6).

**Re-word**

* "detection latency 5 ms median / 6 ms max" → "detected within one scan pass; pass under
  17 ms (poll-bound)".
* "147/150 (148, 149) detected and corrected" in §13 and §15 → "detected, and not
  re-captured in 0.8 s; correction not read back", and say which of the three lists.
* "S even-multiplicity frames per column" → "the (S+1)-th fails (shown on four builds); up to
  S pass a verdict that has no landing check".
* "no write is ever issued, so there is no mis-correction" (§14.3) → "no algorithm request in
  the sampled live word".
* "exact restore 149/150" on prod v2 → quote it for detected rows only (123).
* "prod scores 146–147/150" → add "with re-programming after each failure; 123/150 without".
* "two injector-side non-landers" → "two bits that do not change on write; cause not known".
* "201 trials each … 402 trials" → 200 and 400. "4 h 39 min" → 4 h 59 min. s4g64 v3
  correction latency "64 / 80" → 60 / 88.
* "soak" → "supervisor exercise on the recycled 150-vector list; longest stretch without a
  reprogram 7.2 min". "Misses are entirely the blind stretch" → "except the two
  non-landers, once per pass".
* "Every self-upset mode found tonight is caught by the supervisor layer and recovered" →
  "…by a host-side TCL monitor over JTAG; a PS-side supervisor and its recovery time are
  not implemented or measured".
* LUT/FF/BRAM in MATRIX → "whole test design"; the scrubber alone is the OOC figure.
* Coverage percentages → state: CLB-type frames only (48 % of CERN rows are BRAM), masked
  bits included (39 % of CLB rows), different device.

## 8. Re-run plan

| step | what | board |
|---|---|---|
| 0 | zero-board fixes above; offline coverage re-print; commit the tree | 0 |
| 1 | not-injectable landing test (rank 2) + JTAG readback-verify proof (rank 3) | 45 min |
| 2 | replay probe, 30 events with full logging (rank 1) | 10 min |
| 3 | watchdog re-test (rank 6); nibble/adj3 with readback (rank 8) | 35 min |
| 4 | capacity with landing checks, S2G64 + S4G64, ×3 (rank 4) | 1 h |
| 5 | replay 300 × S=2 and S=4 with landing checks (rank 1) | 3 h |
| 6 | 600-vector stratified campaign, test + prod + s4g64 (rank 9) | 2.3 h |
| 7 | self-upset, three arms, prod build first (rank 5) | 2.5 h (7.5 h for three builds) |
| 8 | optional overnight endurance (rank 10) | 8 h unattended |

Critical path, steps 1–5: **≈ 5.5 h of board time**. Everything through step 7 on one
build: **≈ 10.5 h**; with all three builds in step 7: ≈ 15.5 h. Steps 1 and 2 come first
because their outcome changes the design of 4, 5 and 6.
