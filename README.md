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

## Status (2026-11-27, Rev. 1.19d)

`main` holds the current design, Rev. 1.19d (the 1.17–1.19 work is merged). The latest
summary of results is `docs/progress_report_2026-11-27.pdf` (source `.tex` beside it);
the full record-run results are in `campaign/2026-11-26_r119d_run/RESULTS.md`.

What changed since the September builds:

| Rev. | Change |
|---|---|
| 1.19d | Fabric canary (plants a known bit ~1/s; 2 consecutive misses raise `SELF_FAULT`); watchdog armed only after the host first enables the scrubber |
| 1.18e | `HEARTBEAT` and `SELF_FAULT` routed to the PS (EMIO GPIO bits 0–1, IRQ 61) |
| 1.18 | Watchdog hardened: edge-based progress, bounded injector hold-off, 21.5 s absolute limit, escalation to a sticky `wd_unrecoverable` flag, triplicated state |
| 1.17 | Watchdog in the netlist; parity-exit, end-of-range, mark-and-skip, syndrome-consistency veto, check-bit decode and hit-storm fixes |

Record run on Rev. 1.19d (Zybo Z7-10, fault injection with JTAG-readback adjudication,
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
  (38 s) and never escalates; the PS pins still catch the hang. Fix in progress (Rev. 1.20).
- Hit-storm flag: a deliberate burst cannot reach its threshold (one episode per 64-frame group),
  so the threshold is not demonstrated; a revised counting rule is in progress (Rev. 1.20).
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
- Open: the Rev. 1.20 fixes above; a larger PS-supervised block; boot from SD (the PL image is
  loaded into DDR over JTAG).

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
