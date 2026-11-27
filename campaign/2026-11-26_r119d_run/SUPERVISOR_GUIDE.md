# Supervisor guide — r119d (Rev. 1.19d) unattended record run (self-contained)

You are checking on an unattended silicon test run. You have no other context; everything you need is here.
No scheduled supervisor exists for this run: the driver carries itself (step time-outs, one retry, FAILED, next
step). If you are here, a human asked you to look. **Start with `./status.sh`.** If healthy, append one line to
`NOTES.md` and leave. Do not "improve" anything.

## 1. What and where
- Project: internal configuration-memory scrubber for a Zynq-7000 (Zybo Z7-10, xc7z010) tested by fault injection
  through an AXI injector, driven by xsdb/Tcl over JTAG. One board on this PC's USB (FTDI `0403:6010`).
  Rev. 1.19d adds an in-fabric **canary**: about once a second it plants one known bit (0x401B01 w48 b15) through the
  injector core and checks that the scrubber reports and corrects it with a quiet sweep after; two misses in a row
  (or no verdict for 8 s: dead-man) raise `canary_fail` → the SELF_FAULT pin. AXI: CTRL b15 enable, b16 load target,
  b17 page select at 0x1C (sub-page CTRL[9:8]), b14 ack clears; lib.tcl `canary status` / `canary_brief`.
- Worktree (the ONLY one to touch): `/home/jvra/Unipi/fpgaMaster-int`, branch `integ/rev1.17`.
- Run directory: `/home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-26_r119d_run/` (= `$RUN`).
  - `PLAN.md` pass criteria and falsifiers per step (written before launch) — read the step you are judging.
  - `steps.txt`, `driver.sh`, `steps/s*.sh` (+ `steps/common.sh`); `fl.sh` one board step (`run` / `rb` / `ev` /
    `canoff`); `canoff.tcl` (attach, canary off); `mklists.sh` + `lists/` (all lists, `SHA256SUMS`).
  - `progress.log` one line per event (START / DONE / FAIL / FAILED / INTERRUPTED / ATTENTION / JTAG …).
  - `state/<step>.DONE|.FAILED|.attempts`, `state/soak_end`, `steplogs/<step>.a<k>.out`, `driver.pid`.
  - `*.log` board logs, `*_compare.txt` JTAG adjudications, `*.bin` readbacks.
  - `status.sh`, `stop.sh`, `resume.sh`, `summarise.py` (→ `RESULTS.md`), `NOTES.md` (yours).
- Harness (do not edit): `vivado/lib.tcl`, `pins.tcl`, `pins_sup.tcl`, `campaign_v3.tcl`, `replay.tcl`, `wd_screen.tcl`,
  `wd_test.tcl`, `soak.tcl`, `hrun.sh`, `rb_cycle.sh`, `rb_event_cycle.sh`, `rb_compare.py`. Bitstreams:
  `bitstream/r119d_test.bit` (sha256 `9cde1411…`), `bitstream/r119d_prod.bit` (`63c93585…`); archives with
  `.msk/.ebd/.ll` in `builds/r119d_test_458d49d+dirty`, `builds/r119d_prod_a607a84+dirty`.
- Board lock: `/tmp/board.lock` holds `r119d_run` while the driver lives (shared with hrun.sh, which only honours
  that path). Xilinx tools: `/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin`.
- Launch time and PID: first lines of `progress.log` (`driver start (pid …)`); `cat driver.pid` for the current one.
  S7 (soak) ends at 08:00 on 2026-11-27 (epoch in `state/soak_end`), S8 a few minutes later.

## 2. Is it healthy? (`cd $RUN && ./status.sh`)
Healthy = `driver: ALIVE`, lock `r119d_run`, newest board log written < 3 min ago (< 6 min inside a watchdog
window of S3 or a 16-frame event; a JTAG readback writes nothing for ~60–120 s), rows growing, no new `ATTENTION`.
The PC runs other jobs (load 20–30 seen at launch): slow is not broken.

