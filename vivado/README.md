# `vivado/` — build, instrumentation and silicon-campaign scripts

193 tracked Tcl scripts accumulated across the 2026 revival, plus shell and
Python drivers. Most are one-shot probes kept as evidence of how a result was
obtained; this index marks the ones that are still the **current** way to do
something. Everything runs headless. Working branch:
`feature/param-2d-hardening` (see the top-level `README.md`).

**Status 2026-11-23.** Several results produced with these scripts were
withdrawn or re-qualified today — `campaign/2026-09-01_validation/FINDINGS.md`
§20 and `campaign/2026-11-23_audit/METHODS_AUDIT.md`. Where a script's verdict
cannot fail, the table says so.

**Status 2026-11-24.** A verdict layer for `lib.tcl` (`vl_*`), JTAG readback
scripts (`rb_*`) and a build archiver were added on 23-24 November (first
checkpoint `4d049a6`, unreviewed, still being edited); see
`campaign/2026-11-23_harness/README.md`. Their results have not been reviewed
and they are not described in the tables below. No silicon re-run of a
withdrawn result has taken place. The coverage model that replaces the
99.80 % / 100 % headline is `campaign/2026-09-01_validation/coverage_v2.py`
(FINDINGS §21); it uses no script of this directory and no board.

```
VIVADO=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin      # the author's install; adjust
$VIVADO/vivado -mode batch -source <script>.tcl              # build / netlist scripts
$VIVADO/xsdb   <script>.tcl                                  # board scripts
```

Tool versions from the logs: Vivado v2025.2 (64-bit), `hw_server` v2025.2
(build Oct 28 2025). The shell drivers hard-code the path above and
`/home/jvra/Unipi/fpgaMaster`; most Tcl scripts hard-code the latter.

## Building a configuration

There is one project (`scrubber2025/`) and one build script. The
configurations are not selected by top-level generics: the drivers **edit the
RTL defaults with `sed`**, build, and restore the files.

| Script | What it actually does |
|---|---|
| `rebuild_force.tcl` | **The** build. Opens the project, sets `-shreg_min_size 999` on the wrapper's out-of-context run (no SRLs in the core), resets that run and `synth_1` (otherwise RTL edits are silently cached), runs implementation to a bitstream: `scrubber2025/scrubber2025.runs/impl_1/scrubber_injection_wrapper.bit`. |
| `rebuild_addpkg.tcl` / `rebuild_addpchk.tcl` | Same, but first `add_files` a newly created source. Needed once per new RTL file. |
| `matrix.sh "S:G:WD" …` | Per argument: `sed` the package constants `subgroups_per_group_c` and `max_frames_per_group_c` (`rtl/v1.8/scrubber_ip_pkg.vhd`) and the default of `wd_timeout_cycles` (`rtl/v1.8/scrubber_ip.vhd`); strip the ILA constraints from the XDC; `rebuild_force.tcl`; copy `timing.rpt`, `util.rpt`, `wns.txt` and the `.bit` to `campaign/2026-09-03_matrix/S<S>G<G>[_wdoff]/`; **overwrite `bitstream/scrubber_injection_wrapper.bit`**; then run `period3.tcl`, `campaign_honest.tcl`, `campaign_conc_S.tcl` on the board. Restores the constants and the XDC on exit. `matrix_report.py` makes `MATRIX.md`. |
| `build_night.sh` | The three bitstreams of the 2026-09-04 night run: `test` (tree as is), `prod` (`sed` the `TEST_MODE_G` default in `rtl/v1.8/scrubber_wrapper.vhd` from true to false), `s4g64` (`subgroups_per_group_c` → 4). Output `bitstream/night_<name>.bit`. Build logs go to `/tmp/build_<name>.log`; **no timing or utilisation report is archived**. |
| `map_build.sh <test|prod|s4g64>` | Rebuilds that variant without the board, compares the bitstream with `bitstream/night_<name>.bit`, and writes its `.ll` / `.ebd` to `/tmp/map_<name>/` (lost at reboot). |
| `synth_only.tcl` | Synthesis only. Use before an `insert_ila*` run (which needs a current `synth_1` netlist). |
| `export_bd.tcl` | Re-exports the block design to `vivado/scrubber_injection_bd.tcl` (this directory). Run after any BD change. |

