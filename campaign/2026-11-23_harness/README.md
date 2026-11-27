# 2026-11-23/24 — harness fixes (verdict layer, independent readback, build archive)

Reconstruction written 2026-11-24 by the resuming agent. The first agent left the scripts
and logs (checkpoint commit 4d049a6) but no report. Every number below was **recounted from
the logs** in this directory; nothing is taken from file names. Sections marked *(24th)* are
runs added on the 24th.

Scope: harness validation and RTL-independent questions on the **current (pre-fix) bitstreams**
(`bitstream/night_{s4g64,prod,test}.bit`, Rev 1.15 guard). No result here is a correction-quality
figure for the thesis: the RTL is being fixed and everything is re-run after the rebuild
(see `RUNBOOK.md`).

## 0. Inventory

| What | Where |
|---|---|
| verdict layer | `vivado/lib.tcl` (`VL(...)`, `axi_sane`, `vl_pre`, `vl_single`, `vl_event`, `vl_sup_trial`, `vl_verdict`, `vl_row`) |
| offline unit test of it | `vivado/vl_selftest.tcl` + model `vivado/vl_mock.tcl`; `vl_dryrun.tcl` runs any campaign script on the model |
| silicon validation of it | `vivado/vl_validate.tcl` → `B1_01` |
| adopters | `replay.tcl`, `campaign_v3.tcl`, `campaign_conc.tcl`, `campaign_conc_S.tcl`, `multi.tcl`, `soak.tcl`, `selfupset_sup.tcl`, `sup_known.tcl` |
| independent readback | `vivado/rb_cycle.sh` = `rb_prep.tcl` (xsdb) → `rb_jtag.tcl` (Vivado hw_manager `readback_hw_device`) → `rb_post.tcl` (xsdb); compare with `rb_compare.py` (`.bit` + `.msk`) |
| vector lists | `vivado/gen_vectors.py` → `campaign_vectors_strat_<build>[B].tcl`; geometry in `z7geom.py` |
| replay lists | `vivado/gen_replay.py` → `replay_events_<S>_p.tcl` (plantable), `_pne_<build>.tcl` (plantable + non-essential) |
| self-upset lists | `vivado/selfupset_ebd.py` → `lists/selfupset_targets_<build>_v2.out` |
| build archive | `vivado/archive_build.sh` → `builds/<name>_<rev>/` |
| step runner | `vivado/hrun.sh` (board lock, provenance header: git, script sha, lib sha) |


## 1. Part A — scripts: implemented / self-test / failing input

Re-run on 2026-11-24 (no board): `tclsh vl_selftest.tcl` → **44 checks, 0 BAD**;
`z7geom.py --selftest`, `rb_compare.py --selftest`, `gen_replay.py --selftest`,
`selfupset_ebd.py --selftest`, `gen_vectors.py --selftest` → all `ok`.

