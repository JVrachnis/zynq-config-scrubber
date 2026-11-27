# GUIDE NOTES — night 2026-09-04
00:03 driver night.sh started 23:54; builds test/prod/s4g64 ok; step 01 guard passed; step 02 running
00:33 check: step 06_replay_S2 (started 00:24) healthy — 59 CSV,CERN rows, 2 model-agreement lines, 0 JTAG hard recovery; driver night.sh pid 1941952 alive, 2 xsdb, no board.lock. No action. Guard state initialised (no prior check to compare).
      For morning/organize: 03 prod PASS=123 (<148 → 03b_prod_rerun queued at organize); 05 supervised alive=189 DEAD=9 BLIND=2, alarm med 1602 ms, recov med 4335 ms.

## 01:03 check
- Step 06_replay_S2 (started 00:24) healthy: 254 CSV rows (59 at 00:33, ~1 row/9 s), log touched 01:03:30, 0 hard recoveries; driver night.sh (pid 1941952) alive, 1 xsdb session (replay.tcl 2 655 301).
- Model agreement 228/250 (91%, 22 disagreements so far) — for the morning, not a run failure.
- Earlier results: prod 150 inj detected=124 exact=149 PASS=123 (<148 -> 03b rerun will be queued); supervised 201 trials alive=189 DEAD=9 BLIND=2, alarm med 1602 ms, recovery med 4335 ms.
- No action taken.

[01:33] Check: step 07_replay_S4 (bit=s4g64) running since 01:18, driver night.sh pid 1941952 alive, 2 xsdb. 114 CSV rows (~1/8 s), 4 "model agreement" lines, 0 hard recoveries, log fresh. Prior steps: 05 supervised 201 trials alive=189 DEAD=9 BLIND=2 (alarm med 1602 ms, recovery med 4335 ms); 06 replay S2 331/355 agreement. No action taken.

- 02:03 check (auto): step 09_soak running since 02:01 (bit=test), 7 CSV rows, 1 CANARY ALARM at inj 120 (drops=1, arb=GRANT) — event noted, not a failure. Driver night.sh alive (pid 1941952), 2 xsdb, 0 hard recoveries. No action taken.
  Prior steps since last check: 07_replay_S4 agreement 288/300; 08_campaign_S4 60 inj detected=59 exact=60 PASS=59.

## 02:33 check (auto guard)
- Step 09_soak (bit=test), started 02:01. Driver night.sh PID 1941952 alive, 2 xsdb, no board.lock.
- 09_soak.log: 103 CSV rows (was 7 at 02:03), 4080 injections, 12 CANARY ALARM lines, 0 JTAG hard recoveries; log updated 02:33:25. Healthy, no action.
- Prior: 07_replay_S4 288/300 model agreement; 08_campaign_S4 detected=59/60 exact=60 PASS=59.

## 2026-09-04 03:03 check (auto-guard)
- Step 09_soak (bit=test, `soak.tcl 120`, started 02:01, timeout 7200 s → expected end ~04:01). Driver `night.sh` PID 1941952 alive, xsdb x2, no board.lock, no NIGHT DONE.
- 09_soak.log: CSV rows 103 → 205 since 02:33 (~3.4/min, healthy); last row `CSV,62,8160,611,...`; 22 CANARY ALARM events so far (noted, not failures); 0 `JTAG: hard recovery`.
- Steps 07 (S4 replay 288/300 agreement) and 08 (s4g64: 60 inj, det 59, exact 60, PASS 59) finished before 02:01. No action taken.

## 03:33 check (auto)
- Step 09_soak (test bit, started 02:01), driver night.sh alive (pid 1941952), 2 xsdb, no board.lock.
- 09_soak.log: 305 CSV rows (was 205 at 03:03, +100 in 30 min), 12160 injections, 32 CANARY ALARM lines, 1 JTAG hard recovery (line 261, not looping). Log mtime 03:33 -> healthy.
- No action taken. 10_ila13 still pending; no NIGHT DONE yet.

## 04:04 guard check
- Driver alive (night.sh pid 1941952). 09_soak finished: 383 CSV rows, 46 CANARY ALARM lines, 2 JTAG hard recoveries (not a loop). 08 s4g64: 60 inj, det 59, exact 60, PASS 59.
- Now 10_ila13 (started 04:01): rebuild_force done 04:03 (write_bitstream Complete), insert_ila13.tcl impl_1 launched 04:03:34, still building. 0 hunt iterations yet. No xsdb, board lock free.
- No action. Note: two stale cs_server processes (pids 1654654/5) from earlier remain; harmless, left alone.