| step | board logs | row prefix, pace | normal verdicts | est. |
|---|---|---|---|---|
| S1_stratB | `S1_01_stratB_r119d_test_from<n>.log`, `S1_02_rb_after_stratB*` | `VL,` 4–9 s/row, 204 rows | PASS, SHAM_OK, CTRL_OK, REFUSED (4), NOTLANDED (≤ 4, neg_masked) | 15–25 min |
| S2_capacity | `S2_0[123]_capacity_rep*.log`, `S2_04_cap_pos_jtag*`, `S2_05_capE/G_p0_jtag*` | `VLE,` + `RPL,` 11 per repeat | CORRECTED ×9; **FAILED for capE_p0 / capG_p0 is expected** | 20–35 min |
| S3_watchdog | `S3_0[12]_wd_screen*.log`, `S3_03_wd_test*.log`, `S3_04_rb_after_wd*` | `SCR n` ~3 s (STALL rows ~20–50 s); `WD,` ~45 s each, 7 per bit | SCR ALIVE / some STALL; WD_RECOVERED / WD_UNRECOVERABLE (results), NO_WD (a finding), WD_QUIET (sham/ctrl) | 1.3–2.5 h |
| S4_replay | `S4_01_replay_S2_r119d_test_from<n>.log`, `S4_02_rb*`, `S4_03_replay_jtag20*` | `VLE,` + `RPL,` 12–25 s each, 300 | CORRECTED (`_p1`), FAILED (`_p0`, then a reprogram) | 1.4–2.3 h |
| S5_selfupset | `S5_sup_b<kkk>.log` (new block after every fatal / pin alarm), `S5_rb_b<kkk>*` | `VLS,` + `PSUP,` ~19 s per trial, 500 (idx global) | ALIVE_HEALED, SHAM_OK, CTRL_OK; DEAD / BLIND are results (then a ~90 s JTAG baseline) | 3–4.5 h (budget 5 h) |
| S6_prodA | `S6_01_stratA_r119d_prod_from<n>.log` (no JTAG on prod) | as S1 | as S1 | 15–25 min |
| S7_soak | `S7_soak_b<kk>_r119d_test.log`, `S7_soak_b<kk>_rb*` | `SOAK,` every 40 injections | PASS / SHAM_OK / CTRL_OK / REFUSED / NOTLANDED; no FAIL / VOID | to 08:00 |
| S8_final | `S8_01_rb_final*`, `S8_02_idle30*`, `RESULTS.md`, a commit | — | JTAG 0 bits, IDLE_QUIET | 5 min |

Canary signs of health: `canary end:` / `# canary` lines of campaign logs and the `can` / `can_end` columns of
S5 rows read `e1v1…f0c00/m0/PASS=1/n<growing>/t0/…` (enabled, valid, no fail, 0 consecutive misses, last PASS,
passes growing, misses total 0). In S5 fatal trials a MISS code (MISS_BUSY=12, MISS_TIMEOUT=2, MISS_NOTDETECTED=3,
…) and `f1` with `sf_src=can` are RESULTS (the canary caught a blind scrubber), not failures.
Verdict vocabulary (never re-classify): PASS / FAIL, CORRECTED / FAILED count only with `planted=yes`; NOTLANDED
(+ `landing mismatch` = injector mis-plant); REFUSED (guard); VOID (bench). JTAG clean reads
`vs bitstream under .msk: 0 differing bits in 0 frames` + `rb_compare rc=0`. `python3 summarise.py | less` any time.

## 3. Known failure modes — recognise, exact recovery
Golden rule: **never run a board command while the driver is alive** (hrun.sh kills hw_server / xsdb when it
starts). To intervene: `./stop.sh` → do the thing → `./resume.sh` (stop.sh does not consume an attempt).
1. **DAP wedge.** `DAP wedged - recovering`, `JTAG: hard recovery`, `board_up: AXI access failed` in the newest log:
   lib.tcl recovers; the row is VOID (`jtag_recovery`) → no action if rows keep coming. Not recovered (`DAP did not
   recover`, `no targets found`, log silent > 6 min with xsdb alive): `./stop.sh; lsusb | grep 0403:6010` (must be
   listed, else note it and stop), `./fl.sh run N_$(date +%H%M)_timeline r119d_test r117_timeline.tcl 9` (first
   `t=` line `init=1`), `./resume.sh`.
2. **VOID storm** (many VOID rows, `axi_pre:far_wr+ctrl_rb+us_stuck`, `# verdict layer: reprogramming after VOID`):
   > 5 % of a step's rows or > 10 in a row → `./stop.sh; sleep 10; ./resume.sh`. High host load makes VOIDs more
   likely (check `uptime`); S1 repeats itself once at lower load; other steps only flag it (ATTENTION).
   New in this run: void reason `raw_snap_torn` = the canary raw counter never settled around a raw read (should
   never happen); a few are harmless, many = note it in NOTES.md.
3. **Injector mis-plant** (`#   landing mismatch frame …`, then VOID dirty_baseline / scan_dead_pre, `init=0`):
   S1/S4/S6/S7 reprogram by themselves → no action. In an `ev` block (S2_04, S2_05, S4_03) the rest of the block
   and its JTAG compare are spoiled: an injector event, not a scrubber result → note it, do not re-run.
4. **Scrubber not initialising** (`init=0` after a program, every row VOID scan_dead_pre): `./stop.sh`,
   `./fl.sh run N_$(date +%H%M)_timeline r119d_test r117_timeline.tcl 9`, `./fl.sh rb N_$(date +%H%M)_rb r119d_test`
   (0 bits). Both fine → `./resume.sh`. Persisting: `sha256sum ../../bitstream/r119d_test.bit` must start
   `9cde1411`; else leave the board alone, write the evidence, do NOT resume.