| Item | Implemented | Self-test | Failing input shown |
|---|---|---|---|
| AXI sanity → VOID | `axi_sane` (FAR write/readback, CTRL readback, µs timer moving), pre and post | selftest "stale AXI reads" | model: `stale` knob; silicon: B1_01 stage 7c (mrd forced stale → VOID `axi_pre:far_wr+ctrl_rb+us_stuck`); real: B3_01 ev 30, B3_03 ev 10/19/30 (DAP wedge → VOID) |
| dirty baseline → VOID | `vl_pre` (raw counter static) | selftest | silicon: B1_01 stage 7a (leftover uncorrectable pair → VOID `dirty_baseline`; PASS after reprogram) |
| landing: planted / refused / not-landed | `vl_single`, `vl_event` (`-land rb|raw`, `-rb full|words`) | selftest (guarded column, masked position, hand-off failure) | silicon: B1_01 stage 2 (cols 19, 20, invalid → REFUSED ×3), stage 3 (2 masked bits, 2 phantom columns → NOTLANDED ×4) |
| sham / true-control arms | `-arm sham|ctrl` | selftest (`rmw_flips`, `spont_at` → SHAM_FP / CTRL_FP) | false-positive side only on the model; silicon shows 0 FP in 3+3 (B1_01), 8+4 (B1_02), 7+7 (B1_07) |
| scan-alive for "corrected" | `scan_alive` (frames counter) in `vl_close` | selftest "scan dies during the watch" (old rule says corrected) | silicon: B1_01 stage 6 (scan paused after capture → FAIL; old rule PASS) |
| "corrected" can fail | re-capture + raw static + exact | selftest (never repaired, silent mis-correction) | silicon: B1_01 stage 5 (HOLD kept → FAIL, rehits 25, clean 0) |
| per-row fields | `VL,` / `VLE,` / `VLS,` CSV rows; `vl_report.py` | — | — |
| adoption | all 8 scripts print `# HDR` + VL rows (B1_02…08, B3) ; `vl_dryrun.tcl` runs each on the model | dry run of `campaign_v3.tcl` ok | — |
| vector list checksum | `VEC_SHA256` in list, `vl_load_vectors` / `gen_vectors.py --verify` | selftest 4 | hand-edited list: `--verify` rc 1, `campaign_v3.tcl` aborts in `vl_load_vectors` (re-shown 24th) |
| stratified lists, A/B | `gen_vectors.py --n --seed [--second]`; 6 lists (3 builds × A seed 20261123 / B seed 20261124), 741 rows each: single 506, colend 60, w50ecc 40, w50hclk 15, sham 60, ctrl 30, neg_refuse 15, neg_masked 15 | selftest 2 ("second list shares no vector"), 3 | September list: 2 of 150 vectors are masked positions (the two "non-landers") |
| `.ebd` +101-word offset | `selfupset_ebd.py` alignment self-check (≥97 % at +101, ≥10 points over other shifts) | selftest 1 | pad frame dropped (old reading) → refused; `.ebd` of another build → refused (56 %) |
| FAR-sequence indexing, `.msk` filter | `z7geom.far_sequence`, `--msk` | selftest 4, 5 (known essential / masked bits) | — |
| list ↔ bitstream match | list header carries `bit_sha256`; `selfupset_sup.tcl` compares with the board's | B1_05 header line shows both | see §3 (24th) |
| `archive_build.sh` | yes; maps accepted only if payload identical | B5 | payload mismatch → exit 3 (see §3, 24th) |
| hardware-counter latency | `inject_timed`, `latency_hw.tcl` | B1_01 timed rows | — |
| independent readback compare | `rb_compare.py` | selftest 1–3 | readback of another design → alignment refused (exit 2); planted-held readbacks B2_01/03/05 show exactly the planted bits |

## 2. Part B — what the logs of the 23rd show (recounted)

### B1 — verdict layer on silicon (night_s4g64 unless noted)
- **B1_01** `vl_validate.tcl`: 26 checks, 0 BAD (stages 1–7 + 3 timed). Stage 8: the capture FAR of the
  last two minors of a column is the first/second frame of the NEXT column (6/6 as predicted); the last
  two minors of column 55 (0x401BA8/9, 0x001BA8/9) give raw+0 and no capture (4/4) — not upset sites.
- **B1_02** `campaign_v3.tcl`, first 70 rows of `strat_s4g64`: PASS 55, FAIL 2, NOTLANDED 1, SHAM_OK 8, CTRL_OK 4.
  By stratum: single 44/46 (INT 22+4 ess, CLB 6, BRAM-INT 3, DSP-INT 3, CFG-INT 3, CFG 1, EDGE 2);
  colend 5/5; w50ecc 3/3; w50hclk 3/3; sham 8/8; ctrl 4/4; neg_masked 1/1; no neg_refuse row in the first 70.
  All 55 PASS rows have injector-readback `exact=1`; 54 are raw+3/ecdone+1, one raw+183/ecdone+61 (bottom col 55).
  The 2 FAIL are both **essential** INT bits (0x401597 w16 b25: never repaired, rehits 29; 0x40130F w46 b28:
  scan dead) = self-upsets, 2 of 6 essential-bit rows. Non-essential injection rows: 51/51 PASS.
- **B1_03** `multi.tcl`: N=1 CORRECTED ×2; N=2,3,4,8 FAILED ×7, NOTLANDED ×1. The N≥2 FAILs at N=2–4 have
  clean=1, scanning=1 but `nexact` < frames (1/2, 2/3, 3/4): ECC-clean yet not the pre-plant image by
  injector readback → see §3 for the JTAG adjudication. `multi_N3_raw`: counter landing says 2 of 3.
