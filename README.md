# Internal Configuration-Memory Scrubber — Zynq-7000

Internal configuration-memory scrubber IP core for Xilinx Zynq-7000
(bring-up target: Digilent Zybo Z7-10, `xc7z010clg400-1`, IDCODE `0x13722093`).
Reads configuration frames through `ICAPE2`, detects upsets via `FRAME_ECCE2`
syndromes, and corrects them with a mixed two-dimensional code
(per-frame Hamming ECC + per-group interleaved parity). Includes an AXI4-Lite
fault-injection and observability interface.

Design, RTL, 2026 completion, characterization, hardening and documentation:
J. Vrachnis. Supervision: Prof. M. Psarakis; technical supervision:
Dr. V. Vlagkoulis (SYSYFOS project, University of Piraeus, 2019–2021).

## Status (2026-11-29; record build Rev. 1.20c, previous record Rev. 1.19d)

`main` holds the current design, Rev. 1.20c (merged 28 November; the 1.17–1.20c work is merged).
Rev. 1.20c is the record build since its 17 h record run of 28–29 November (9/9 steps, every JTAG
readback clean); Rev. 1.19d is the previous record. The latest summary of results is
`docs/progress_report_2026-11-27.pdf` (addendum of 29 November; source `.tex` beside it); the full
record-run results are in `campaign/2026-11-28_r120c_run/RESULTS.md` (Rev. 1.20c) and
`campaign/2026-11-26_r119d_run/RESULTS.md` (Rev. 1.19d).

What changed since the September builds:

| Rev. | Change |
|---|---|
| 1.20c | Golden-parity bank fix (constant bank tables + post-synthesis bank-count guard) and slimmed golden read path; **record build** (record run 28–29 November) |
| 1.20b | Watchdog: injector timer accumulates, scan/episode timers pause under the injector grant (closes the canary blind spot); branch `fix/r120b` |
| 1.20 | Watchdog: absolute timer cleared only by a completed sweep, 2.68 s injector bound, fire count forgiven after 15 sweeps; hit-storm test limit 16 via CTRL bit 18 (test builds); branch `fix/r120` |
| 1.19d | Fabric canary (plants a known bit ~1/s; 2 consecutive misses raise `SELF_FAULT`); watchdog armed only after the host first enables the scrubber |
| 1.18e | `HEARTBEAT` and `SELF_FAULT` routed to the PS (EMIO GPIO bits 0–1, IRQ 61) |
| 1.18 | Watchdog hardened: edge-based progress, bounded injector hold-off, 21.5 s absolute limit, escalation to a sticky `wd_unrecoverable` flag, triplicated state |
| 1.17 | Watchdog in the netlist; parity-exit, end-of-range, mark-and-skip, syndrome-consistency veto, check-bit decode and hit-storm fixes |

Record run on Rev. 1.20c — the record build (Zybo Z7-10, fault injection with JTAG-readback
adjudication, 28 November 14:55 – 29 November 07:56, 17 h; `campaign/2026-11-28_r120c_run/RESULTS.md`):

- 9 of 9 steps DONE, 0 FAILED, 0 ATTENTION; every JTAG readback 0 differing bits (after each block, the
  26 post-fatal baselines, the 12 soak blocks and the final state); final idle check `IDLE_QUIET`.
- Independent stratified list B: 172/172 corrected (95 % CI 97.9–100 %); median correction 52 us.
  List A: prod 173 corrected, S4G64 174 corrected (172/172 injected rows each; S4G64 JTAG clean).
- Capacity: 27/27 within capacity; E and G fail declared, JTAG residue exactly the planted bits.
- CERN 2018 replay, 300 events, all planted: 297 corrected (97.1–99.8 %); the 3 failures are the same
  predicted zero-syndrome events (CERN 45, 204, 391); RTL decision table 300/300; 20-event block 20/20,
  JTAG clean.
- Watchdog: 8 stalling bits; 35/35 stalled trials WD_UNRECOVERABLE (65 s window), 0 NO_WD, 0 recovered;
  controls/shams 16/16 quiet (r119d: 50 fired-not-recovered and one NO_WD bit).
- Self-upset: essential 271 healed, 18 blind, 7 dead, 1 alive-unhealed, 3 void: fatal 25/297 (8.4 %,
  95 % CI 5.5–12.2 %). The alive-unhealed trial (362, `0x401A9F` w64 b14) raised SELF_FAULT from the
  hit-storm flag at 123 ms (flagged, not silent; JTAG baseline clean). Pins caught 26/26 host-fatal
  trials (86.8–100 %); 0 false alarms in 200 control/sham trials.