## 05:04 guard check — NIGHT DONE (04:34) → organize
- No driver alive, 0 xsdb, board free, /tmp/organized absent. 10_ila13: 25 hunt iterations, cern0 failure NOT captured (dirty= skipped=0, 0 csv). insert_ila13 MISSed 7 probes (sh_busy, fifo_empty, start_error_correction, error_correction_done, alg_icap_req_i, alg_dbg*, skip_active) → 17 probes/67 bits only; the handler-state probes the guide wants to read are absent from this ILA build — for the morning.
- night_report.py output:
```
== 01 guard ==
valid                      0x001304  accepted                       0  self diff after: 
== 02_campaign_v2: n=150 detected=148 exact_restore=150 PASS=148  hw correction latency us: median 60.0 max 88
   FAIL 0x40111B 33 0x08000000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001308 50 0x00040000 det 0 rehits 0 exact 1 rej 0
== 03_campaign_v2: n=150 detected=124 exact_restore=149 PASS=123  hw correction latency us: median 60.0 max 88
   FAIL 0x40111B 33 0x08000000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001308 50 0x00040000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x401405 66 0x00000008 det 1 rehits 36 exact 0 rej 0
   FAIL 0x001885 62 0x00000001 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001513 16 0x00000002 det 0 rehits 0 exact 1 rej 0
   FAIL 0x401316 4 0x00000080 det 0 rehits 0 exact 1 rej 0
   FAIL 0x400D16 34 0x00000800 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001387 44 0x00000002 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001B08 24 0x00000004 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001883 100 0x00002000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x401482 9 0x00000080 det 0 rehits 0 exact 1 rej 0
   FAIL 0x401206 100 0x00040000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001193 11 0x00000010 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001207 64 0x80000000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001B84 8 0x80000000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001188 36 0x00000800 det 0 rehits 0 exact 1 rej 0
   FAIL 0x401217 91 0x00800000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001508 24 0x00002000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001195 66 0x01000000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x00140D 33 0x00004000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001603 71 0x00080000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001285 13 0x00000002 det 0 rehits 0 exact 1 rej 0
   FAIL 0x40150E 41 0x00000020 det 0 rehits 0 exact 1 rej 0
   FAIL 0x001585 27 0x00004000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x40128B 5 0x00000080 det 0 rehits 0 exact 1 rej 0
   FAIL 0x400903 92 0x00080000 det 0 rehits 0 exact 1 rej 0
   FAIL 0x00180C 45 0x00080000 det 0 rehits 0 exact 1 rej 0
== 08_campaign_S4: n=60 detected=59 exact_restore=60 PASS=59  hw correction latency us: median 60 max 80
   FAIL 0x40111B 33 0x08000000 det 0 rehits 0 exact 1 rej 0
== 04 w091b ==
0x00091B  w12  0x00010000  landed=NO               first_ms=   -1  after=clean  wd=0 drops=0 hto=0 rel=0 init=1
0x00091B  w12  0x00000008  landed=NO               first_ms=   -1  after=clean  wd=0 drops=0 hto=0 rel=0 init=1
0x00091B  w40  0x00000008  landed=NO               first_ms=   -1  after=clean  wd=0 drops=0 hto=0 rel=0 init=1
0x00091A  w12  0x00010000  landed=NO               first_ms=   -1  after=clean  wd=0 drops=0 hto=0 rel=0 init=1
0x00091C  w12  0x00010000  landed=NO               first_ms=   -1  after=clean  wd=0 drops=0 hto=0 rel=0 init=1
0x000918  w12  0x00010000  landed=NO               first_ms=    8  after=clean  wd=0 drops=0 hto=0 rel=0 init=1
== 05 supervised ==
=== SUPERVISED: 201 trials  alive=189 DEAD=9 BLIND=2  alarm median 1602 ms  recovery median 4335 ms ===
   verdicts: {'alive': 189, 'DEAD': 9, 'BLIND': 2}
   alarm ms: median 1602 max 2378;  recovery ms: median 4335
== 06_replay_S2 ==
   === REPLAY S=2: 355 events, model agreement 331/355 ===
   events=355 corrected=354 pred_uncorrectable=23 disagreements=24
   failures: ['CERN_405_f4_b4_p1']
== 07_replay_S4 ==
   === REPLAY S=4: 300 events, model agreement 288/300 ===
   events=300 corrected=300 pred_uncorrectable=12 disagreements=12
   failures: []
== 09 soak ==
   (none)
   # CANARY ALARM at 15280: wd=0 skip=0 sh=0 alg=0/0 pc=1/1 inj=0/0 icap=0 init=1 poi=0 scan=2 arb=GRANT sel=0 1hot=010 grant=001 g=1 alg_dbg=00 wd=0 drops=1 hto=0 rel=0 init=1
== 10 cern0 ILA ==
   iter 25: dirty= skipped=0 (0 csv)
   (none)
```
- Decision table → vivado/followup_steps.txt:
  - 03 prod PASS=123 < 148 → 03b_prod_rerun prod campaign_v2.tcl 150 prod2
  - silent mis-correction 0x401405 w66 mask 0x00000008 (prod, det=1 rehits=36 exact=0) → vivado/miscorr_vectors.tcl (vector ×3, since campaign_v2 iterates VEC once) + campaign_miscorr.tcl (sed of campaign_v2.tcl) → 03c_miscorr prod campaign_miscorr.tcl 3 miscorr
  - 05 supervised: DEAD verdicts with alarm_ms > 2000: idx 38 (0x400D93, 2377), 113 (0x400D1C, 2378), 145 (0x400D1C, 2368); no recover_ms < 0 among non-alive → 05b_supervised test selfupset_sup.tcl 200
  - 07 replay S4: 0 failures (288/300 agreement, 12 predicted-uncorrectable) → nothing queued. 06 S2 has 1 failure CERN_405_f4_b4_p1 (24 disagreements) — not in the table, for the morning.
  - 09 soak: 46 CANARY ALARM lines, 2 JTAG hard recoveries → 09b_soak test soak.tcl 60
  - 10 cern0 not captured → cheap path: saved step-10 ILA bit/ltx as bitstream/night_ila13.{bit,ltx}; new vivado/hunt_only.sh (prog + hunt13.sh, no rebuild) runs as 10b_hunt 25 after the queue → 10b_hunt.log
  - 04 0x00091B: never landed (landed=NO, first_ms=-1 for w12/w40, also 0x00091A/0x00091C; 0x000918 w12 first_ms=8 but landed=NO) — nothing queued; record as a frame the scrubber's attribution misses (column 18 = start column).