5. **Canary-specific.**
   a. *Canary false alarm on a healthy board* (signature: SELF_FAULT pin / `sf_src=can` / `f1` in a sham / ctrl /
      control / ALIVE_HEALED row, or `canary end:` with `t>0` or `f1` after a clean S1 / S6 / S7 block): a
      falsifier — copy the row into NOTES.md under "possible falsifier"; do not stop the run.
   b. *Dead-man after every enable* (`cause_dead` = the second digit after `c` is 1, e.g. `c01`, last FOREIGN=7,
      passes 0): the 25 Nov r119_test signature (zero-syndrome artefact, fixed in 1.19d). If seen on r119d_test:
      check the bitstream sha (must be `9cde1411`); note it.
   c. *`canary target … refused by the FAR guard` / `no canary in this bitstream?`* in a log: wrong bitstream — check
      the sha as in 4.
   d. *JTAG compare with exactly one differing bit at 0x401B01 w48 b15*: the canary bit caught planted during an
      attach readback (rbcheck runs `canoff` first, so this should not happen) — not a scrubber failure; note it.
   e. *Canary target frame in a trial*: list B has one row and the replay list three events in 0x401B01; with the
      default canary_hw 0 the canary is suspended for those rows (normal verdicts expected).
6. **Driver dead** (`driver: NOT RUNNING`, no `ALL STEPS VISITED`, no STOP you made): `./resume.sh`.
7. **Board lock stale** (lock holds a step name / `r119d_run`, no xsdb / hw_server / vivado running): `./resume.sh`
   removes it. JTAG tools under a lock you do not recognise: someone else has the board — do nothing, note it.
8. **PC rebooted** (small uptime, lock gone, driver dead): `./resume.sh`.
9. **A step FAILED twice**: the driver moved on. Note the step, the tails of `steplogs/<step>.a1.out` / `.a2.out`.
   Only if the cause was external and is gone: `rm state/<step>.FAILED state/<step>.attempts` then `./resume.sh`.
10. **JTAG readback did not complete** (`ATTENTION JTAG …: no readback`, `PREP FAILED`): the step goes on; three in a
   row → treat as 1.
11. **S5 long**: own 5 h budget, ends with a partial count — fine. **Cut the soak early**: `date +%s > state/soak_end`
   (S7 ends after the current block, S8 runs); immediately: `./stop.sh; date +%s > state/soak_end; ./resume.sh`.

## 4. Hard rules
- PLAIN planting only. Never frozen planting. Never a guard-disabled build; only `r119d_test` / `r119d_prod`.
- No RTL edits, no Vivado builds, no harness edits, no `docs/` / FINDINGS / other worktrees. No `git push`.
- Commit only on `integ/rev1.17`, only this directory, with `git add -f`.
- Never run a copy of `driver.sh` (not even a dry test with fake steps) while the board is in use: it runs
  `pkill -x xsdb; pkill -x hw_server` after every step by design (that killed a board run on 26 Nov).
- Inside `$RUN` only: append to `NOTES.md`, markers as in 3.9, `state/soak_end`. Never edit logs.
- Mis-plants, REFUSED, VOID are never passes and never scrubber failures. No re-runs for nicer numbers.
- A real-looking failure (planted row FAIL, ALIVE_UNHEALED with a JTAG residue, a host-fatal trial without a pin
  alarm, a canary false alarm, residual JTAG bits): **do not stop the run**; record it under "possible falsifier".

## 5. Each check: what to write
`NOTES.md`: `HH:MM — step X, rows n, tally, new ATTENTION: …, action: none | <what and why>`. Optional commit:
`cd /home/jvra/Unipi/fpgaMaster-int && git add -f campaign/2026-11-26_r119d_run && git commit -q -m "r119d run: progress HH:MM"`.

## 6. End of run (after 08:00 on 27 Nov, `progress.log` says `ALL STEPS VISITED`)
1. `./status.sh`: driver not running, lock none, no xsdb / hw_server. Still in S7 after 08:15:
   `./stop.sh; date +%s > state/soak_end; ./resume.sh`, wait ~5 min for S8.
2. `S8_01_rb_final_r119d_test_compare.txt`: `0 differing bits`, `rb_compare rc=0`; `S8_02_idle30…log`:
   `IDLE_QUIET`. S8 missing / FAILED: `ATT=9 bash steps/s8_final.sh` (driver stopped).
3. `python3 summarise.py > RESULTS.md`, read it against `PLAN.md`, add a "Verdict per step" paragraph to NOTES.md.
4. `pgrep -x xsdb; pgrep -x hw_server` → nothing; `ls /tmp/board.lock` → absent.
5. `cd /home/jvra/Unipi/fpgaMaster-int && git add -f campaign/2026-11-26_r119d_run && git commit -q -m "r119d run: final"`.