- Soak, 12 blocks (11.6 h): 27,198 landed injections, all corrected (32,077 rows incl. 3,779
  control/sham and 1,100 not landed/refused), 0 failures, 0 void, JTAG clean after every block.
- Field estimate (`thesis-extras/field-rate/field_rate_r120c.out`, 921,700 essential bits): record run
  5.8 FIT at sea level (3.5–9.1), ~2.8/year quiet LEO, ~87 device events per fatal self-failure;
  pooled over all runs (110/1179 = 9.3 %): 6.4 FIT, 3.15/year, 79.

| | Rev. 1.19d (previous record) | Rev. 1.20c (record build) |
|---|---|---|
| Run | 20 h, 8/8 steps | 17 h, 9/9 steps |
| List B | 172/172 | 172/172 |
| Replay, planted | 295/298 | 297/300 |
| Watchdog, stalled trials | 5 recovered, 50 fired-not-recovered, 5 NO_WD (of 60) | 35/35 WD_UNRECOVERABLE |
| Self-upset fatal | 25/299 (8.4 %) | 25/297 (8.4 %) |
| Pins coverage / false alarms | 25/25 / 0/200 | 26/26 / 0/200 |
| Soak | 31,027 in 13.6 h | 27,198 in 11.6 h |
| Test LUT / FF / WNS | 4,725 / 4,189 / +0.460 ns | 4,803 / 4,121 / +0.357 ns |

Record run on Rev. 1.19d — previous record build (Zybo Z7-10, fault injection with JTAG-readback adjudication,
26–27 November 2026):

- Independent stratified list: 172/172 single-bit upsets corrected (95 % CI 97.9–100 %).
- CERN 2018 beam replay, 300 multi-bit events: 295 corrected; the 3 failures are predicted by the model
  (zero-syndrome frames in bottom column 55).
- Soak, 14 blocks (13.6 h): 31,027 landed injections, all corrected (36,585 rows incl. 4,305 control/sham
  and 1,253 not landed/refused), 0 failures, JTAG clean after every block.
- Self-upset of essential bits of the design: 25/299 fatal (8.4 %, 95 % CI 5.5–12.1 %); the PS-facing
  pins flagged 25/25 (95 % CI 86–100 %), 7 of them only through the canary; 0 false alarms in 200
  control/sham trials.
- Field estimate (record-run fatal fraction): 5.2 FIT at sea level, ~2.6/year in quiet LEO, ~97
  corrected device events per fatal self-failure (pooled over all runs: 6.0 FIT, 2.95/year, 84).

Follow-up on 27 November (`campaign/2026-11-27_followup/README.md`):

- S4G64 on silicon: list A 172/172 corrected (95 % CI 97.9–100 %), last column 35/35, JTAG clean.
- The two record-run JTAG adjudications that exited rc=2 (a harness exit-status bug) are clean offline;
  the final idle check's `IDLE_NOT_QUIET` was the Rev. 1.18 sweep counter under an old mask.
- Watchdog blind spot (`0x40169C` w78 b4) explained: with the canary on, the watchdog fires late
  (38 s) and never escalates; the PS pins still catch the hang. Closed in Rev. 1.20b (below).
- Hit-storm flag: a deliberate burst cannot reach its threshold (one episode per 64-frame group),
  the rule was kept and a test limit added in Rev. 1.20, with which the flag was demonstrated (below).
- Prod build re-placed: WNS +0.267 ns (was +0.055 ns).

Board session 2 on 27 November (`campaign/2026-11-27_board2/README.md`):

- Re-placed prod (same netlist, ExtraTimingOpt, WNS +0.267 ns, WHS +0.021 ns) is now the prod build:
  list A 172/172 injected rows corrected, sham 16/16, control 8/8, 4 refused, 0 FAIL / VOID.
- Bare-metal PS supervisor on silicon (`sw/ps_supervisor/`): watches HEARTBEAT (100 ms), SELF_FAULT
  and IRQ 61, verifies the CRC of the PL image in DDR and reloads the PL through PCAP. Idle 300 s:
  0 alarms; dead and blind targeted bits recovered in 468 / 464 ms; three-arm block of 70 trials:
  46 healed by the scrubber, 4/4 fatals recovered by the PS (463-477 ms), 0 false actions, 0 host
  reprograms, JTAG readbacks clean. Detection and recovery are now on-chip (small n: 6/6, CP 54-100 %).
