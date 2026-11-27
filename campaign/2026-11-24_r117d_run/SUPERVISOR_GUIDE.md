# Supervisor guide — r117d unattended run (self-contained)

You are checking on an unattended silicon test run. You have no other context; everything you need is here.
Budget: one check should cost a handful of commands. **Start with `./status.sh`.** If all is healthy, append one line
to `NOTES.md` and leave. Do not "improve" anything.

## 1. What and where
- Project: internal configuration-memory scrubber for a Zynq-7000 (Zybo Z7-10) tested by fault injection through an
  AXI injector, driven by xsdb/Tcl over JTAG. One board, on this PC's USB (FTDI `0403:6010`).
- Worktree (the ONLY one to touch): `/home/jvra/Unipi/fpgaMaster-int`, branch `integ/rev1.17`.
- Run directory (everything of this run): `/home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-24_r117d_run/` (= `$RUN`).
  - `PLAN.md` pass criteria and falsifiers per step (written before launch) — read the step you are judging.
  - `steps.txt`, `driver.sh`, `steps/s*.sh` the driver; `fl.sh` one board step (`run` / `rb` / `ev`); `sup_block.tcl` (S5).
  - `progress.log` one line per event (START / DONE / FAIL / FAILED / INTERRUPTED / ATTENTION / JTAG …).
  - `state/<step>.DONE|.FAILED|.attempts`, `steplogs/<step>.a<k>.out` (stdout of attempt k), `driver.pid`.
  - `*.log` board logs (one per xsdb / readback run), `*_compare.txt` JTAG adjudications, `*.bin` readbacks, `lists/`.
  - `status.sh` (state on one screen), `stop.sh`, `resume.sh`, `summarise.py` (→ `RESULTS.md`), `NOTES.md` (yours).
- Harness (do not edit): `vivado/lib.tcl` (verdict layer), `vivado/hrun.sh`, `rb_cycle.sh`, `rb_event_cycle.sh`,
  `rb_compare.py`, the Tcl scripts named in `PLAN.md`. Bitstreams: `bitstream/r117d_test.bit`
  (sha256 `079b67a3…`), `bitstream/r117d_prod.bit` (`62f7ffdc…`); archives with `.msk/.ebd/.ll` in `builds/r117d_*`.
- Board lock: `/tmp/board.lock` contains `r117d_run` while the driver lives. Xilinx tools:
  `/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin`.
- Launched 2026-11-24 19:10:46 local (driver PID at launch 818360; `cat driver.pid` for the current one). S7 (soak) ends at 08:00 (epoch in `state/soak_end`), S8 a few minutes later.

## 2. Is it healthy? (`cd $RUN && ./status.sh`)
Healthy = `driver: ALIVE`, lock `r117d_run`, newest board log written < 3 min ago (< 6 min inside a 16-frame
event or a watchdog window; a JTAG readback writes nothing for ~60–90 s), rows growing, verdicts mostly the expected
ones, no new `ATTENTION` in `progress.log`. The PC may be loaded by other jobs (a compile ran at launch): the pace
can be 1.5× slower than the table — slow is not broken.

| step | board logs | row prefix, expected pace | normal verdicts | est. duration |
|---|---|---|---|---|
| S1_stratB | `S1_01_stratB_r117d_test_from<n>.log`, `S1_02_rb_after_stratB*` | `VL,` one row per 4–9 s, 204 rows | PASS, SHAM_OK, CTRL_OK, REFUSED (4), NOTLANDED (≤ 4, kind neg_masked) | 15–25 min |
| S2_capacity | `S2_0[123]_capacity_rep*.log`, `S2_04_cap_pos_jtag*`, `S2_05_capE/G_p0_jtag*` | `VLE,` + `RPL,` 11 per repeat, 10–45 s each | CORRECTED ×9; **FAILED for capE_p0 and capG_p0 is the expected result** | 20–30 min |
| S3_watchdog | `S3_0[12]_wd_screen*.log`, `S3_03_wd_test*.log`, `S3_04_rb_after_wd*` | `SCR n` one per ~3 s (a `STALL` row ~20 s); `WD,` one per 20–30 s, 7 per bit | SCR: ALIVE, a few STALL; WD: WD_RECOVERED / WD_FIRED_NOT_RECOVERED / NO_WD (all three are results), WD_QUIET for sham/ctrl | 45–75 min |
| S4_replay | `S4_01_replay_S2_r117d_test_from<n>.log`, `S4_02_rb_after_replay*`, `S4_03_replay_jtag20*` | `VLE,` + `RPL,` one per 12–25 s, 300 events; `# n events:` every 25 | CORRECTED for `_p1`, FAILED for `_p0` (then a reprogram line) | 1.4–2.1 h |
| S5_selfupset | `S5_sup_b<kkk>.log` (a new block after every fatal), `S5_rb_b<kkk>*` | `VLS,` one per 14–25 s, 500 trials (idx column is global) | ALIVE_HEALED, SHAM_OK, CTRL_OK; DEAD / BLIND are results (each followed by a ~90 s JTAG baseline) | 2.5–4.5 h |
| S6_prodA | `S6_01_stratA_r117d_prod_from<n>.log` (no JTAG: prod build) | as S1 | as S1 | 15–25 min |
| S7_soak | `S7_soak_b<kk>_r117d_test.log`, `S7_soak_b<kk>_rb*` | `SOAK,` one line per 40 injections (1–3 min); `VL,` rows only for unexpected / reprog rows | tally PASS / SHAM_OK / CTRL_OK / REFUSED / NOTLANDED; no FAIL, no VOID | until 08:00, 60-min blocks |
| S8_final | `S8_01_rb_final*`, `S8_02_idle30*`, `RESULTS.md`, a commit | — | JTAG 0 bits, IDLE_QUIET | 5 min |