- 05:05 launched: nohup bash -c 'while read n b s a; do ./step.sh ...; done < followup_steps.txt; ./hunt_only.sh 10b_hunt 25' (pid 2319266, log campaign/2026-09-04_night/followup_driver.log). 03b_prod_rerun started 05:05. Expected order/durations: 03b ~10 min, 03c ~1 min, 05b ~11 min, 09b ~60 min, 10b ~17 min → done ~06:50. /tmp/organized created.
- 05:33 check: follow-up queue healthy. 03b_prod_rerun done 05:15 (151 rows), 03c_miscorr done 05:16, 05b_supervised done 05:26 (201 trials, alive=195 DEAD=3 BLIND=2, alarm med 1169 ms, recovery med 4316 ms). Now 09b_soak (started 05:26): 20 CSV rows, 4 CANARY ALARM, 0 JTAG hard recoveries, log fresh. Driver pid 2319266 alive, board.lock=09b_soak, 2 xsdb. No action taken; /tmp/organized already present. Next: 10b_hunt after soak (~06:30).
  - 05:33 addendum: 03b_prod_rerun PASS=123/150, identical to the original 03 (123) → prod shortfall is reproducible, not noise (1 rejected row). 03c_miscorr 0x401405 w66: 3 runs gave det=0/exact=0, det=0/exact=1, det=1/exact=1 — original det=1/exact=0 not reproduced; behaviour is nondeterministic, for the morning.