- SEM IP v4.1 head-to-head on the same board and rows (`campaign/2026-11-27_sem_h2h/README.md`,
  FINDINGS 22.9): single bits 172/172 (scrubber) vs 171/171 (SEM enhanced repair and repair); replay
  events with >=2 bits/frame 22/25 vs 14/25 (enhanced repair) and 0/26 (repair); enhanced repair
  corrects the two declared capacity cases the scrubber fails (36/36 vs 30/36); correction 56 us vs
  ~604 us per frame; SEM is ~6x smaller (539 vs 3,327 LUT).
- Open: a larger PS-supervised block; boot from SD (the PL image is loaded into DDR over JTAG).

Rev. 1.20–1.20c, 27–28 November (FINDINGS §23; campaigns in the `fpgaMaster-r120` and `fpgaMaster-r120b`
worktrees, `2026-11-28_r120_fl/` and `2026-11-28_r120b_fl/`; Rev. 1.20c in `campaign/2026-11-28_rev120c/`
and `campaign/2026-11-28_r120c_fl/`):

- List A 172/172 on the test and prod builds of both Rev. 1.20 and 1.20b; 0 watchdog fires in 600 s of
  canary idle and in list A; every JTAG readback clean.
- Watchdog blind spot closed on silicon by Rev. 1.20b: a canary-on stall of that class fires at
  2.51–2.55 s and escalates at 10.6 s (3/3; r119d 38.3 s / never; r120 21.3 s / ~66 s); canary off
  2.5–2.6 s / ~12 s; a stuck port request fires once at ~2.8 s (was 21.5 s). Caveat: the exact r119d
  form does not occur on the r120b placement; the request-pending form of the same class was used.
- Hit storm (Rev. 1.20, CTRL bit 18 test limit 16): 3/3 bursts flagged within 3 ms, SELF_FAULT and
  IRQ 61, 0 wrong writes in 488 planted frames; the production limit stays 64.
- Golden-parity banks: Vivado 2025.2 sizes `conv_integer(col)/5` as 3 bits and silently prunes banks
  8–11 in every build since r117 (columns 40–55 share golden slots with 0–15). Latent on the xc7z010
  (bottom columns 0–15 hold no configuration content; 40–55 are written last; silicon probe 48/48
  exact), silent miscorrection on other devices or configurations. Fixed in Rev. 1.20c
  (`fpgaMaster-bank/BANK.md`). Cause: a Vivado defect - any non-literal divisor (generic or constant)
  gets a 3-bit quotient, codes 40–59 become (c/5) mod 8, with no warning inside a hierarchy; 72-line
  reproduction in `sim/gpm_bank_tb/repro/`.
- Rev. 1.20c = 1.20b + bank fix + slimmed golden read path (selection resolved in one stage, one parity
  check instead of 48/96; golden store alone S2 1,083 -> 605 LUT / 675 -> 269 FF, S4 3,196 -> 1,410 /
  801 -> 362; lockstep equivalence 0 mismatches over 400k cycles) + `DONT_TOUCH` on the shared
  write-data register Vivado was duplicating + post-synthesis bank guard `vivado/gpm_guard.tcl` (with
  self-test). Regression identical to 1.20b. Builds: prod 4,758 LUT / 4,049 FF / 55 RAMB18 / WNS
  +0.284 ns; test 4,803 / 4,121 / +0.357; s4g64 5,742 / 4,384 / 105 of 120 RAMB18 / +0.429; guard PASS
  48/48/96.
- Rev. 1.20c first light: all 9 steps PASS. List A 172/172 on test and prod (and s4g64, JTAG 0 bits);
  last column 35/35; bank probe 48/48 exact with banks 8–11 in use on silicon for the first time;
  canary idle 602 passes, 0 misses, 0 fires; stuck request one fire at 2.795 s; stall first fire
  2.52–2.56 s canary on and off, unrecoverable with SELF_FAULT at 11.3–12.4 s (3/3 each); hit storm
  3/3 flagged, 8-frame burst quiet, 0 wrong writes in 488 frames; three-arm block of 200 trials, 10/10
  fatals caught by pins, 0 false alarms in 80 non-essential trials. Caveats: the stall form differs by
  placement; the old aliasing is not observable on this chip (gate-level bench is the evidence).