- **B1_04** `sup_known.tcl` ×2: 0x401A85 w22 b5 ALIVE_HEALED 2/2; 0x400D16 w34 b11 DEAD 2/2 (alarm ≤ 899/875 ms, recovery 4.8 s).
- **B1_05** `selfupset_sup.tcl` 10 trials, corrected list: essential 6/6 ALIVE_HEALED, control 2/2, sham 1/1, ctrl 1/1. Smoke only.
- **B1_06** `edge_probe.tcl`, 40 single-bit vectors: 34 PASS, 6 FAIL. The 6 FAIL are column-last minors
  (col 54 m29, col 53 m35, col 40 m34, both halves) with raw+3/ecdone+1/clean=1: **a script defect** —
  `edge_probe.tcl` calls `vl_single` without the predicted capture FAR, so "detected" looks at FAR+2.
  Bottom column 55: ecdone +61 (m0,1,4,5,20), +32 (m10), +10 (m30), +3 (m39) for ONE bit; top column 55 and
  all other columns +1. (RTL behaviour, reported to the RTL side; ends bit-exact, B2_07.)
- **B1_07** `soak.tcl` 3 min: 110 rows: PASS 88, FAIL 3 (all essential bits), NOTLANDED 3, REFUSED 2, SHAM_OK 7, CTRL_OK 7.
- **B1_08** `campaign_conc_S.tcl` S=2 on night_test: 7 cases, all "as expected" (5 CORRECTED, 2 FAILED).

### B2 — independent JTAG readback (`readback_hw_device`, whole device, 2 081 812 bytes, ~1.3–1.5 s)
- **Baseline (B2_00)**: 0 differing bits vs `night_s4g64.bit` under `.msk`; alignment 100 % at pad 101.
- **Planted and held (B2_01, B2_03, B2_05)**: the readback shows exactly the planted bits in real columns
  (3 bits/3 frames; 5 bits/4 frames incl. a 2-bit word and two adjacent frames; 3 bits/3 frames).
- **After correction (B2_02, B2_04, B2_06)**: 0 differing bits under `.msk`; B2_04 also 0 bits vs the baseline
  readback without mask in block 0. → exact restore of 11 bits in 10 frame-plants over 3 cycles, plus
  **B2_07** after the 40-vector edge probe: 0 bits. (n is small; extended on the 24th, §3.)
- **Phantom columns (B2_05)**: 30 frames (bottom cols 0–17, bottom 28–33, top 28–33; minor 3, word 20 bit 3):
  guard accepts all (rej=ok), raw+0, no capture, and the JTAG readback shows **none** of the 30 —
  only the 3 positive controls. In B2_01 four such frames read all-zero with 3232/3232 bits masked.
  Top columns 0–17 are refused by the guard (`refused_invalid`). With the mask off, the only other
  differences are in dynamic column 19 (4 frames × 8 bits, SRL contents).
- **Does JTAG readback disturb the scrubber?** 8/8 cycles: frozen state intact after the readback
  (CTRL unchanged, frames counter static, ICAP free), after thaw scan alive, raw delta 0 in the 5
  released cycles, no capture, init=1, wd=0. Precondition: scrubber frozen with hand-off asserted.

### B3 — replay probes (landing-checked)
- **B3_00** is the first 3 events of B3_01's command, killed by the first agent itself to restart after
  a `lib.tcl` change (2-access `readframe`); its 3 events are CORRECTED. Not a failure.
- **B3_01** s4g64, S=4, `replay_events_S4_p.tcl`, full-frame readback landing: 30 events →
  CORRECTED 21, FAILED 1, NOTLANDED 7, VOID 1; **fully planted 22/30 (73 %)**.
- **B3_02** s4g64, S=4, `_pne_s4g64` list, counter-only landing: 15 events → planted 15/15, CORRECTED 12, FAILED 3.
- **B3_03** night_test, S=2, `_pne_test` list, word readback landing: 30 events →
  CORRECTED 19, FAILED 2, NOTLANDED 6, VOID 3; **fully planted 21/30 (70 %)**.
- The NOTLANDED rows are not "nothing planted": 3 of 7 (B3_01) have nlanded=0 with dirty_est=4 and are then
  corrected; in B3_03 the mismatching words mostly contain the expected bit **plus other bits**
  (e.g. 0x4019A0 w82 expected 0x400 got 0x10400). The readback landing check and the counter landing
  check disagree (22/30 vs 15/15). Adjudicated by JTAG readback on the 24th, §3.