Caveats:

- **The tracked XDC is the ILA one**
  (`scrubber2025/scrubber2025.srcs/constrs_1/new/scrubber_injection_wrapper.xdc`).
  A plain `rebuild_force.tcl` fails with `Chipscope 16-213 unconnected
  channels`. The three drivers above write a copy without the lines matching
  `mark_debug|dbg_hub|create_debug|connect_debug|set_property C_CLK|probe`
  and put the original back from `/tmp/xdc.*.bak` at the end; a crash in
  between leaves the tracked XDC stripped and the RTL defaults edited — check
  `git diff` after an aborted run.
- `GOLDEN_PARITY_G = false` and `tmr_enable = false` variants have no script
  (no script in this directory references either; how
  `bitstream/scrubber_injection_wrapper_goff.bit` was built is not recorded).
- The "wd off" configuration (`WD = 0`) is functionally the same design as
  the default: the watchdog counter cannot reach its 2^28 timeout and
  synthesis removes it in both (FINDINGS §20.3).
- No log records the bitstream hash or the git revision it ran on, and
  `bitstream/scrubber_injection_wrapper.bit` — the default of `lib.tcl` — is
  overwritten by `matrix.sh` and by the night-run step runner. Today it is
  byte-identical to `bitstream/night_s4g64.bit` (same md5).
- The ILA bitstreams of 2026-11-23 named `*_noguard_scratch` were built from a
  scratch copy with the injector guard removed, not from the tracked RTL.

## Board scripts — current

