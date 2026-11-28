# SEM 4.1 head-to-head on the Zybo Z7-10 — board run 2026-11-27

Builds: `builds/SEM_ER_sem-ip-20261127/SEM_ER.bit` (enhanced repair, sha 0240932f…) and `builds/SEM_R_sem-ip-20261127/SEM_R.bit`
(repair, sha 2691b725…). Plan: `../../PLAN.md`. Lock `/tmp/board.lock` = `sem_h2h_agent` for the whole run.
Each step: **criterion written BEFORE the step**, result after. Intervals = Clopper–Pearson 95 %.

## F1a — SEM_ER smoke test (log `F1a_ER.log`)
**Criterion (before):** ID = 0x5E4A0001; SEM initialises by itself (monitor banner + `INIT OK`, status observation);
Enter-Idle (0xE000000000) drops observation, Enter-Observation (0xA000000000) restores it. If SEM does not
initialise: STOP. If idle/observe do not move STATUS: fix the codes from PG036 before anything else.

**Result:** PASS. ID 0x5E4A0001; monitor `X7_SEM_V4_1 / SC 01 / FS 0B / ICAP OK / RDBK OK / INIT OK / SC 02 / O>`;
idle → `I / SC 00 / I>` (obs=0), observe → `O / SC 02 / O>` (obs=1). Monitor status command in idle: `MF 00000F9C`.
The idle/observe codes were right.

Harness defects found here (RTL not rebuilt — that would change the bit sha / lists; worked around in software):
- `sem_axi_harness.vhd` swaps two edge detectors: 0x18 "T_OBS" stamps the last **rising status_injection**; 0x34
  "N_INJ_DONE" counts **falling status_observation**. Consequences: (a) `sem_inject` now confirms completion from
  SEM's own monitor echo (`N <addr> / SC 10 / SC 00 / I>`), (b) latencies are referenced to T_CMD (0x14 = cycle of the
  Enter-Observation strobe, issued right after the plant): detection = T_CORR_R − T_CMD, correction = T_CORR_F − T_CMD.
  Initialisation time is not measurable (no stamp of the initial observation edge).

## Injection-command fix (F1b try 1 → try 2)
`sem_lib.tcl`'s physical-address layout was wrong. On silicon, SEM 4.1 decoded `C0…` with the frame fields below
bit 29 as the **linear frame address** form `1100 0000000 LFA[16:0] WORD[6:0] BIT[4:0]` (try 1: echoed `N C000D23A96`,
reported `LA 00000D23  PA 0040148D`, i.e. it flipped linear frame 0xD23); words with bit 34 set (half=1) were echoed
but injected nothing. Fix (`SEM_ADDRMODE=linear`, default): LFA = index of the frame in the FDRI frame order
**including the 2 pad frames per row** (z7geom.far_sequence), which reproduces SEM's own PA↔LA pairs
(0x40148D↔0xD23, 0x401614↔0xD8E). The docs.amd.com PG036 command table does not render, so the physical form was not
used further. SEM's report format (verified): `SC 04 / SED OK / PA <FAR> / LA <lfa> / WD xx BT xx / COR / WD xx BT xx … / END / FC xx / SC 08 / FC xx / SC 02`
(WD/BT hex). `mon_claims` now collects every WD/BT between COR and END.

## F0 — baseline readback (log `F0_baseline.log`)
**Criterion (before):** whole-device JTAG readback of the freshly programmed SEM_ER, SEM held in Idle, must be clean
under SEM_ER.msk (rb_compare rc=0).