Verdict vocabulary (never re-classify): PASS / FAIL (single vector), CORRECTED / FAILED (event) count only when
`planted=yes`. **NOTLANDED** = the upset did not land as asked; with a `#   landing mismatch frame …` line it is an
**injector mis-plant** — its own class, never a scrubber failure and never a pass. **REFUSED** = injector guard
(columns 19–24). **VOID** = bench problem (stale AXI, JTAG recovery, dirty baseline, dead scan before the trial).
A JTAG adjudication line reads `vs bitstream under .msk: 0 differing bits in 0 frames` + `rb_compare rc=0`.
`./summarise.py | less` gives the tables at any time (read-only).

## 3. Known failure modes — how to recognise, exact recovery
Golden rule: **never run a board command while the driver is alive** (hrun.sh kills hw_server/xsdb when it starts).
To intervene: `./stop.sh` → do the thing → `./resume.sh`. `stop.sh` does not consume one of the step's two attempts.

1. **DAP wedge** (JTAG debug port stuck). Signature in the newest log: `DAP wedged - recovering`,
   `JTAG: mrd failed (…)`, `JTAG: hard recovery`, `board_up: AXI access failed`. lib.tcl recovers by itself; the
   affected row is VOID (`jtag_recovery`) and the run goes on → **no action** if rows keep coming.
   Not recovered = `board_up: DAP did not recover` / `no targets found` / the log silent > 6 min while xsdb lives:
   `./stop.sh; lsusb | grep 0403:6010` (the cable must be listed; if not, nothing can be done remotely: note it and
   stop). Then `./fl.sh run N_$(date +%H%M)_timeline r117d_test r117_timeline.tcl 9` → the log must show
   `init=1` on its first `t=` line. Then `./resume.sh`.
2. **VOID storm from stale AXI.** Signature: many consecutive rows with verdict VOID and `axi_pre:far_wr+ctrl_rb+us_stuck`
   (or `us_jump`) in the void column, each followed by `# verdict layer: reprogramming after VOID`. A handful of
   VOID rows is tolerable; **> 5 % of the step's rows or > 10 in a row** is a storm:
   `./stop.sh; sleep 10; ./resume.sh` (kills hw_server, the step reprograms and continues after the last logged row;
   the VOID rows stay VOID and are reported as such). If the storm returns twice, let the driver's two-attempt rule
   mark the step FAILED and go on; write why in `NOTES.md`.
3. **Injector mis-plant leaving garbage in live logic.** Signature: `#   landing mismatch frame XXXXXX: expected {…}
   got {… many words}` then rows VOID `dirty_baseline` / `scan_dead_pre`, `init=0` or `drops=` > 0 in a `POSTEV` /
   `final:` line. In S1 / S4 / S6 / S7 the scripts reprogram by themselves after the next FAIL / VOID row → no action.
   In an `ev` block (`S2_04`, `S2_05`, `S4_03`: events run without reprogram, then JTAG) the rest of that block is
   spoiled and its JTAG compare shows many bits: that is an injector event, **not** a scrubber result — record it in
   `NOTES.md` with the log line; do not re-run during the run (optional by hand at the end, new log name).
4. **Scrubber not initialising.** Signature: `init=0` in `pre:` / `final:` lines right after a program, every row VOID
   `scan_dead_pre`, steps failing at once. `./stop.sh`, then
   `./fl.sh run N_$(date +%H%M)_timeline r117d_test r117_timeline.tcl 9` (expect `t=  ~20 ms … init=1`) and
   `./fl.sh rb N_$(date +%H%M)_rb r117d_test` (expect `0 differing bits`, rc 0). Both fine → `./resume.sh`.
   Still `init=0`: check `sha256sum ../../bitstream/r117d_test.bit` starts `079b67a3`; try once more; if it persists,
   leave the board alone, write the evidence in `NOTES.md`, do NOT resume (no rebuilds, no other bitstreams).