## 06:08 check (auto, morning-extend)
- Follow-up queue (pid 2319266) healthy: 09b_soak running since 05:26 — 125 CSV rows at 06:06 (20 at 05:33), 17 CANARY ALARM, 0 JTAG hard recovery, log fresh; board.lock=09b_soak, 2 xsdb. /tmp/organized present. Expected: 09b ends ~06:26, then 10b_hunt (~17 min) → queue done ~06:45. No action on the running step.
- Analysis of the prod shortfall (03 and 03b, both PASS=123, identical rows): the 27 failures are (a) 0x40111B w33 and 0x001308 w50 — det=0/exact=1, hw_det saturated 524287, same in test 02 and s4g64 08 → deterministic non-detections (4/4 and 3/3); (b) idx 126 0x401405 w66 0x08 — det=1, rehits=36 (≈1 capture per 22 ms ⇒ re-captured every scan), exact=0; (c) **all 24 vectors after it (127–150) det=0 with hw_det_us ≈ 61–69 k (not saturated) and exact=1**. So the prod build does not have 26 independent misses: one vector puts the scrubber into a permanent re-capture loop on frame 0x401405 and everything afterwards goes unseen. 03c confirms: run 1 fresh board rehits=33 with a garbage whole-frame readback (every word ≈0xFFFFFFDB), runs 2–3 rehits=36 still (loop persists ≥10 s, survives toggling the bit back). Same vector in the test build (02 idx 126): rehits=1, PASS. ⇒ prod-specific, 4/4 reproducible.
- New scripts (vivado/): `loop401405.tcl` (A: inject + 12 s watch of hits/live/readback; B: control injections during the loop; C: soft reset CTRL 1/7/1 — does the loop survive; D: neighbour bits/words/frames with fresh board each), `landcheck.tcl` (does the bit land for 0x40111B w33, 0x001308 w50, and the CERN_405 frames), `campaign_v2s.tcl` (= campaign_v2 + START arg, argv 3). Tcl `info complete` ok on all three.
- Follow-up queue 2 → `vivado/followup2_steps.txt`, chained behind pid 2319266 (waits for it to exit and for board.lock to clear; setsid pid 2361736, log followup2_driver.log):
  11_loop401405 prod | 11b_loop401405_test test (control) | 12_landcheck test | 13_prod_tail prod campaign_v2s 150 prodtail 127 (vectors 127–150 on a fresh board: if they pass, the 24 misses are the loop's consequence) | 14_replay_405a/b/c test replay.tcl 2 304 304 (CERN_405_f4_b4_p1 ×3: deterministic?) | 15_campaign_S4b s4g64 campaign_v2 150 (extends S4 from 60 to 210 trials). Expected done ~07:20.
- Rejected: repeating 02 (150 clean), 03 (2×150 identical), 05 (402 trials), 06/07 replay (355/300). No RTL change: no cause identified yet; 11_loop401405 output decides whether one is in reach.
- Housekeeping: a duplicate nohup chain was started by mistake and killed (pid 2361257) before it could run anything; only 2361736 remains. Guard state: `09b_soak 125 06:06`.

## 07:1x–07:58 run (reconstructed at 08:20 — that run left no note; results from the logs)
- followup2 (06:06 queue, pid 2361736) done 07:14. Results:
  - 11_loop401405 (prod): injecting 0x401405 w66 b3 makes the *whole-frame readback garbage* (every word ≈0xFFFFFFDB, FAR reads nonsense: "distinct FARs in 2 s: 4199431"), 36 hits/800 ms forever; control injections during the loop first_ms=-1 (unseen); soft reset (CTRL 1/7/1) does NOT clear it; neighbours (w66 b4/b2, w65/w67/w20 b3, frames 0x401404/06/85) all clean, rehits=1. 11b same script on the test build: everything clean (rehits 1, controls detected in 4–9 ms). ⇒ a single, prod-specific scrubber self-upset bit.
  - 12_landcheck (test): 0x40111B w33 b27 and 0x001308 w50 b18 never land (landed=NO, first_ms=-1, 2/2 each); neighbours w47/w48 of 0x40111B and w20 of 0x001308 land or are detected. ⇒ these two campaign vectors are injector-side non-landers, not scrubber misses (same result in 02/03/08/15/03d — 100 % consistent).
  - 13_prod_tail (prod, vectors 127–150 fresh board): PASS 23/24; the only failure is 0x40150E w41 b5 — det=1, rehits=36, exact=0: a SECOND prod re-capture loop. So the 24 "misses" after idx 126 in 03/03b were the 0x401405 loop's shadow, not independent misses.
  - 14_replay_405a/b/c (test): CERN_405_f4_b4_p1 corrected 3/3 (model agreement 1/1 each) → the 06 failure was not deterministic (1/4).
  - 15_campaign_S4b (s4g64, 150): PASS 127; fails = 2 non-landers, idx 130 0x400D16 w34 b11 → **freeze** (det=0, hto=1, hw_det stale 51720, exact=0) and vectors 131–150 all unseen (identical stale counters).
- followup3 (07:43–07:58, followup3_steps.txt): 16_loop40150E prod: 0x40150E w41 b5 loops (rehits=36, bit stays set: after=w41:0x20); also w65 b3, w20 b3 of the same frame and w41 b5 of 0x40150F / 0x40158E loop → a small cluster of self-upset bits in columns 42–43; controls during the loop: one seen after 27 ms with rehits=35, one unseen; after soft reset init=0, drops=1 and a control frame reads back massively corrupted (w0:0x08200820 …) → the loop is not benign, only reprogramming recovers. 16b test build: all clean. 17a/b/c 0x400D16 w34 b11 on fresh s4g64: freeze 3/3 (deterministic); 17d same bit on prod: PASS. 15b_S4_tail (s4g64, 131–150 fresh): PASS 19/20, new failure idx 141 0x001508 w24 b13 det=1 rehits=36 hw_cor 1020 µs init_ok=0 exact=0 (another s4g64 loop, 1 trial so far). 03d_prod_noself (prod, the 148 vectors minus the two loop bits): PASS 146/148, the 2 fails are the non-landers ⇒ prod detects/corrects everything the test build does, apart from its own self-upset bits.
- map_build.sh built prod and s4g64 without the board (07:45–07:49) → /tmp/map_{prod,s4g64}/design.{ll,ebd}. Bitstream bodies are byte-identical to night_prod/night_s4g64 (only the header timestamp differs; checked 08:19) so the maps are valid.
- New files from that run (uncommitted until now): campaign_freeze.tcl, freeze_vectors.tcl, campaign_noself.tcl, campaign_vectors_noself.tcl, map_build.sh, followup3_steps.txt.

## 08:15 check (morning-extend)
- Board free at 08:15 (no driver, 0 xsdb, no board.lock; /tmp/night.log ends "FOLLOWUP3 DONE 07:58"). /tmp/organized present.
- Attribution with the .ll maps (FF/BRAM bits only; the failing bits themselves are routing bits — not listed — so attribution is by column): 0x401405 = bottom row 0, CLB column 40, minor 5 (interconnect frame); the FF bits of that column belong ONLY to scrubber_wrapper_0/inst/scrubber/{algorithm, syndr_handler, par_calculator, calc_par_mem, golden_par_mem, icap_ctrl} (SLICE_X22–23). 0x40150E/0x40150F = column 42 (no FF bits — interconnect/other column), 0x40158E = column 43: golden_par_mem, syndr_handler, icap_ctrl (SLICE_X26–27). ⇒ the prod loops are routing upsets inside the scrubber's own readback/parity path: the readback data becomes garbage, every frame looks wrong, and the scrubber re-captures forever. s4g64 0x400D16 = column 26: scrubber/algorithm + AXI auto_pc + injector → freeze (handler timeout) rather than loop. Non-landers 0x40111B (col 34) / 0x001308 (col 38, top) have no FF bits in the column either.
- Conclusion for the prod verdict: not a detection deficit — 03d 146/148 with only the non-landers failing; the shortfall to 148 was 2 self-upset vectors plus their shadow. The supervised mode (05/05b: 402 trials) is the layer that covers self-upsets.
- Script fix: vivado/campaign_v3.tcl = campaign_v2 + START arg + `reprog` column: after any FAILED vector the board is re-programmed (board_up) before the next one, so a self-upset costs one trial instead of hiding the rest. night_report.py indexes PASS by column 15, unaffected.
- 08:17 launched followup4 (vivado/followup4_steps.txt, pid 2531709, log followup4_driver.log): 18a/18b_s4_1508 (s4g64, 0x001508 w24 b13 alone ×2: deterministic?), 19_prod_v3 + 19b_prod_v3 (prod 150 with reprogram-on-fail, ×2), 20_s4_v3 + 20b_s4_v3 (s4g64 150 ×2). Expected ~55 min → ~09:15. Not repeated: 02 (150 clean), 05 (402), 06/07 replay, 09/09b soak, 10/10b ILA (0/50 captures).
- No RTL change: the cause (routing bits in the scrubber's own columns) is not something a small RTL edit fixes; a hit-storm self-check would be a design change for the morning to decide.
- 08:31 addendum: 18a/18b — 0x001508 w24 b13 on fresh s4g64: loop 3/3 (rehits 33, hw_cor 1020 µs, init_ok=0, drops=3) → deterministic, s4g64-specific (passes in prod 19_prod_v3 idx 141 and in test 02). 19_prod_v3 (prod, reprogram-on-fail): 150 inj, detected 148, exact 148, **PASS 146**, reprog=4 — exactly the two non-landers + the two self-upset loops, nothing else; hw correction latency median 60 µs max 88 µs. So with per-vector isolation the prod build is 146/150 and every miss is explained.
- Essential-bit check with the build's own .ebd (selfupset_ebd.py offset math): prod 0x401405 w66 b3 = *non-essential* per Vivado (yet it wrecks readback — either the .ebd is wrong about config-interface routing, or the offset mapping for column 40 is off; caveat), prod 0x40158E w41 b5 = essential, s4g64 0x400D16 w34 b11 = essential; the 0x40150E/0x001508 columns hold no FF bits so no offset base is available.
- Generated prod/s4g64 self-upset target lists from their own maps (selfupset_targets_{prod,s4g64}.tcl.out, 517 k / 661 k essential bits in scrubber columns) and selfupset_sup_{prod,s4g64}.tcl (= selfupset_sup.tcl reading them). New sup_known.tcl: supervisor (heartbeat+canary) on KNOWN bad bits, fresh board each trial, verdict/alarm/recovery.
- followup5 chained behind followup4 (waits for pid 2531709 and board.lock; pid 2542254, log followup5_driver.log): 21_sup_known_prod (0x401405 w66b3, 0x40150E w41b5, 0x40158E w41b5 ×3), 21b_sup_known_s4 (0x400D16 w34b11, 0x001508 w24b13 ×3), 05c_supervised_prod 200, 05d_supervised_s4 200. Expected done ~09:30.
- 08:50 soak analysis: in 09 (test, 119 min, 15280 inj, 1225 "misses", 46 canary alarms, 2 hard recoveries) and 09b (60 min, 7560 inj, 650 misses, 26 alarms) EVERY alarm falls at N mod 150 ∈ {100,110,120,130} — the 40-injection windows that all contain list vectors 91–100 — and the misses are just the blind stretch before the canary fires (~27 per alarm). So the test build has a stochastic blind episode (~45 % of passes over the list) caused by one of vectors 91–100; vector 93 is **0x40150E w44 b11 — the same frame as the prod loop cluster** (bottom column 42, minor 14). Campaign 02 passed all ten with one trial each.
- followup6 chained behind followup5 (pid 2553xxx, log followup6_driver.log): 22_sup_known_test (test, 0x40150E w44 b11 ×8 under the supervisor), 22b_sup_known_test (the other nine vectors of 91–100 ×3), 23a/b/c_test_91_100 (campaign_v3 vectors 91–100 ×3). ~10 min.
- 19b_prod_v3: PASS 147/150 (non-landers + 0x401405; 0x40150E w41 b5 passed this time → that loop is stochastic, 4 loops in 5 trials; 0x401405 w66 b3 looped in every fresh-board trial). 20_s4_v3: PASS 147/150 (non-landers + 0x400D16 freeze; 0x001508 w24 b13 passed → 3 loops in 4 trials).
- 08:56: 20b_s4_v3 PASS 147/150 (same three; 0x001508 passed again). 21_sup_known_prod: 0x401405 w66 b3 → BLIND 3/3 (alarm 1181/1185/1189 ms, recovery ≈4.3 s); 0x40150E w41 b5 → BLIND 2/3 (alarm 3346, 1182 ms), alive 1; 0x40158E w41 b5 → BLIND 1/3. 21b_sup_known_s4: 0x400D16 w34 b11 → DEAD 3/3, heartbeat alarm in 65–66 ms (scan counter stops = the freeze), recovery ≈4.3 s; 0x001508 w24 b13 → alive 3/3 under the supervisor (loops only in campaign context so far: 3 of 8 trials overall). The supervisor layer (canary/heartbeat + reprogram) covers every self-upset mode found tonight.
- followup7 chained behind followup6 (pid 2560xxx, followup7_driver.log): 09c_soak_prod 60 min, 09d_soak_s4 60 min → ends ~11:40 (before the 12:40 cut-off). Purpose: canary-alarm rate of the prod/s4g64 builds over the full vector list, comparable with 09/09b on the test build.

## 09:30 status (morning-extend)
- followup5/6 done 09:26. 05c_supervised_prod (prod, its own map, 201 trials): alive 176, DEAD 15, BLIND 9 (fatal 11.9 %), alarm med 1166 ms (DEAD 66 / BLIND 1184 ms), recovery med 4318 ms, no failed recovery. 05d_supervised_s4 (s4g64 map): alive 186, DEAD 9, BLIND 5 (7.0 %), alarm med 1144 (max 10712), recovery 4312 ms. 22_sup_known_test: test-build vector 93 (0x40150E w44 b11) BLIND 4/8; 22b: the other nine vectors of 91–100 alive 27/27 → the test soak alarms are that single bit. 23a/b/c (test, vectors 91–100 ×3): 9/10, 10/10, 10/10 — the one failure is 0x40150E w44 b11 looping (rehits 36).
- FINDINGS.md §19 written (tables for campaigns, supervisor, replay, soak, ILA, 0x00091B, open list); soak 09c/09d cells are placeholders (SOAK_C/SOAK_D) until they finish. Committed d8329e0 (scripts, target lists, notes, §19). Push at wrap-up.
- Board: 09c_soak_prod running since 09:26 (60 min), then 09d_soak_s4 (60 min) → ~11:28. Nothing else queued; wrap-up after that. Guard state: `09c_soak_prod 3 09:28`.
- .ebd sanity: column 40's only .ll anchor is minor 31; per-minor essential counts repeat in runs (806 ×6, 963 ×10, 1200 ×4), so the per-bit "non-essential" reading for 0x401405 w66 b3 is not to be trusted (recorded as open in §19.6).
- 10:28: 09c_soak_prod done (60 min): 4049 injections (slower than the test soak because each alarm costs a re-program), 34 canary alarms, 737 misses (18 %), 1 JTAG hard recovery; alarms fall only in the 40-injection windows containing list idx 126 (0x401405) or 146 (0x40150E) — 27 passes over the list, 34 alarms ≈ 1 + 0.26 per pass, i.e. 0x401405 every time and 0x40150E in about a quarter (lower than the 4/5 of the campaigns; small numbers). Vector 93's window (100–120) never alarms on prod. 09d_soak_s4 started 10:26 → ~11:27. §19.4 row 09c filled.

## 11:30 wrap-up (morning-extend)
- 09d_soak_s4 done 11:27: 4831 injections, 45 alarms, 714 misses (14.8 %), 0 hard recoveries; alarms only in windows containing idx 130 (0x400D16 freeze, every pass) and 141 (0x001508, stochastic). §19.4 complete.
- All queues finished (FOLLOWUP7 DONE 11:27). Nothing further started (a 60-min run would not finish by 12:40 with margin, and every open item is now a design decision or an ILA rebuild). Board left idle (hw_server/xsdb killed), board.lock clear.
- Deliverables: FINDINGS.md §19 (campaign tables, prod verdict = self-upset loops not misses; supervisor tables for all three builds; replay; soak; ILA; 0x00091B; open list), this file. Committed and pushed to `backup`; both copied to /mnt/HDDRStorage/backup/project/.
- For John: (1) decide on the RTL hit-storm self-check (§19.6 item 1); (2) frame 0x40150E / bottom column 42 is the hot spot in all three placements; (3) the ILA needs the seven lost probes marked before another cern0 hunt; (4) campaign_v3 is the campaign script to use from now on.

## 11:31 extension (morning-extend, second pass)
- Board was idle after FOLLOWUP7 (11:27); ~65 min left before the 12:40 cut-off, so one more short queue to firm up the numbers that still rest on < 10 trials (all ≈ 11 s/trial under sup_known, ≈ 1–2 min per campaign_v3 tail):
  followup8_steps.txt (pid 2707340, log followup8_driver.log): 24_sup_known_prod (0x40150E w41 b5 ×20, 0x40158E w41 b5 ×20 — were BLIND 2/3 and 1/3), 24b_sup_known_s4 (0x001508 w24 b13 ×20 — alive 3/3 under supervisor but loops 3/8 in campaigns), 24c_sup_known_test (0x40150E w44 b11 ×20 — BLIND 4/8), 25a–e_prod_tail140 (campaign_v3 vectors 140–150 ×5 — 0x40150E w41 b5 loop rate in campaign context, was 4/5). Expected done ≈ 12:00.
- Not repeated: anything with ≥150 clean trials (02, 03/03b/03d, 19/19b, 20/20b, 05 series, replays, soaks). No RTL change (unchanged reasoning: routing-bit self-upsets, not an RTL bug).
- 11:44: followup8 sup_known results in (≈6 s/trial, faster than budgeted): prod 0x40150E w41 b5 BLIND 15/20, 0x40158E w41 b5 BLIND 14/20; s4g64 0x001508 w24 b13 alive 16/20, DEAD 2, BLIND 2 (so it is NOT benign under the supervisor either — 4/23 overall); test 0x40150E w44 b11 BLIND 12/20. 25a–e prod tails running (25a: 0x40150E w41 b5 looped, rehits 34).
- Chained followup9 (pid 2741241, waits for pid 2707340 + board.lock; followup9_driver.log): 26_sup_known_prod 0x401405 w66 b3 ×20 (was 3/3), 26b_sup_known_s4 0x400D16 w34 b11 ×20 (was 3/3), 23d/e/f_test_91_100 (vector-93 campaign loop rate, was 1/3). ≈ 8 min → done ≈ 11:58.
- 11:55 followup8+9 done (FOLLOWUP9 DONE 11:53). Extended-sample results (all ≥ 20 fresh-board trials per bit now):
  prod 0x401405 w66 b3 BLIND 23/23 (alarm 1198 ms med, max 1217); 0x40150E w41 b5 BLIND 17/23; 0x40158E w41 b5 BLIND 15/23 (two late alarms 3.4/4.6 s: canary passed a cycle or two before the loop set in); recovery ≈4.35 s, none failed.
  s4g64 0x400D16 w34 b11 DEAD 23/23 (66 ms); 0x001508 w24 b13 alive 19/23, DEAD 2, BLIND 2 → the same bit can freeze or loop; not benign.
  test 0x40150E w44 b11 BLIND 16/28; campaign loop 3/6 (23a–f, rehits 36; 23f's readback diff spans many words).
  prod campaign tails 25a–e (vectors 140–150): 0x40150E w41 b5 looped 4/5 → 8/10 overall; the other ten vectors 50/50.
- FINDINGS §19.1/§19.2 updated (directed table replaces the 3/3-style sentences; campaign-context rates). No RTL change; no script changes beyond followup8/9_steps.txt.
- 11:56: no further runs (remaining items are design decisions / ILA rebuild, > 40 min). Board idle: 0 xsdb, 0 hw_server, no board.lock. Committing + pushing + copying to /mnt/HDDRStorage/backup/project.

## 11:57 extension (morning-extend, third pass)
- State at 11:56: FOLLOWUP9 DONE 11:53, board idle (0 xsdb/hw_server, no board.lock), tree clean at f6a57eb (pushed), FINDINGS/GUIDE_NOTES copied 11:55, /tmp/organized present. ~43 min to the 12:40 cut-off.
- Only the stochastic directed rates still rest on < 100 trials (23–28 each), so one last short queue at ≈6–12 s/trial: followup10_steps.txt (driver pid 2753286, log followup10_driver.log):
  27_sup_known_prod (0x40150E w41 b5 ×40, 0x40158E w41 b5 ×40 → 63 each), 27b_sup_known_test (0x40150E w44 b11 ×40 → 68), 27c_sup_known_s4 (0x001508 w24 b13 ×40 → 63; last because alive-heavy trials are slowest). Expected ≈ 25 min → done ≈ 12:25. Deterministic bits (0x401405 23/23, 0x400D16 23/23) not extended; nothing with ≥150 clean trials repeated; no RTL change.
- 12:26: FOLLOWUP10 DONE 12:20 (27: 80 trials 11:57–12:07, 27b: 40 trials 12:07–12:12, 27c: 40 trials 12:12–12:20). Merged totals (new `vivado/sup_known_merge.py`, all 12 sup_known logs, 303 trials, 0 failed recoveries):
  prod 0x40150E w41 b5 BLIND 42/63 (67 %; new 25/40), 0x40158E w41 b5 BLIND 45/63 (71 %; new 30/40); test 0x40150E w44 b11 BLIND 36/68 (53 %; new 20/40); s4g64 0x001508 w24 b13 fatal 11/63 (DEAD 6, BLIND 5 — 17 %; new 7/40, alarms late, median 3.3 s). The extensions confirm the ≤ 28-trial rates within a few points; 0x401405 (23/23 BLIND) and 0x400D16 (23/23 DEAD) left as they were.
- FINDINGS §19.2 directed table replaced with the 63/68-trial version (adds a `fatal` column). No RTL change (unchanged reasoning). No further runs: 12:26, nothing useful fits before 12:40. Board idle (0 xsdb, 0 hw_server, no board.lock). Committing, pushing to `backup`, copying FINDINGS.md + GUIDE_NOTES.md to /mnt/HDDRStorage/backup/project.

## 12:28 check (morning-extend, fourth pass — final)
- State: /tmp/night.log ends "FOLLOWUP10 DONE 12:20"; no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo clean at 4618fa0 = backup/feature/param-2d-hardening (pushed); FINDINGS.md and GUIDE_NOTES.md in /mnt/HDDRStorage/backup/project are byte-identical to the repo copies (12:27).
- No new runs: 12 min to the 12:40 cut-off. The only sub-100-trial numbers left are the stochastic directed rates (63–68 trials/bit, already extended twice with the rate stable within a few points); a 40-trial extension of one bit needs ≈5–8 min plus merge/commit, with no margin for a JTAG hard recovery. Not worth the risk of an unfinished run at wrap-up.
- No RTL change (unchanged reasoning: routing-bit self-upsets in the scrubber's own columns, not an RTL bug). No script changes. Board left idle. Campaign closed.

## 12:47 check (morning-extend, fifth pass — after cut-off)
- Triggered after the 12:45 window. State unchanged since 12:28: /tmp/night.log ends "FOLLOWUP10 DONE 12:20"; no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present; repo clean at 2033924 = backup (pushed); FINDINGS.md / GUIDE_NOTES.md in /mnt/HDDRStorage/backup/project byte-identical to the repo copies.
- No runs started (past the 12:40 cut-off), no RTL/script changes. Campaign remains closed; board idle.

## 12:51 final wrap-up (scheduled fpga-final-wrapup)
- State: /tmp/night.log ends "FOLLOWUP10 DONE 12:20"; no driver/step/hunt processes, 0 xsdb, 0 hw_server, no board.lock — nothing to wait for, no run cut short. Repo clean at ae201fc = backup (pushed).
- Re-ran night_report.py and sup_known_merge.py: outputs match the §19 tables (02 148/150, 03 123/150, 08 59/60; 05 189/9/2 alarm med 1602 recovery 4335; S2 331/355, S4 288/300; cern0 0 captures; 303 directed trials, 0 failed recoveries).
- §19 consistency fixes only (no new data): 19.1 prose still quoted the pre-extension rates for s4g64 0x001508 (4/23 → 11/63 fatal) and test vector 93 (16/28 → 36/68 BLIND), now equal to the 19.2 table; 19.6 lists followup_steps 1–10 and sup_known_merge.py. No RTL change, no script change, no runs.
- Committing, pushing to `backup`, copying FINDINGS.md + GUIDE_NOTES.md to /mnt/HDDRStorage/backup/project. Board idle (pkill xsdb/hw_server: nothing to kill). Campaign closed.

## 2026-09-05 00:03 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 12:51 wrap-up: /tmp/night.log ends "FOLLOWUP10 DONE 12:20"; no driver/step processes, 0 xsdb, no board.lock; /tmp/organized present; repo clean at 9573965 (pushed to backup).
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 00:33 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 00:03 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20"; no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present.
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 01:03 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 00:33 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20"; no driver/step processes, 0 xsdb, no board.lock; /tmp/organized present.
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 01:33 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 01:03 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20"; no driver/step processes, 0 xsdb, no board.lock; /tmp/organized present.
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 02:03 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 01:33 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20"; no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present.
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 02:33 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 02:03 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20"; no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present.
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle. Only uncommitted file is this notes log.

## 2026-09-05 03:03 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 02:33 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (NIGHT DONE 04:34); no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present.
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 03:33 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 03:03 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (mtime 2026-09-04 12:20); no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present (05:05).
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 04:03 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 03:33 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (NIGHT DONE 04:34); no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present.
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 04:33 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 04:03 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (NIGHT DONE 04:34); no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present.
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 05:03 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 04:33 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (NIGHT DONE 04:34); no driver/step processes, 0 xsdb, no board.lock; /tmp/organized present.
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 05:33 check (scheduled fpga-night-watch, post-campaign)
- State unchanged since the 05:03 check: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (NIGHT DONE 04:34); no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present.
- Campaign closed — nothing to resume, nothing to organize. No runs started, no RTL/script changes. Board idle.

## 2026-09-05 06:02 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (NIGHT DONE 04:34 on 09-04); no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present (09-04 05:05). Final wrap-up committed 09-04 12:51 (9573965); FINDINGS §19 written.
- Decision: nothing to check, organize, re-run or extend — every open number was closed on 09-04 (prod/s4g64 campaign_v3 ≥146/150, directed supervisor samples 63–68 trials/bit, soaks prod+s4g64). Starting runs now would only repeat 150+-trial results. No runs started, no RTL/script changes, no commit. Board idle.
- Housekeeping: `fpga-night-watch` (*/30 0-5) and `fpga-morning-extend` (0,45 6-12) are still enabled daily and will keep appending idle notes here until disabled.

## 2026-09-05 06:47 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged since 06:02: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (09-04); no driver/step processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo at 9573965 = backup; only this notes log is modified. FINDINGS §19 in place, copies in /mnt/HDDRStorage/backup/project from 09-04 13:14.
- Nothing to check, organize, re-run or extend (all open numbers closed 09-04; remaining items are design decisions / ILA rebuild). No runs started, no RTL/script changes, no commit. Board idle.
- Reminder: disable the daily `fpga-night-watch` and `fpga-morning-extend` schedules to stop these idle notes.

## 2026-09-05 07:02 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged since 06:47: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (09-04); no driver/step/hunt processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo at 9573965 = backup; only this notes log is modified.
- Nothing to check, organize, re-run or extend (campaign closed 09-04 12:51, FINDINGS §19 written, copies in /mnt/HDDRStorage/backup/project). No runs started, no RTL/script changes, no commit. Board idle.
- Reminder (third time): disable the daily `fpga-night-watch` and `fpga-morning-extend` schedules to stop these idle notes.

## 2026-09-05 07:46 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged since 07:02: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (09-04); no driver/step/hunt processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo at 9573965 = backup; only this notes log is modified.
- Nothing to check, organize, re-run or extend (campaign closed 09-04 12:51, FINDINGS §19 written). No runs started, no RTL/script changes, no commit. Board idle.
- Reminder (fourth time): disable the daily `fpga-night-watch` and `fpga-morning-extend` schedules to stop these idle notes.

## 2026-09-05 08:02 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged since 07:46: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (09-04); no driver/step/hunt processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo at 9573965 = backup; only this notes log is modified; FINDINGS.md copy in /mnt/HDDRStorage/backup/project byte-identical.
- Nothing to check, organize, re-run or extend (campaign closed 09-04 12:51, FINDINGS §19 written). No runs started, no RTL/script changes, no commit. Board idle.
- Reminder (fifth time): disable the daily `fpga-night-watch` and `fpga-morning-extend` schedules to stop these idle notes.

## 2026-09-05 08:47 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged since 08:02: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (09-04); no driver/step/hunt processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo at 9573965 = backup; only this notes log is modified; FINDINGS.md copy in /mnt/HDDRStorage/backup/project byte-identical.
- Nothing to check, organize, re-run or extend (campaign closed 09-04 12:51, FINDINGS §19 written). No runs started, no RTL/script changes, no commit. Board idle.
- Reminder (sixth time): disable the daily `fpga-night-watch` and `fpga-morning-extend` schedules to stop these idle notes.

## 2026-09-05 09:02 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged since 08:47: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (09-04); no driver/step/hunt processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo at 9573965 = backup; only this notes log is modified.
- Nothing to check, organize, re-run or extend (campaign closed 09-04 12:51, FINDINGS §19 written). No runs started, no RTL/script changes, no commit. Board idle.
- Reminder (seventh time): disable the daily `fpga-night-watch` and `fpga-morning-extend` schedules to stop these idle notes.

## 2026-09-05 09:47 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged since 09:02: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (09-04); no driver/step/hunt processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo at 9573965 = backup; only this notes log is modified; FINDINGS.md copy in /mnt/HDDRStorage/backup/project byte-identical.
- Nothing to check, organize, re-run or extend (campaign closed 09-04 12:51, FINDINGS §19 written). No runs started, no RTL/script changes, no commit. Board idle.
- Reminder (eighth time): disable the daily `fpga-night-watch` and `fpga-morning-extend` schedules to stop these idle notes.

## 2026-09-05 10:02 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged since 09:47: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (09-04); no driver/step/hunt processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo at 9573965 = backup; only this notes log is modified.
- Nothing to check, organize, re-run or extend (campaign closed 09-04 12:51, FINDINGS §19 written). No runs started, no RTL/script changes, no commit. Board idle.
- Reminder (ninth time): disable the daily `fpga-night-watch` and `fpga-morning-extend` schedules to stop these idle notes.

## 2026-09-05 10:46 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged since 10:02: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (09-04); no driver/step/hunt processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo at 9573965 = backup; only this notes log is modified; FINDINGS.md copy in /mnt/HDDRStorage/backup/project byte-identical.
- Nothing to check, organize, re-run or extend (campaign closed 09-04 12:51, FINDINGS §19 written). No runs started, no RTL/script changes, no commit. Board idle.
- Reminder (tenth time): disable the daily `fpga-night-watch` and `fpga-morning-extend` schedules to stop these idle notes.

## 2026-09-05 11:02 check (scheduled fpga-morning-extend, day after — post-campaign)
- State unchanged since 10:46: /tmp/night.log ends "FOLLOWUP10 DONE 12:20" (09-04); no driver/step/hunt processes, 0 xsdb, 0 hw_server, no board.lock; /tmp/organized present. Repo at 9573965 = backup; only this notes log is modified; FINDINGS.md copy in /mnt/HDDRStorage/backup/project byte-identical.
- Nothing to check, organize, re-run or extend (campaign closed 09-04 12:51, FINDINGS §19 written). No runs started, no RTL/script changes, no commit. Board idle.
- Reminder (eleventh time): disable the daily `fpga-night-watch` and `fpga-morning-extend` schedules to stop these idle notes.