**Result:** rc=0, 0 differing bits. **Finding:** SEM 4.1 does **not survive `readback_hw_device`**: afterwards it sits in
status_initialization (heartbeat toggling, monitor silent, deaf to Idle/Observe, a TAP reset does not help) until the
device is reprogrammed. Opening the hw target without reading back (`diag_openonly.log`) leaves it alive. So every JTAG
adjudication ends a SEM session; the harness was changed accordingly: `sem_drive.sh` reprograms after every readback,
and `sem_rb.sh event` = program + plant in Idle → held readback (landing) → **reprogram + re-plant the same bits +
Observation until SEM is done** (`SEM_PREP_OBSERVE=1`, SEM's own status/latency/claims logged as `POSTOBS`) → Idle →
readback (correction).

## F1b — calibration (logs `F1b_calib_try1.log` = wrong layout, `F1b_calib_try2.log`, `F1_ev{1,2,3}.log`)
**Criterion (before):** 8 single bits (word/bit/half varied) planted in Idle with SEM's injection port; SEM's own
correction report must name exactly (FAR, word, bit) for 8/8 → `harness/calib_ok.txt`; then 3 of them as JTAG events:
held readback shows exactly the planted bit (landing rc=0) and, after SEM's correction, the readback is clean (rc=0).

**Result:** try 1 (physical layout) 0/8 → layout fixed (above). Try 2 **8/8** (`calib_ok.txt`: sha 0240932f…,
addrmode=linear). JTAG events 0x000D23 w84 b22, 0x401191 w84 b20, 0x40150D w98 b5: **landing rc=0 and correction
rc=0 for 3/3**, ADJ residual 0, wrong 0.

## F0 — 10-min idle soak + readback (logs `F0_idle600.log`, `F0_rb_after_idle.log`)
**Criterion (before):** SEM_ER in Observation for 600 s with nothing injected: N_CORR = N_UNC = 0, observation held,
heartbeat alive, no monitor output; readback afterwards clean (rc=0). (Else SEM sees the dynamic SRL/LUTRAM frames —
RISKS R3.)

**Result:** PASS — 60 samples, 0 corrections, 0 uncorrectable, monitor silent; readback rc=0 (0 bits).
(An earlier aborted attempt in `void/` started with a bit left planted by a crashed probe — not counted.)

## F1c — latency reference check (logs `F1c_scan.log`, `F1c_scan2.log`)
**Criterion (before):** if SEM's scan resumes at the last-injected frame, (plant F, then flip+unflip F+1) must give a
detection ≈ one full scan, (… F−1) ≈ one frame.

**Result:** falsified — detection is **5.3–5.6 µs after Enter-Observation in every case** (self/behind/ahead, 3 frames),
and with two frames planted in either order SEM always reports the lower linear address first. So with SEM's own
injection port the error is already flagged when Observation starts: the measured "detection" is **not** a scan-time
latency (SEM's true detection latency for an upset arriving at a random time is bounded by its device scan, not
measured here; the host can only bound it: plant→observe ≥ 13 ms in these trials and the error was always found
immediately). The **correction duration is clean**: correction-done − detection = **603.7 µs ± 0.5 µs** per frame
(SEM's correction state + its classification state `SC 08`), every trial.

## Campaign criteria (written before the campaign results were looked at; = PLAN §8 P1–P5)
Adjudication: a row/event counts as corrected only if SEM's verdict is CORRECTED **and** the JTAG readback that
followed it (block of ≤ 25 rows, the stop-row readback, or a per-row bisect) is clean under the SEM build's .msk.
Landing: SEM's own report must list every planted bit (claims ⊇ planted) — for corrected rows that is SEM's readback
of the frame; for UNCORRECTABLE rows the JTAG readback shows the residue. Capacity events are adjudicated per event
with a held readback (landing) and a correction readback.
- **F2 list B** (same 204 rows as the scrubber's S1, `SEM_ER_campaign_vectors_r119d_testB.tcl`; 1 row in a SEM-self
  frame dropped): every planted single bit corrected (P1: any MISSED/UNC on a planted single bit → setup suspect, stop);
  sham/ctrl 0 corrections (P5); wrong writes 0 (P4). `neg_refuse` (dynamic columns) and `neg_masked` reported separately.
- **F3 last-column set** (7 events × 10 = 70, `lists/src_lastcol_x10.tcl`): pre-registered prediction C for all 70.
- **F4 capacity A–H ×3**: SEM_ER prediction (sem_lists.py rule: ≤1 bit per frame, or 2 adjacent bits in a frame for
  ER) = C for 12/12; SEM_R = C 6 / U 6. Each mismatch is a P2 falsification of the coverage model's SEM rule.
- **F5 replay 300**: prediction SEM_ER per list (`PRED`), P2 ≥ 3 % mismatches → modelled "SEM-style 99.19 %" withdrawn.
  P3: the 2-D scrubber's corrected set must strictly contain SEM_ER's on multi-bit-per-frame events; any event SEM_ER
  corrects and the scrubber does not is a counter-example.
- **F6 SEM_R**: F1 calibration again (calib_ok is per bit sha), then the same lists; same criteria with SEM_R predictions.
STOP rule: board not recoverable, or a bit still flipped after a reprogram.

## F2 — SEM_ER, stratified list B (rows `rows_ER_LB.csv`, adjudication `adj_ER_LB.csv`, `drive_ER_LB.log`)
**Result:** PASS (P1, P4, P5).

| kind | SEM_ER (CORRECTED + clean JTAG) | scrubber r119d_test S1 (same rows) |
|---|---|---|
| single | 101/101 [0.964, 1.000] (1 row of list B lies in a SEM-harness frame: skipped) | 102/102 |
| colend | 30/30 [0.884, 1.000] | 30/30 |
| w50ecc | 30/30 [0.884, 1.000] | 30/30 |
| w50hclk | 10/10 [0.692, 1.000] | 10/10 |
| **all planted** | **171/171 [0.979, 1.000]** | **172/172 [0.979, 1.000]** |
| neg_refuse (dynamic cols 19–24) | 4/4 CORRECTED (SEM has no guard; corrected, readback clean) | REFUSED 4 (guard) |
| neg_masked | MISSED 4 (SEM ignores bits under the mask; readback clean under .msk) | NOTLANDED 4 |
| sham / ctrl | 16 + 8, 0 false corrections | 0 |

Landing by SEM's own report: 171/171 (+4 neg_refuse). JTAG: 8 block readbacks + 4 stop-row readbacks, all rc=0;
wrong (unplanted) bits 0. UNCORRECTABLE 0, HUNG 0. Latency (µs from Enter-Observation): detection median 5.5 (artefact,
F1c), correction done median 609.2 / p95 609.8 / max 609.9; correction duration 603.8 median.
Scrubber (same rows): detection (release→capture) median 1808 µs, correction 56 µs median / 76 max.

## F3 — SEM_ER, last-column set 7 × 10 (`rows_ER_LC.csv`, `adj_ER_LC.csv`)
**Result:** **70/70 [0.949, 1.000]**, all predicted C (agreement 70/70), landing by claims 70/70, 3 block readbacks
rc=0, 0 wrong bits. Scrubber on the same 7 events: 70/70 (record), 35/35 on r119d_s4g64 (2026-11-27 follow-up).

## F4 — SEM_ER, capacity cases A–H ×3 (per event: held readback = landing, re-plant, SEM corrects, readback; `ER_LK_rep*_*.log`, table `LK_ER_table.md`)
**Result:** **36/36 event runs corrected [0.903, 1.000]**, landing 36/36 (held readback = exactly the planted words),
0 residual, 0 wrong bits, UNCORRECTABLE 0. Pre-registered SEM_ER prediction (C for all 12) matched 12/12 (P2 holds).

| event | shape | SEM_ER (3 reps) | SEM first-correction-done (µs) | scrubber r119d S2 (3 reps) |
|---|---|---|---|---|
| capA8_p1 / capA16_p1 | 8 / 16 frames, 1 bit each | C C C / C C C | 609 | C C C / C C C |
| capB, capC2, capC4 | 2–4 frames, 1 bit each | C C C each | 609 | C C C each |
| capD_p1 | 1 frame, 2 adjacent bits | C C C | 5 950 | C C C |
| capF_p1 | 2 frames × 2 adjacent bits | C C C | 17 409 | C C C |
| capEprime_p1 | 2 adj. + 1 | C C C | 14 386 | C C C |
| capH_p1 | 8 frames × 2 adjacent bits | C C C | 9 083 | C C C |
| **capE_p0** | 2 frames × 2 adj. (beyond the 2-D code's capacity) | **C C C** | 2 728 | **FAILED ×3 (declared)** |
| **capG_p0** | 4 frames × 2 adj. (beyond capacity) | **C C C** | 8 899 | **FAILED ×3 (declared)** |
| cern0shape_p1 | 4 frames, 1 bit each | C C C | 609 | (not in S2) |

**P3 counter-examples:** SEM_ER corrects capE_p0 and capG_p0, which the scrubber fails by design (declared). Reason:
enhanced repair corrects a 2-bit *adjacent* error inside one frame by itself (per frame), so it is not limited by how
many such frames share a column; the scrubber's 2-D code runs out of capacity on these shapes. The price is time:
an adjacent double costs SEM_ER 2.7–17.4 ms (deterministic per position, identical over the 3 reps) instead of 0.6 ms.

## F5 — SEM_ER, CERN-2018 beam replay, events 1–300, plain (`rows_ER_LR.csv`, `adj_ER_LR.csv`, `report_ER_LR.txt`, `compare_ER_LR.txt`)
Adjudication: 25-event blocks + a readback (and reprogram) after every UNCORRECTABLE/HUNG/NOTPLANTED event; all 9 block
readbacks rc=0, so no bisect was needed. Landing: SEM's own report lists every planted bit for all corrected events;
residues in the stop-row readbacks prove landing of the failed ones.

**Result:**
- planted 297/300 (3 not fully planted: CERN_28, CERN_285, CERN_293 — SEM's injection stalled on frames of column 38,
  bottom half (0x4013xx), the same frames where the scrubber's injector mis-planted in its S4 run (CERN_285 NOTLANDED there too)).
- **corrected 286/297 [0.935, 0.981]**; UNCORRECTABLE 9 (flagged by SEM, residue confirmed by JTAG), HUNG 2 (CERN_91,
  CERN_291: SEM stopped — no heartbeat — after entering Observation; JTAG shows the residue), MISSED 0.
- pre-registered SEM_ER prediction: **297/297 agree** (C 286 / U 11) — P2 holds, the model's SEM-ER rule is exact here.
- **wrong-bit writes: 4 events, 6 bits** (P4 violated by SEM_ER): CERN_204 (0x001BA2 w73 b15), CERN_287 (0x401B1D w20 b31),
  CERN_365 (0x00199C w44 b31, 0x00199D w44 b26), CERN_369 (0x001BA2 w78 b31, 0x001BA3 w78 b26) — all inside frames of the
  event, all on UNCORRECTABLE events. (Cause not established: SEM_R leaves the SAME 5 bits on CERN_204/365/369
  (F6), so they are not specific to enhanced repair's trial corrections; only CERN_287's bit is ER-only.)
  Scrubber on the same events: 0 wrong bits (frames exact 1113/1113 + 96/109, the 13 = the 3 declared failures).

Head-to-head on the 296 events planted in both arms (scrubber S4 log, VLE verdicts):

| shape | n | scrubber corrected | SEM_ER corrected | SEM_ER only | scrubber only |
|---|---|---|---|---|---|
| ≤ 1 bit per frame | 271 | 271 | 271 | 0 | 0 |
| ≥ 2 bits in a frame | 25 | 22 [0.688, 0.975] | 14 [0.349, 0.756] | 0 | 8 (CERN_91, 159, 268, 287, 291, 337, 365, 369) |
| all | 296 | 293 [0.971, 0.998] | 285 [0.934, 0.981] | 0 | 8 |

P3 holds on the replay (scrubber ⊇ SEM_ER, strictly larger on multi-bit-per-frame events); the counter-examples are the
capacity cases capE_p0/capG_p0 (F4). Latency: correction done median 609 µs, max 18.6 ms (adjacent doubles);
UNCORRECTABLE flagged 8.1–22.7 ms after Enter-Observation.

## F6 — SEM_R (repair mode), run 13:41–14:34 unattended; adjudicated offline afterwards
(The agent session was cut by a server restart at ~13:43; the queued chain `r_chain.sh` ran to the end on its own,
`progress_R.log`. The PC rebooted ~22:28; the board lock vanished with /tmp. Everything below was adjudicated
offline from the saved rows/readback files — no board access after 14:34.)
Criteria: as for SEM_ER, with the pre-registered SEM_R predictions (capacity C 6 / U 6; replay per `PRED`).

- **F1 calibration:** 8/8 (`R_F1b_calib.log`); JTAG events R_F1_ev1–3: landing rc=0, correction rc=0 (3/3).
- **List B** (`report_R_LB.txt`): **171/171 [0.979, 1.000]** planted rows corrected + clean (single 101, colend 30,
  w50ecc 30, w50hclk 10); neg_refuse 4/4 corrected; neg_masked MISSED 4; sham/ctrl 24, 0 false; wrong bits 0.
- **Last column** (`report_R_LC.txt`): **70/70 [0.949, 1.000]**, 0 wrong bits.
- **Capacity ×3** (`LK_R_table.md`, per event held + correction readback): **18/36 [0.329, 0.671]** — the 6
  one-bit-per-frame events C×3; every event with 2 bits in a frame (capD, capF, capE′, capH, capE_p0, capG_p0) →
  SEM_R reports `DED` and UNCORRECTABLE ~25 µs after Observation, nothing in the event repaired (residual = all
  planted bits, incl. the 1-bit frames of the same event, since SEM stops at the first DED). Landing 36/36, 0 wrong
  bits. Prediction agreement 12/12.
- **Replay 300** (`report_R_LR.txt`, `compare_R_LR.txt`): planted 298 (CERN_7, CERN_317 injection stalled);
  **corrected 272/298 [0.875, 0.942]**; UNCORRECTABLE 22 (flagged 3.1–16.9 ms after Observation), HUNG 4
  (CERN_2, 91, 133, 291); prediction agreement **298/298**; wrong-bit writes 3 events / 5 bits (CERN_204, 365, 369 —
  identical bits to SEM_ER). On the 296 events planted in both arms: ≤1 bit/frame 270 → scrubber 270, SEM_R 270;
  ≥2 bits/frame 26 → scrubber 23, **SEM_R 0**; SEM_R-only 0.
- Latency (µs from Enter-Observation): detection 5.4–5.6 (artefact, F1c); correction done median 609.2, max 610;
  correction duration 603.7.

## Final 3-way summary (same rows/events; k/n with Clopper–Pearson 95 %)

| campaign | scrubber r119d_test | SEM_ER (enhanced repair) | SEM_R (repair) |
|---|---|---|---|
| list B, planted single bits | 172/172 [0.979, 1] | 171/171 [0.979, 1] | 171/171 [0.979, 1] |
| last-column set 7×10 | 70/70 | 70/70 [0.949, 1] | 70/70 [0.949, 1] |
| capacity A–H ×3 (36 runs; 30 "_p1" + 6 "_p0") | 30/36 (capE_p0, capG_p0 fail, declared) | **36/36** [0.903, 1] | 18/36 [0.329, 0.671] |
| replay, ≤1 bit/frame | 271/271 (ER set) · 270/270 (R set) | 271/271 | 270/270 |
| replay, ≥2 bits/frame | 22/25 · 23/26 | 14/25 [0.349, 0.756] | 0/26 [0, 0.132] |
| replay, all planted | 295/298 [0.971, 0.998] (own run) | 286/297 [0.935, 0.981] | 272/298 [0.875, 0.942] |
| replay HUNG (controller stopped) | 0 | 2 | 4 |
| wrong-bit writes (JTAG) | 0 | 4 events / 6 bits | 3 events / 5 bits |
| correction after detection | 56 µs median, 76 max | 604 µs per frame; 2.7–17.4 ms for an adjacent double | 604 µs; DED → gives up in ~25 µs |
| detection | 1.8 ms median (release → capture) | not measurable with SEM's injection (flag already set: 5.5 µs) | same |
| core LUT / FF / BRAM | `scrubber_ip` 3,327 / 2,552 / 39 RAMB18 (r119d_prod, `r119d_prod_hier_util.rpt`; injector 1,005 / 1,123 excluded) | `sem_0` 539 / 531 / 2 RAMB36 + 1 RAMB18 | `sem_0` 349 / 348 / 3 RAMB18 |

Reading: on single-bit-per-frame upsets the three are indistinguishable (all 100 %). The 2-D code's advantage is on
multi-bit-per-frame replay events (22–23 vs 14 vs 0) with zero wrong writes; SEM_ER beats the scrubber only on the
adjacent-double capacity cases capE_p0/capG_p0. SEM is 6–10× smaller and corrects one frame in ~0.6 ms vs 56 µs.