| Script | Purpose |
|---|---|
| `lib.tcl` | **Source this in every board script.** DAP recovery, `board_up`, hand-off-asserting `freeze`/`thaw`, CTRL-preserving capture ack `cc` (a bare ack silently drops HOLD and `icap_ready`), request-then-start `inject`, `readframe`, `live`/`livestr`, recovery-word readers. Its header comments on the CTRL bits (b0 "enable", b1 "start", b2 "reset") and on CAPFLAGS b1 ("capture held") are wrong; the code is right: b0 `icap_ready`, b1 request, b2 start, and CAPFLAGS b1 is ECCERROR. The TRM register tables are authoritative. |
| `ila_prog_only.tcl` | Program the FPGA + `ps7_init` + devcfg, **without** starting the scrubber (so an ILA can be armed first). |
| `campaign_v2.tcl` | The campaign behind the current figures: 150 vectors of `campaign_vectors_reachable.tcl`; verdict = detected (capture at FAR + 2) ∧ not re-captured ∧ no golden re-init ∧ injector readback of the frame unchanged ∧ not refused by the guard; logs the hardware latencies (`hw_det_us`, `hw_cor_us`). "No watchdog fire" in its verdict is vacuous. The readback is the injector's own, one frame. |
| `campaign_v3.tcl` | v2 plus a re-program after a failed vector (`START` argument, `reprog` column). Written during the night run to separate one fatal vector from those that follow it; its pass rates are post hoc. |
| `campaign_honest.tcl` | The Rev 1.10–1.12 campaign (matrix). Verdict = detected ∧ not re-captured in 0.8 s ∧ no golden re-init. No readback and no scan-alive check: a scrubber that stops after the first capture passes. Superseded by v2/v3. |
| `gen_vectors.py` | Emits `campaign_vectors_reachable.tcl` from the per-column minor table (fixed seed 20260903; columns 19–24, bottom 43–55 and the last two minors of every column excluded). It has no readback-mask filter: two of the 150 vectors address positions that are not configuration cells. **Do not use `campaign_vectors.tcl`** (39 % unreachable). |
| `guardtest.tcl` | Injector FAR guard (Rev 1.15): invalid and dynamic-column FARs refused, a valid one accepted. |
| `landcheck.tcl` | Does an injected bit change on readback? (the two "non-landers"). |
| `selfupset_sup.tcl`, `selfupset_sup_prod.tcl`, `selfupset_sup_s4g64.tcl` | Host-side supervisor emulation: heartbeat 60 ms + canary 300 ms, then re-program. Per-listed-bit fatal rates. Known defects (METHODS_AUDIT): an "alive" target is re-injected unobserved; 2.5 s window; no sham arm. |
| `sup_known.tcl` / `sup_known_merge.py` | Directed supervisor trials on named bits, fresh board per trial; merge of all `*sup_known*.log`. |
| `selfupset_ebd.py` / `selfupset.tcl` | Target lists from the `.ebd` aligned via the `.ll`. **As committed, the script indexes the `.ebd` one frame early** (the file has a leading 101-word pad frame) and skips the interconnect columns without flip-flop anchors (22, 25, 34, 39, 42, 46, 49): every `selfupset_targets*.tcl.out` list is shifted by one frame, and the test list was built from the 3 September matrix bitstream (FINDINGS §20.5). A corrected version is in progress. |
| `gen_replay.py` / `replay.tcl` | Beam-event replay, `replay.tcl S maxEvents [start]`. **No landing check, no scan-alive check, no readback**, and the hand-off's return value is ignored: an event that was never planted passes. Results withdrawn pending a rewrite (FINDINGS §20.4). Reads the beam CSVs from `~/Unipi/fpgaCern/temp`. |
| `soak.tcl` | Cycles the 150 vectors with a canary every 40. A supervisor exercise, not an endurance test. |
| `loop401405.tcl` | Diagnostics of the prod self-upset loop bit `0x401405 w66 b3`. |
| `campaign_conc.tcl` / `campaign_conc_S.tcl` | Concurrency-capacity sets (FINDINGS §14–15). The cases that fail are real (frames stay dirty); the cases that pass have no landing check. On Rev ≥ 1.13 mark-and-skip masks the captures the verdict counts. |
| `multi.tcl` | Plant N upsets with one hand-off each (thaw into HOLD between them). |
| `thaw_char.tcl` / `period3.tcl` | Post-thaw recovery and scan-period bound. |
| `cern0.tcl`, `cern0_rb.tcl`, `cern0_rate.tcl` | Reproducer of the four-frame same-column failure (bottom column 19). On a Rev 1.15 bitstream the guard refuses column 19, so they plant nothing (`rej=2 NOLAND`); the 2026-11-23 capture used guard-less scratch builds. |
| `injmap2.tcl` / `injmap3.tcl` | Map which FAR columns are injectable (`injmap3` also runs no-injection controls). |
| `midproof.tcl`, `midreach.tcl` | Freeze proof and mid-correction injection (FINDINGS §11). |
| `night.sh`, `step.sh`, `night_steps.txt`, `followup*_steps.txt`, `night_report.py` | Driver of the 2026-09-04 night run. `NIGHT_GUIDE.md` is the operator prompt for that night, not a reproduction guide. |

`readframe` (in `lib.tcl`) is a mask-0 injection: it **rewrites** the frame,
is refused in columns 19–24, and reads through the scrubber's own ICAP path.
It is not an independent readback. Only valid FARs: before Rev 1.15 an
invalid minor corrupted a neighbouring frame.

## Historical acceptance (August builds — superseded)

```
firstep.tcl          5/5 ok
stress.tcl           ok=28 stuck=0
final_campaign2.tcl  12/12 corrected, no recurrences
```