### B4 — latency by hardware counter (B4_01, 60 vectors × 2 arms, all 120 PASS)
- pass period 3322.8 µs for 3251 frames (frames_ctr / us_timer).
- **detection** `hw_scan_us` (request released → capture, one register write): n=60 min 54, p25 624,
  median 1792, p75 2647, max 3366 µs — uniform over one pass, as it must be.
- **correction** `hw_cor_us` (capture → correction done, 4 µs steps): n=120 min 36, median 60, p75 68, max 88 µs.
- old "hardware" figure `hw_det_us` (Start → capture): median 36 271 µs, of which **34 479 µs is the
  host holding the ICAP request**; host-poll figure 4–20 ms is a poll floor. Neither is a design latency.

### B5 — deterministic rebuild at 9573965 (`../fpgaMaster-rebuild`)
- test: rebuilt payload sha256 199d8159… = `night_test.bit` payload; whole files differ in 8 bytes (header date/time). WNS 0.242.
- prod: rebuilt payload ebf8ed3c… = `night_prod.bit` payload; 8 bytes differ (re-checked 24th with `cmp`). WNS 0.448.
- archived: `builds/night_{test,prod}_9573965/` each with `.bit`, `_routed.dcp`, `.ll.xz`, `.ebd.xz`, `.msk`,
  timing and utilisation reports, `rtl.diff`, `MANIFEST.txt` (`maps: ok (payload identical)`).
- **s4g64 was not rebuilt**: `builds/night_s4g64_night0903/` holds the night `.bit` with `.dcp/.ll/.ebd/.msk`
  (maps payload-checked) but no timing/utilisation report and no revision (`night0903`).

## 3. Added on 2026-11-24 (logs `C*`)

