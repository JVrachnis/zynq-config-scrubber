# NOTES — r117d unattended run (append-only; supervisors add lines at the end)

- 18:34 (launching agent) — `P2_01_lastcol_10x7_r117d_test.log`, `P2_02_stratA_r117d_test.log`, `P2_03_rb_after_stratA_r117d_test*`:
  **first attempt of step 2 killed by my own mistake** — a dry test of `driver.sh` in a scratch directory ran its
  `pkill -x xsdb; pkill -x hw_server` while P2_01 was on the board. P2_01 had done 25 of 70 events (25/25 CORRECTED,
  plain, 0 mis-plants); event 26 (0x001BA8 w50 b3) was planted under HOLD when xsdb died, so the device stayed in
  HOLD with that bit in place: the attach readback `P2_03_…_compare.txt` shows exactly that one bit
  (`FAR 0x001BA8 word 50 xor 0x00000008`) and nothing else. Not a scrubber result. P2_02 never started (header only).
  Step 2 re-run from scratch as `P2_01b_…`, `P2_02b_…`, `P2_03b_…` (board reprogrammed by P2_01b). The killed logs are kept.
- 18:37 (launching agent) — **correction to the first-light record (`campaign/2026-11-24_rev117/README.md` B.2 / B.4, not edited
  by me):** the 5 "PLAIN-mode" injector mis-plants reported there (4 × frame 0x401AA3 in `C3_01_*`, 1 × 0x40161A in
  `C6_01`) were planted in **FROZEN** mode: `rb_event.tcl` "full" defaults to frozen unless `RBE_PLANT=plain`, and the
  logs' own header line says `# planting mode: frozen` (`C3_01_lastcol_10x7_r117c_{test,s4g64}.log`, `C6_01…`, `C6_02…`,
  `D2_03…`). Only `replay.tcl` runs (`C5_01`, `X3_01`: `mode=plain`) were plain, and they show no mismatch. So the known
  frozen read-modify-write defect explains all five; plain planting still stands at 0 observed mis-plants.
  In this run `fl.sh` exports `RBE_PLANT=plain`; every `ev` log must say `# planting mode: plain`.
- 19:10 (launching agent) — step 2 re-run complete and equal to / better than r117c: `P2_01b` 70/70 CORRECTED (90/90 frames
  exact, 0 mis-plants in plain mode, counters 0, JTAG 0 bits); `P2_02b` list A 172/172 PASS, exact 174/174, counters 0,
  neg_masked 2 NOTLANDED + 2 landed-and-corrected (as on r117c), `P2_03b` JTAG 0 bits. Driver launched.
- 19:10 — `T0_sup_block_test_r117d_test.log`: 1-trial functional test of `sup_block.tcl` (seed 1, NOT the run's seed; not a
  result). Observation for the reviewer: the trial (0x401300 w50 b21, essential, HCLK) was BLIND at 1.5 s, and the
  `final:` line AFTER the recovery reprogram shows `wd=1` (one watchdog fire since that reprogram?). Not investigated.
  Look at the `final:` lines of the `S5_sup_b*.log` blocks for the same pattern.
- 19:26 (launching agent) — S1_stratB DONE in 13 min: 172/172 PASS, 0 rows not as expected, counters 0, JTAG 0 bits; S2_capacity running (first 4 cases CORRECTED). Host load fell from ~30 (a Rust compile by another job) to ~6. Handing over to the scheduled supervisors.
- 2026-11-25 14:30 — offline JTAG re-compare of the two readbacks whose in-run compare failed (S2_04 capacity positives, S4_03 20-event replay block): both 0 differing bits under .msk (`*_compare_offline.txt`). PC had been rebooted before this check (uptime 21 min); board state not re-verified.