These scripts predate `lib.tcl` and the Rev 1.10 verdict.
`final_campaign2.tcl` per-injection lines can read `RECURRING!` as an artifact
(the script demands 900 ms of quiet inside a fixed 2.5 s window). `firstep.tcl`
is the reproducer of the 2026-09-01 watchdog/golden re-learn defect on the
bitstreams of that week; it says nothing about the current watchdog, which is
absent from every bitstream since.

## Instrumentation (ILA)

`insert_ila*.tcl` differ only in their probe set; each opens the current
`synth_1` netlist, creates a debug core, then implements. Run `synth_only.tcl`
first.

| Script | Probe set | What it established |
|---|---|---|
| `insert_ila.tcl` | correction chain (19 probes) | original correction bring-up |
| `insert_ila2/3.tcl` | Frame-ECC chain, qualified | FAR/pulse phase; frame attribution identity |
| `insert_ila4.tcl` | handler + controller + algorithm | correction-episode autopsy |
| `insert_ila5/6.tcl` | ICAP data streams; merge internals | the parity-merge phase race |
| `insert_ila7/8.tcl` | parity-calculator write port | pass coverage, poison/perr state |
| `insert_ila9.tcl` | merge read port + classification | merge correct, calc reads all-zero |
| `insert_ila10.tcl` | calc write **and** read ports | pass ends with calc identically zero → golden contained the error |
| `insert_ila12.tcl` | ICAP controller, hand-off, injector, both data buses | the frozen read-modify-write "corruption" is the AXI SRL FIFO (FINDINGS §18.6) |
| `insert_ila13.tcl`, `hunt13.sh` | handler state for the cern0 hunt | nothing: the guard refused every injection and seven probes were optimised away |
| `insert_ila14.tcl`, `ila_arm14.tcl`, `ila14_dump.tcl`, `c0hunt14.sh`, `c0_recover.tcl`, `ila14_events.py` | handler/algorithm events, probes kept by `mark_debug` | **the partial-view mis-correction**, one capture (`campaign/2026-11-23_ila/20_hunt_noguard_events_i1.csv`; decode with `python3 ila14_events.py <csv> 140`) |

## `/tmp` state the scripts depend on

None of it survives a reboot: `/tmp/xdc.*.bak` (XDC backups of the build
drivers), `/tmp/build_<name>.log`, `/tmp/map_<name>/`, `/tmp/selfupset/design.{ll,ebd}`
(read by `selfupset_ebd.py`), `/tmp/board.lock`, `/tmp/c0sync_*`, and several
inputs (`/tmp/rams.log`, `/tmp/census_frames.txt`, `/tmp/notseen.txt`) that no
script in the repository writes. Earlier capture scripts lived in `/tmp`; the
CSVs they produced are under `campaign/`.

## Recovery

| Symptom | Fix |
|---|---|
| `no targets found with "ARM*#0"` (DAP wedged) | `targets -set 1; rst -system` (`select_arm` in `lib.tcl`) |
| JTAG unresponsive after many sessions | `pkill -x hw_server`, then reprogram |
| RTL edits have no effect on silicon | you skipped `rebuild_force.tcl` — the OOC run was cached |
| `Chipscope 16-213 unconnected channels` | ILA constraints in `scrubber_injection_wrapper.xdc`; strip `create_debug*` / `connect_debug*` / `u_ila_0` / `dbg_hub` lines for a non-ILA build |
| Scan stops after a capture ack | the write dropped CTRL bit 0; use `cc` from `lib.tcl` |

## Historical probes

The remaining scripts (`diag*`, `census*`, `farmap*`, `collast*`, `wordsweep`,
`sync_test`, `twod_silicon`, `latency_campaign`, `silicon_validation`,
`big_campaign.tcl`, …) are the one-shot experiments behind specific results —
the measured column map, the column-last coverage hole, the 36/40 µs
correction latency of the August build, the syndrome XOR-accounting that
rehabilitated the injector. `big_campaign.tcl`'s "150/150" detected 2 of 150
and is withdrawn.