New scripts: `vivado/rb_event.tcl` + `rb_event_cycle.sh` (plant an event the `vl_event` way and
hold it, or run `vl_event` end to end, then JTAG-read the device and compare with `--expect`),
`vivado/rmw_probe.tcl` (does the injector's read-modify-write change what it was not asked to?),
`vivado/rb_whence.py` (does a corrupted frame match any other frame?). `rb_cycle.sh` takes
`RB_PREP=<script>`. `lib.tcl`: `vl_header` marks attach-mode logs `ATTACHED=1`; `vl_load_vectors`
refuses a list generated for another bitstream. `vl_selftest.tcl` still 44/0 after the edits.

### 3.1 Board state as found (C0)
`C0_rb_state_asfound`: attached without programming — AXI sane, scan alive, raw static, init=1, wd=0.
JTAG readback identifies the loaded design as **night_test** (0 differing bits under its `.msk`;
alignment self-check refuses night_s4g64 and night_prod: 24 % / 30 %). The log header of that run
says `bit_sha256=21cb6453` (s4g64): in attach mode `vl_header` printed the script default, not the
device — fixed (`ATTACHED=1`).

### 3.2 Failing inputs that were missing
- list ↔ bitstream: `selfupset_sup.tcl` with the s4g64 list and `HBIT=night_test.bit` (dry run) →
  `the list was built for another bitstream`, no trial run. Right pairing runs.
- `campaign_v3.tcl` (also `soak.tcl`, `latency_hw.tcl`) accepted a stratified list of **another build**
  — only the body checksum was checked. Now refused in `vl_load_vectors` (shown: s4g64 list +
  night_test.bit → error; right pairing prints `list_bit=… board_bit=…`). `VL_ANYLIST=1` overrides, loudly.
- hand-edited list: one mask changed → `gen_vectors.py --verify` rc 1 and `vl_load_vectors` error.
- `archive_build.sh`: maps of night_test adopted for night_prod.bit → `MAPS DO NOT MATCH THE BITSTREAM`,
  **exit 3** (right pairing: `maps: ok`). It leaves a directory with `MAPS_REFUSED` behind.
- `rb_compare.py` alignment: a real readback of night_test against s4g64/prod → exit 2 (C0).
- `replay.tcl` does **not** check that a `_pne_<build>` list belongs to the programmed bitstream (open).

### 3.3 Landing check adjudicated by JTAG (C1, C2; night_test, `_pne_test` events, word readback)
- **C1** six events that landed in B3_03 (24 frames, 24 bits): injector landing 4/4 ×6; JTAG readback
  under `.msk` and raw: **exactly the 24 expected bits**, nothing else.
- **C2** the six events that were NOTLANDED in B3_03: this time 5 land 4/4 and one (CERN_2) mismatches
  in a *different* frame than on the 23rd (0x001BA1 instead of 0x001BA2). JTAG: 23 of 24 frames hold
  exactly the expected bits; **frame 0x001BA1 (golden all-zero, 0 masked bits) holds 250 unrelated
  bits in 69 words** — the injector's own readback (w99 = 0x60009284) told the truth.
  → The landing check has no false positive in 48 frames and its mismatches are **real corruption
  written by the test harness**, not readback noise and not "nothing planted". They are sporadic
  (the same event lands cleanly on another attempt).

### 3.4 Which injector operation corrupts frames (C3, C4; night_test, correction held)
`rmw_probe.tcl`, whole-frame check after every operation; deviation = anything but the expected diff.

| arm | operation | C3 (16 frames) | C4 (10 frames) | total |
|---|---|---|---|---|
| R | plain mask-0 RMW (`readframe`) | 0/14 | 0/40 | 0/54 |
| Q, V | plain 1-bit plant / un-plant (`inject 0x41`) | — | 0/40, 0/40 | 0/80 |
| S | **frozen** mask-0 RMW (`freeze_held` + `inject 0x8C1`) | 2/14 | 0/40 | 2/54 |
| P | **frozen** 1-bit plant | 3/12 | 3/40 | 6/52 |
| U | **frozen** un-plant | 1/9 | 1/37 | 2/46 |

Plain: **0/134**. Frozen: **10/152 (6.6 %)**; all ten on three of 18 distinct frames
(0x001BA0, 0x001BA2 = top column 55 minors 32/34; 0x4019A0 = bottom column 51 minor 32), 15–77 words
changed, the pattern nearly identical each time for a given frame, and found in neither the bitstream
nor the live device at any word offset (`rb_whence.py`). The frozen sham arm S shows it with **no upset
at all**. (Arms are not randomised in order; C3 restarted its frame list after each deviation, so its
later frames are under-sampled.) Root cause not established — it is the §18.6 "frozen RMW returns
different data" behaviour, but on static frames outside the guarded columns 19–24.
**Consequence for every multi-upset script: plant with `-mode plain`; keep the readback landing check.**

### 3.5 Exact restore adjudicated by JTAG (C5, C6, C7; night_s4g64)
- **C5 / C6** the `multi.tcl` N=2 case (0x401A84 w20 b3 + 0x401B84 w27 b3), frozen and plain planting:
  both land 2/2, the scrubber ends ECC-clean with the scan alive, `nexact` = 1/2 → FAILED; and the
  JTAG readback shows **16 wrong bits in frame 0x401B84** (bit 3 of words 27, 31, 32, 36, 51, 54, 55,
  56, 58, 59, 60, 63, 78, 82, 83, 87), identical in both runs. A **silent, ECC-invisible
  mis-correction** in bottom column 55 — the column where one bit costs up to 61 correction cycles
  (B1_06). The verdict layer's restore check is right; the old rule (clean, not busy, not skipped)
  would have said corrected. Reproducer:
  `rb_event_cycle.sh <name> bitstream/night_s4g64.bit full full - @0x401A84,20,0x8/0x401B84,27,0x8`
- **C7** `campaign_v3.tcl`, 150 rows of `lists/campaign_vectors_exact_s4g64.tcl` (`--avoid-essential`, seed
  20261125): PASS 130 (single 73, colend 24, w50ecc 24, w50hclk 9), **FAIL 2**, controls all as expected
  (sham 10/10, ctrl 5/5, neg_refuse 2/2, neg_masked 1/1). Both FAILs are **single bits in bottom column
  55** (0x401B88 w24 b6: ecdone +33; 0x401B9B w35 b7: ecdone +9), ECC-clean, scan alive, `exact=0`.
  Every other injection row is raw+3 / ecdone+1 / exact=1.
  **C7b** JTAG readback after the last 106 rows (93 planted injections since the last reprogram, all
  PASS with `exact=1`): **0 differing bits** against the baseline readback under the mask. → the
  injector-readback `exact=1` agrees with the independent readback on 93 corrections in one session
  (plus 11 bits / 10 frames on the 23rd).
- **C8** the first of those two FAILs alone (`@0x401B88,24,0x40`), then JTAG: the planted bit is gone
  and **bit 6 is flipped in 30 other words of frame 0x401B88** (words 2, 3, 4, 5, 9, 10, 12, 15, 18–21,
  26, 30, 32, 36, 40, 42, 52, 54, 58, 60, 70, 72, 74, 78, 82, 88, 92, 94). The scrubber reports the
  device clean. → `exact=0` is true: **one single-bit upset in bottom column 55 of night_s4g64 can end
  as a 30-bit ECC-invisible corruption**. Not every position does it (0x401B84 w30 b4 and the eight
  B1_06 rows end exact after up to 61 cycles). Hint for the RTL side: `device_geometry_pkg.vhd` gives
  columns 0 and 55 43 minors where the device has 42 (`z7geom.py` header).
  This is a pre-fix RTL result recorded as a verdict-layer validation, not a campaign figure.

### 3.6 "Not injectable" columns 0–17 / 28–33 — verdict (C11 + offline)
- Offline, all three builds: the 1664 block-0 frames of columns 0–17 and 28–33 (1048 of them in the
  scanned set = 32.3 %) are **all-zero in the `.bit` and 100 % masked in the `.msk`** (1664/1664 each),
  and all-zero in the JTAG readbacks of night_s4g64 (B2_00) and night_test (C0).
- **C11**: 33 writes of `0xFFFFFFFF` (words 0, 50, 100) into 11 such frames (bottom columns 0, 5, 9, 12,
  17, 28, 30, 33; top 28, 31, 33) under HOLD: guard accepts all, raw+0, no capture; JTAG readback:
  every one of the 11 frames still reads all-zero. The two positive controls planted in the same
  run are there. With B2_05 (30 frames, one bit each): 41 frames, 1086 written bit positions, 0 took.
- Verdict: these frames hold **no memory cells**. A write there does not take — by the injector, and
  by the same token by the corrector — and no upset can exist there, so there is nothing to correct.
  They are address space the scrubber spends 32 % of each pass reading; they are neither a coverage
  hole nor an untested region. (Top columns 0–17 are refused by the guard and are not scanned.)

### 3.7 Watchdog script, demonstrated failing input (C10, C13; night_s4g64)
`vivado/wd_test.tcl` (new; the host only observes — no supervisor reprogram).
- **C10** target 0x400D16 w34 b11 (DEAD 2/2 in B1_04): the scan stalls within 0.66 / 0.59 s and never
  returns, but the readout path dies with it (`axi_post`) → both trials **VOID**, sham and ctrl WD_QUIET.
  A target for the watchdog test must stall the scan and leave the AXI readout sane.
- **C13** target 0x40130F w46 b28 (scan-dead FAIL of B1_02 row 11): scan stalls at once, stays dead for
  9 s, `wd_fires` +0, AXI sane → **NO_WD 2/2**; sham WD_QUIET, ctrl WD_QUIET. This is the pre-fix
  watchdog result (counter cannot reach its timeout) and the script's failing verdict shown on silicon.
  On the model: `VL_MOCK_KNOB="die_at 6000"` → NO_WD.

### 3.8 Replay plant fraction, frozen vs plain (C12; night_test, the same 30 events as B3_03)
| planting | fully planted | NOTLANDED | VOID | CORRECTED | FAILED |
|---|---|---|---|---|---|
| frozen (B3_03, 23rd) | 21/30 (70 %) | 6 | 3 | 19 | 2 |
| **plain (C12)** | **30/30 (100 %)** | 0 | 0 | 27 | 3 |

No landing mismatch, no hand-off failure, no DAP wedge with plain planting. The 3 FAILED are
ECC-visible (`clean=0`): CERN_12 (p1), CERN_34 (p1), CERN_28 (p0). By model class: p1 22 corrected / 2
failed, p0 5 corrected / 1 failed (agreement 23/30 — the pre-fix RTL and the model disagree both ways;
not a figure for the record). The frozen-mode VOIDs and NOTLANDEDs of the 23rd were made by the harness.
`lib.tcl` `vl_event` and `replay.tcl` now default to `-mode plain` (`::VL_REV vl2-2026-11-24`);
`campaign_conc*.tcl` and `multi.tcl` inherit it.
**C12b** JTAG readback after the run: 0 bits (only 1 event since the last reprogram).
**C15** 8 four-frame events (32 frames) planted plain and corrected in one session, then JTAG: see §6.

### 3.9 Board state at the end
`C14_rb_final_state` (10:53): night_s4g64, 0 differing bits under `.msk`, AXI sane, scan alive, raw
static, init=1, wd=0. Then C15 (last board step) programmed **night_test**; its result and the
state it left are in the last lines of this file. `/tmp/board.lock` removed; no `xsdb`,
`hw_server` or `vivado` left running. Board time used on the 24th: ≈ 45 min.

## 4. What was wrong in the scripts of the 23rd
1. **`vl_event` planted in frozen mode by default** — the frozen RMW corrupts frames (§3.4) and wedges
   the DAP; 30 % of the replay probes of the 23rd were lost to it. Fixed (default plain).
2. `vl_header` in attach mode printed the script-default bitstream as if it were on the board
   (all `rb_cycle.sh … -` logs; right by luck in B2, wrong in C0). Fixed (`ATTACHED=1`).
3. `vl_load_vectors` accepted a stratified list generated for another build. Fixed.
   `replay.tcl` still does not tie a `_pne_<build>` list to the bitstream (open; the list header has
   only the mask checksum).
4. `edge_probe.tcl` does not pass the predicted capture FAR: 6 false FAILs at column-last minors (B1_06). Not fixed (probe only).
5. NOTLANDED covers both "nothing changed" and "more than the mask changed"; only the
   `# landing mismatch` comment tells them apart. Counter landing (`-land raw`) sees neither
   collateral bits nor exact counts (multi_N3_raw: 2 of 3; C1: 23 for 24 frames). Use `-land rb`.
6. `hard_recover` reprograms with `$BIT`; in attach mode that is the script default, not what was
   on the board (the trial is VOID, but the rest of the run continues on another bitstream). Open —
   never attach for a campaign.
7. `archive_build.sh` leaves `<name>_<rev>/MAPS_REFUSED` behind after exit 3; the s4g64 archive
   (`night0903`) has no timing/utilisation report and no revision, and s4g64 was not rebuilt.
8. There was no watchdog script on the verdict layer (added: `wd_test.tcl`).
9. `vl_validate.tcl` frames are hard-coded for the night_s4g64 placement (its header says so).
10. `*.log` is git-ignored: the `C*.log` files need `git add -f` like the `B*.log` ones.

## 5. Findings to hand to the RTL side (pre-fix bitstreams, JTAG-confirmed)
- night_s4g64, bottom column 55: a single-bit upset can end as a 30-bit ECC-invisible corruption
  (C8); a 2-frame event leaves 16 wrong bits (C5, C6); corrections there take up to 61 cycles (B1_06).
- No watchdog recovery in 9 s on a stalled scan (C13).
- Injector: frozen-mode RMW writes unrelated data into some static frames (§3.4) — top column 55
  minors 32–35 and 0x4019A0 on night_test.
- The scrubber scans 1048 frames (32 %) that hold no cells, and 3 row-pad "minors" (`z7geom.py`).

## 6. Last board step and final state (2026-11-24 10:56)
**C15** `rb_event_cycle.sh … night_test.bit full words` with `RBE_PLANT=plain`, events CERN_0, 1, 3, 4, 6, 7,
8, 9 of `_pne_test` (32 frames, 32–34 bits) in one session without reprogramming: every event
planted 4/4, CORRECTED, `nexact` 4/4; JTAG readback afterwards: **0 differing bits** under `.msk`.
→ for multi-frame events too, the injector-readback restore check and the independent readback agree
(positive side: 32 frames here + 93 single corrections in C7b; negative side: C5, C6, C8).

Board as left: **night_test** programmed by C15 (sha256 a90e4023…, JTAG-verified 0 bits), scrubber
free-running (CTRL 0x1), scan alive, raw counter static, init=1, wd=0, AXI sane; `/tmp/board.lock`
absent; no `xsdb` / `hw_server` / `vivado` process.

Logs of the 24th, in order: C0 (state), C1, C2 (landing vs JTAG), C3, C4 (RMW probe), C5, C6 (2-frame
residue), C7, C7b (150 singles + JTAG), C8 (single-bit residue), C10 (wd, VOID), C11 (phantom, wide
masks), C12, C12b (replay, plain), C13 (wd, NO_WD), C14 (state), C15 (8 events + JTAG).
There is no C9. Next: `RUNBOOK.md`.