- Area (Rev. 1.20 prod): core correction ~63 % of LUTs, self-protection ~19 %; a lean-prod variant
  would save ~7 % LUT and ~17 % FF without loss of correction or self-protection (only the golden
  read-path reorder is built, in Rev. 1.20c).

The documents in `docs/` (thesis, Greek version, technical reference manual, paper, defence deck,
progress report) include these results.

**Repository note:** this public copy excludes Vivado-generated IP outputs (`.gen`, `.cache`, `.runs`,
`ipshared`, IP sim/synth sources), checkpoints (`.dcp`), bitstreams (`.bit`) and JTAG readback dumps
(`.bin`); rebuild them with the scripts under `vivado/`. Paths in the campaign READMEs may refer to them.

## Layout

- `rtl/v1.8/` — top levels (`scrubber_ip.vhd` incl. scan driver, watchdog and
  mark-and-skip; `scrubber_wrapper.vhd` AXI top; packages; `icape_common.vhd`
  FAR math; `device_geometry_pkg.vhd` **measured** column map). The directory
  name is a 2021 tree version; it holds the Rev 1.15 RTL.
- `rtl/modules/` — per-block sources (ICAP controller/arbiter, syndrome
  handler, parity calculator + memories, 2-D EDC, fault injection, PS C code).
- `rtl/history/` — v1.0 / v1.1 snapshots (archaeology).
- `sim/core_tb/` — closed-loop bench: behavioural ICAPE2 + configuration memory
  + Frame-ECC. `bash build.sh`, or `./run_matrix.sh` for the (S,G) matrix. Its
  pass criterion is "eventually clean"; `campaign/2026-11-23_audit/repro/`
  adds a per-commit audit (`run_all.sh`, GHDL + Python 3 only).
- `sim/injector_tb/` — bench of controller + injector. Its `build.sh` uses
  absolute paths and a `/tmp` work directory and does not run as checked in.
- `vivado/` — project, build and campaign scripts (193 Tcl files). **See
  `vivado/README.md`** for which ones are current.
- `vivado/scrubber_injection_bd.tcl` — block-design export.
- `campaign/` — dated campaign directories with `FINDINGS.md` write-ups, ILA
  CSVs and logs. **`*.log` is git-ignored**: the logs exist on the author's
  disk only, so most evidence paths cited in FINDINGS do not resolve in a
  clone.
- `bitstream/` — bitstreams, no manifest:
  `night_test.bit`, `night_prod.bit`, `night_s4g64.bit` (Rev 1.15, the night
  run), `night_ila13.bit`, and `scrubber_injection_wrapper*.bit`.
  `scrubber_injection_wrapper.bit`, which `vivado/lib.tcl` loads by default,
  is whatever was built last; today it is byte-identical to
  `night_s4g64.bit` (md5 `6d623cf6…`), i.e. the S = 4 test build. The matrix
  bitstreams are in `campaign/2026-09-03_matrix/<config>/`; the scratch ILA
  bitstreams of 2026-11-23 in `campaign/2026-11-23_ila/`.
- `docs/` — the document set (below), engineering log, figures + `Makefile`.

## Documents (`docs/`)

| File | What |
|---|---|
| `scrubber_thesis.pdf` | Diploma thesis (EN) |
| `scrubber_technical_doc.pdf` | Technical Reference Manual, Rev 1.15a (2026-11-23), 48 pp |
| `scrubber_defense.pdf` | Defense deck + `defense_notes.md` |
| `scrubber_thesis_gr.pdf` | Greek thesis (a condensed version of the English one) |
| `scrubber_report.pdf` | IEEE-style 2-page summary (1 Sep 2026; not updated since) |
| `HARDWARE_BRINGUP_2026.md`, `HARDENING_RESEARCH.md`, `REVIEW_GAPS_2026.md`, `PROJECT_STATUS_VERDICT.md` | August–September working notes; superseded where they differ from FINDINGS §13–21 |

