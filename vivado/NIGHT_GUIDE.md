# NIGHT GUIDE — 2026-09-04 unattended test run (read fully before acting)

You are supervising an FPGA test campaign on a Zybo Z7-10 (Zynq xc7z010)
that runs on this machine. Shell access: use the shell tool (Desktop
Commander `start_process`, or `mcp__workspace__bash`). Every command is
independent; use absolute paths. Keep each check short.

## Layout
- Repo: `/home/jvra/Unipi/fpgaMaster` (branch `feature/param-2d-hardening`, mirror remote `backup`).
- Scripts: `/home/jvra/Unipi/fpgaMaster/vivado/` (Tcl for `xsdb`, bash drivers).
- Vivado tools: `/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin/{vivado,xsdb,hw_server}`.
- Night logs: `/home/jvra/Unipi/fpgaMaster/campaign/2026-09-04_night/<step>.log`.
- Driver progress: `/tmp/night.log` (lines `=== <step> HH:MM` and `--- <step> finished`).
- Step list: `vivado/night_steps.txt` (name, bitstream tag, script, args). Run one step:
  `cd /home/jvra/Unipi/fpgaMaster/vivado && ./step.sh <name> <bit> <script> [args]`.
  Resume from step N: `./night_resume.sh N` (N = 1-based line number).
- Bitstreams: `bitstream/night_test.bit`, `night_prod.bit`, `night_s4g64.bit`.
- Board lock: `/tmp/board.lock` contains the step currently using the board. Never
  start a board script while it exists and its owner process is alive.
- Notes file (append, with timestamps): `campaign/2026-09-04_night/GUIDE_NOTES.md`.
- Results summary: `python3 /home/jvra/Unipi/fpgaMaster/vivado/night_report.py`.
- Background context: `campaign/2026-09-01_validation/FINDINGS.md` (sections 11–18) and
  `REVIEW_2026-09-03.md`.

## What each step should look like while healthy
| step | log | healthy = |
|---|---|---|
| 02/03/08 campaign_v2 | `CSV,` rows | row count grows ~1 per 5 s; last field (PASS) mostly 1; `rejected` (field 15) = 0 |
| 04 w091b | lines starting `0x` | finishes in ~1 min |
| 05 supervised | `CSV,` rows | grows ~1 per 3–15 s; verdict field mostly `alive` |
| 06/07 replay | `CSV,CERN`/`CSV,GSI` rows | grows ~1 per 8 s; `# N events, model agreement` lines |
| 09 soak | `CSV,` every 40 injections (~1/min) | `CANARY ALARM` lines are events to note, not failures of the run |
| 10 ila13 | `10_rebuild.log`, `10_ila13.log`, `10_hunt.log` | build ~8 min then `iter N:` lines every ~40 s |

## Check procedure (every run)
1. `tail -5 /tmp/night.log`; `pgrep -fa "night.sh|night_resume.sh|step.sh" | grep -v pgrep`;
   `pgrep -c xsdb`; `date +%H:%M`.
2. Identify the current step and its log. Count progress lines. Compare with the
   previous check recorded in `/tmp/night_guard_state` (write `step count HH:MM` there
   after each check).
3. Stalled = same step, same count as the previous check ≥ 25 minutes ago, and not
   step 10's build phase (~8 min) and not a soak between CSV lines (~1 min).
   Also look for repeated `JTAG: hard recovery` (≥ 3 within 5 min) = the board is
   wedged in a loop.
4. If stalled or wedged: `pkill -x xsdb; pkill -x hw_server` — the driver moves to
   the next step by itself. Note it. If the step matters (02, 03, 05, 07) and time
   allows, re-run it later via `./step.sh` when the board is free.
5. If no driver process is alive and `/tmp/night.log` has no `NIGHT DONE`: find the
   last `===` step, and run `./night_resume.sh <index of the NEXT step>` in the
   background with `nohup ... &`.
6. Append a 2–4 line note to GUIDE_NOTES.md: time, step, progress, action taken.
7. Do NOT modify RTL during the night driver. Script/vector fixes are fine but
   only between steps (board free) and only if a step is clearly broken.