5. **Driver dead** (`driver: NOT RUNNING`, no `ALL STEPS VISITED` line in `progress.log`, no `STOP` file you made):
   `./resume.sh`. It continues at the first step without a marker; S1/S4/S5/S6/S7 continue after their last row/block.
6. **Board lock stale.** `/tmp/board.lock` holds a step name (not `r117d_run`) and no xsdb / hw_server / vivado
   runs: `./resume.sh` removes it and starts. If it holds `r117d_run` and the driver is dead: `./resume.sh` too.
   If JTAG tools are running under a lock you do not recognise: someone else has the board — do nothing, note it.
7. **PC rebooted** (uptime small, `/tmp/board.lock` gone, driver dead): `./resume.sh` (every step reprograms the FPGA).
8. **A step FAILED twice**: the driver has already moved on. Write in `NOTES.md`: step, the last lines of
   `steplogs/<step>.a1.out` / `.a2.out`, and the signature you saw. Do not delete markers to force a third try
   unless the cause was external and is gone (reboot, cable) — then `rm state/<step>.FAILED state/<step>.attempts`
   before `./resume.sh`, and say so in `NOTES.md`.
9. **JTAG readback did not complete** (`ATTENTION JTAG …: no readback`, `PREP FAILED` in the log): the step goes
   on without that adjudication; note it. If it happens three times in a row, treat as (1).
10. **S5 running long**: it has its own 4.5 h budget and then ends with a partial trial count — fine.
    **Cut the soak early** (e.g. to hand the board over): `date +%s > state/soak_end` → S7 ends after the current
    block, S8 runs. Immediate: `./stop.sh; date +%s > state/soak_end; ./resume.sh`.

## 4. Hard rules
- PLAIN planting only (`fl.sh` exports `RBE_PLANT=plain`; `replay.tcl … plain`). Never frozen planting.
- Never a guard-disabled build; only `r117d_test` / `r117d_prod` from `bitstream/`.
- No RTL edits, no Vivado builds, no edits to harness scripts, `docs/`, FINDINGS or other worktrees.
- No `git push`. Commit only on `integ/rev1.17`, only this directory, with `git add -f`.
- No edits outside `$RUN` — and inside it only: append to `NOTES.md`, markers as described in 3.8, `state/soak_end`.
- A step that fails twice is FAILED: move on and record why. Do not loop on one step.
- Mis-plants, REFUSED, VOID are never passes and never scrubber failures. Do not edit logs. Do not re-run a step
  to get a nicer number; a re-run for a bench reason gets a new log name and a line in `NOTES.md`.
- If something unexplained looks like a real scrubber failure (a planted row FAIL, an `ALIVE_UNHEALED`, residual
  JTAG bits nobody planted): **do not stop the run**; copy the row / compare line into `NOTES.md` under "possible
  falsifier" with the log name. The run continues; a human decides.

## 5. Each check: what to write
Append to `NOTES.md` (create if missing): `HH:MM — step X running/finished, rows n, verdict tally, ATTENTION lines new: …,
action: none | <what you did and why>`. Optional progress commit:
`cd /home/jvra/Unipi/fpgaMaster-int && git add -f campaign/2026-11-24_r117d_run && git commit -q -m "r117d run: progress HH:MM"`.

## 6. End of run (after 08:00, `progress.log` says `ALL STEPS VISITED`)
S8 does the procedure by itself; verify, and do by hand whatever is missing:
1. `./status.sh`: driver not running, lock `none`, 0 xsdb / hw_server. If the driver is still in S7 after 08:15:
   `./stop.sh; date +%s > state/soak_end; ./resume.sh` and wait for S8 (≈ 5 min).
2. Board left on `r117d_test`, JTAG-verified clean: `S8_01_rb_final_r117d_test_compare.txt` says `0 differing bits`
   and `rb_compare rc=0`, `S8_02_idle30…log` ends `verdict=IDLE_QUIET`. If S8 is missing / FAILED:
   `ATT=9 bash steps/s8_final.sh` (driver stopped); it programs, reads back, idles, summarises, commits.
3. `python3 summarise.py > RESULTS.md` (again, if you changed anything), read it against `PLAN.md`, and add a short
   "Verdict per step" paragraph at the end of `NOTES.md` (pass / fail / not evidence, with the numbers; mis-plants,
   VOID and excluded events as their own counts).
4. `pgrep -x xsdb; pgrep -x hw_server` → nothing (`pkill -x xsdb; pkill -x hw_server` otherwise); `ls /tmp/board.lock` → absent.
5. `cd /home/jvra/Unipi/fpgaMaster-int && git status --short | head; git add -f campaign/2026-11-24_r117d_run &&
   git commit -q -m "r117d unattended run: final logs, RESULTS.md, NOTES.md"` on `integ/rev1.17`. No push.