Page counts other than the TRM's: see the built PDFs. Rebuild: `cd docs &&
make` (needs `tectonic`, `python3` + matplotlib, `poppler-utils`), or
`tectonic <file>.tex` for one document.

## Tools

| Tool | Version | Where it is recorded |
|---|---|---|
| AMD Vivado ML | 2025.2 (64-bit) | synthesis logs, e.g. `campaign/2026-11-23_ila/10_synth_head.log` |
| `hw_server` / `xsdb` | 2025.2 (build Oct 28 2025) | header of every board log |
| GHDL | 6.0.0 on the author's machine; the bench is built with `--std=08 -fsynopsys -frelaxed` | `sim/core_tb/build.sh` |
| tectonic | 0.15.0 | — |
| Board | Digilent Zybo Z7-10, JTAG; board files `digilentinc.com:zybo-z7-10:part0:1.0` | `docs/ZYBO_Z7_REVIVAL.md` |

`$VIVADO` below is the Vivado `bin` directory
(`/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin` on the author's machine;
the shell scripts in `vivado/` hard-code that path and
`/home/jvra/Unipi/fpgaMaster`).

## Quick start (board)

```tcl
# xsdb, after fpga <bit> + ps7_init + ps7_post_config:
mwr -force 0xF8007000 0x4600E07F   ;# devcfg: hand PCAP -> ICAP (after every PL configuration)
mwr -force 0x43C0000C 0x1          ;# CTRL b0 icap_ready: nothing runs before this
after 4;  mwr -force 0x43C0000C 0x7
after 60; mwr -force 0x43C0000C 0x1   ;# back to the base value (do not leave 0x7)
mrd -force 0x43C00010              ;# b0 synced, b16 golden initialised
```

Every later CTRL write must keep bit 0 set (a bare `0x10` acknowledge stops
the scan). In board scripts, `source lib.tcl` and use its `board_up`, `inject`,
`cc`, `freeze`/`thaw`, `readframe`. Register map, programming model, generics,
clocking and limits: the TRM.

## Building

One Vivado project (`vivado/scrubber2025/`), one build script, and shell
drivers that produce the configurations by **editing the RTL defaults with
`sed`** and restoring them afterwards. Details and caveats in
`vivado/README.md`.

| Configuration | How | Output |
|---|---|---|
| whatever the tree holds | `$VIVADO/vivado -mode batch -source rebuild_force.tcl` (in `vivado/`) | `vivado/scrubber2025/scrubber2025.runs/impl_1/scrubber_injection_wrapper.bit` |
| matrix S2G64 / S4G64 / S4G128 / "wd off" | `vivado/matrix.sh "S:G:WD" …` — edits `subgroups_per_group_c`, `max_frames_per_group_c` (package) and the `wd_timeout_cycles` default, builds, then runs the board suite | `campaign/2026-09-03_matrix/<config>/` (`.bit`, `timing.rpt`, `util.rpt`, logs) |
| night builds test / prod / s4g64 | `vivado/build_night.sh` — test as is; prod flips the `TEST_MODE_G` default to false; s4g64 sets `subgroups_per_group_c` to 4 | `bitstream/night_<name>.bit` (build logs in `/tmp`, no reports archived) |
| `.ll` / `.ebd` for a night build | `vivado/map_build.sh <test|prod|s4g64>` | `/tmp/map_<name>/` (not persistent) |

The tracked XDC carries ILA debug-core constraints; the drivers strip them
before a non-ILA build and restore the file at the end. A plain
`rebuild_force.tcl` on the tracked XDC fails with `Chipscope 16-213`.
HEAD carries `mark_debug` attributes added on 2026-11-23, so a build from it
will not reproduce the archived utilisation exactly.

## Running

```bash
cd sim/core_tb && ./run_matrix.sh                  # bench, all (S,G) configs
cd campaign/2026-11-23_audit/repro && ./run_all.sh # per-commit audit scenarios (~10 min)
cd vivado && $VIVADO/xsdb campaign_v2.tcl          # 150 vectors, v2 verdict
$VIVADO/xsdb campaign_v3.tcl                       # v2 + re-program after a failed vector
```

`campaign_v2.tcl` / `campaign_v3.tcl` are the campaigns behind the current
figures; `selfupset_sup.tcl` and `sup_known.tcl` are the host-side supervisor
runs. Before trusting a result read FINDINGS §20.4: several verdicts cannot
fail (no landing check in `replay.tcl`, no scan-alive check in
`campaign_honest.tcl`).

## Data provenance

The CERN 2018 / GSI 2019 upset analysis lives in the separate `fpgaCern`
repository (`~/Unipi/fpgaCern`), which is not part of this one; the thesis
figures regenerate from its `temp/*/UPSETS.csv` via `docs/cernfigs_pro.py`,
and `vivado/gen_replay.py` and the coverage model read the same files. The
CERN file fits the XC7Z020 frame count (10,009); the GSI file has 32,969
frames, which identifies an XC7Z045 / XC7Z035 die (FINDINGS §21.5).