## When `NIGHT DONE` appears (or after 05:30) — organize
1. Run `night_report.py`; paste its output into GUIDE_NOTES.md.
2. Apply this decision table and build a follow-up queue in
   `vivado/followup_steps.txt` (same format as night_steps.txt):
   - prod campaign (03) PASS < 148 → queue `03b_prod_rerun prod campaign_v2.tcl 150 prod2`.
   - any campaign row with detected=1 and exact=0 (silent mis-correction) → queue a
     re-test of those exact vectors 3× with readback: write `vivado/miscorr_vectors.tcl`
     (`set VEC {{far word mask single} ...}`), and a copy of campaign_v2.tcl that sources it
     (`sed 's#campaign_vectors_reachable.tcl#miscorr_vectors.tcl#'`), queue it with N = 3×count.
   - supervised (05): if any verdict != alive had alarm_ms > 2000 or recover_ms < 0 → note;
     queue `05b_supervised test selfupset_sup.tcl 200` for a second sample.
   - replay S4 (07) failures → extract their names, build `replay_events_S4_fail.tcl`
     containing only those events (from `replay_events_S4.tcl`) and queue
     `07b test/s4g64 replay.tcl 4 ...` (replay.tcl sources replay_events_S<S>.tcl — copy the
     failing subset over a temporary file `replay_events_S9.tcl` and call with S=9? NO: S is
     used for the subgroup math. Instead: copy replay.tcl to replay_sub.tcl and change the
     `source` line to the subset file; call with S=4).
   - soak (09) alarms > 0 → queue `09b test soak.tcl 60`.
   - cern0 (10) not captured in 25 → queue `10b - ILA` (re-runs ./hunt13.sh via step.sh ILA
     rebuilds; cheaper: run `./hunt13.sh 25` directly with the ILA bitstream:
     `cp bitstream/scrubber_injection_wrapper.bit` is already the ILA one after step 10).
     If captured → analyze `/tmp/ila_cern0_fail.csv` with python (columns are probe names;
     print transitions of handler state, sm_last_a, sg_first_a, fifo flags, alg_dbg,
     start_error_correction, alg_icap_req_i) and write what the handler did in the last
     41 µs of the write-less episode into GUIDE_NOTES.md.
   - `0x00091B` (04): if the bit lands and is never detected, queue nothing; record it as a
     frame the scrubber's attribution misses (column 18 = start column) for the morning.
3. Run the queue: `nohup ./night_resume.sh 1` won't work for a different file — instead
   loop: `while read n b s a; do ./step.sh $n $b $s $a; done < followup_steps.txt` in the
   background (`nohup bash -c '...' &`), and record it.

## Fixes you may make unattended (06:00–12:30)
- Script and vector-list fixes: yes.
- RTL: only small, well-scoped changes with a clear cause from the logs (e.g. a stuck
  state visible in an ILA capture), and only if ALL of: the closed-loop bench passes
  (`cd sim/core_tb && ./build.sh | grep "ALL CHECKS PASSED"`), a build completes
  (`cd vivado && vivado -mode batch -source rebuild_force.tcl`, after stripping debug
  lines from the XDC as step.sh does, then restore the XDC), and the change is
  committed with a message explaining the evidence. If any of those fails, `git checkout`
  the change and note why.
- Always append what you did and why to GUIDE_NOTES.md.

## Final wrap-up (12:45)
1. `night_report.py` + follow-up logs → write `campaign/2026-09-01_validation/FINDINGS.md`
   section 19 "Night run 2026-09-04": one table per campaign (n, detected, exact restore,
   PASS, hw correction latency median/max), the production-build verdict, supervisor alarm
   and recovery medians, replay S2/S4 totals and disagreements, soak totals, cern0 ILA
   outcome, `0x00091B` outcome, and a short "what changed / what is still open" list.
2. `cd /home/jvra/Unipi/fpgaMaster && git add -A && git commit -m "night run 2026-09-04: <summary>" && git push backup --all`.
3. Copy `campaign/2026-09-01_validation/FINDINGS.md` and `campaign/2026-09-04_night/GUIDE_NOTES.md`
   to `/mnt/HDDRStorage/backup/project/`.
4. Leave the board idle: `pkill -x xsdb; pkill -x hw_server`.
