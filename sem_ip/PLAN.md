# Head-to-head: Xilinx SEM Controller vs the 2-D scrubber, same board, same vectors

Written 2026-11-26 while the r119d record run occupies the board (nothing here has been built or run).
Target: Friday 2026-11-27 after 08:00. Everything lives in `/home/jvra/Unipi/thesis-extras/sem-ip/`;
the repo worktree `fpgaMaster-int` (integ/rev1.17) is only READ.

## STATUS 2026-11-27 (step B0 done, host only; see BUILD.md)
- READY: `builds/SEM_ER_sem-ip-20261127/` and `builds/SEM_R_sem-ip-20261127/` (.bit, .msk, .ll.xz, .ebd.xz, routed
  .dcp, MANIFEST; maps payload-checked). SEM_ER bit sha256 0240932f…cf9448, WNS +0.509 ns; SEM_R 2691b725…8b736,
  WNS +0.545 ns. sem_0 = 539 LUT (ER) / 349 LUT (R). ps7_init identical to the scrubber build's (R11 retired).
- READY: `lists/SEM_ER_*.tcl`, `lists/SEM_R_*.tcl` regenerated against the real builds (headers carry their bit sha).
- NOT YET: anything on the board. `harness/calib_ok.txt` does not exist, so campaigns refuse to run until F1 passes.
- Board steps (only once the board is free: the r119d agent's /tmp/board.lock gone; take the lock as sem_drive.sh does):
```
cd /home/jvra/Unipi/thesis-extras/sem-ip; export HBIT=$PWD/builds/SEM_ER_sem-ip-20261127/SEM_ER.bit
X=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin/xsdb; LA=lists/SEM_ER_campaign_vectors_r119d_test.tcl
# F1a command-code smoke test FIRST (sem_lib.tcl SEM_CMD idle E0.. / observe A0.. / inject C0.. / reset B0.. are UNVERIFIED):
#     program, read ID (0x5E4A0001) and STATUS; idle -> STATUS obs=0; observe -> obs=1; heartbeat counter advancing.
#     If idle/observe do not move STATUS, stop: the codes are wrong (fix SEM_CMD from PG036 v4.1), no campaign.
# F0  baseline: harness/sem_rb.sh F0_baseline $HBIT clean   (+10-min idle via sem_campaign sham rows: N_CORR must stay 0)
# F1b calibration (8 bits, held readback):  $X harness/sem_calibrate.tcl $LA 8 1   -> writes harness/calib_ok.txt
#     then harness/sem_rb.sh F1_ev<k> - event F W M  on 3 of the 8 (landing + correction by JTAG)
# F2/F3  harness/sem_drive.sh LA $LA vec 1 204
# F4     harness/sem_drive.sh LK lists/SEM_ER_capacity_events_r119d_test.tcl events 1 12 1      (x3)
# F5     harness/sem_drive.sh LR lists/SEM_ER_replay_events_S2_pne_r119d_test.tcl events 1 300
# F6     same with HBIT=builds/SEM_R_sem-ip-20261127/SEM_R.bit and lists/SEM_R_* (F1 again: calib_ok is per bit sha)
```

## 0. What the catalog actually offers (checked, `ip_query.tcl`, log `ipq_enh.log`)
- Vivado 2025.2 has `xilinx.com:ip:sem:4.1` (SEM Controller, 7-series/Zynq-7000), plus `sem_ultra:3.1`
  (UltraScale only) and `tmr_sem:1.0`. **SEM 4.1 accepts xc7z010clg400-1** (xgui device table) at <= 100 MHz.
- Modes (`CORRECTION_METHOD`): `repair`, `enhanced_repair`, `replace`. **`replace` and `ENABLE_CLASSIFICATION`
  are rejected by the IP validator unless `RETRIEVAL_SHIM = spi_flash_x1`** ("With replace or classification, the
  retrieval shim must not be none"). That shim needs an SPI flash on PL pins; the Zybo Z7's QSPI flash sits on PS
  MIO, so **replace and classification are not buildable on this board**. Usable: repair, enhanced repair.
- `ENABLE_INJECTION=true` requires `INJECTION_SHIM` = `pins` or `vivado_lab_tools`; we use `pins`
  (`inject_strobe` + `inject_address[39:0]`, driven from AXI, see §2).
- Ports (from the generated `.veo`): `status_{heartbeat,initialization,observation,correction,classification,
  injection,essential,uncorrectable}`, byte monitor (`monitor_tx*/rx*`, 8-bit FIFO handshake), `inject_*`,
  `icap_{o,csib,rdwrb,i,clk,request,grant}`, `fecc_*`. The user instantiates ICAPE2 + FRAME_ECCE2 (example
  `sem_0_sem_cfg.v`: FRAME_ECCE2 `FARSRC="EFAR"`, ICAPE2 X32, LOC ICAP_X0Y1 / FRAME_ECC_X0Y0, pblock
  SLICE_X14Y25:X25Y49 + RAMB36_X1Y5:X1Y9). `icap_grant` is the controller's own ICAP-sharing handshake.

## 1. Why a separate build, and why SEM's own injection port
- One ICAPE2 + one FRAME_ECCE2 per device: SEM and the scrubber cannot both own them -> separate bitstream.
- The AXI injector (`Fault_Injection_v1_0_S00_AXI` in `scrubber_wrapper.vhd`) does NOT have its own ICAP engine:
  it drives the scrubber core's arbiter/ICAP controller (`inject_request/grant/start/...` into `scrubber_ip`).
  Keeping it means keeping `scrubber_ip` in the SEM build (a second corrector sharing the ICAP and FRAME_ECC with
  SEM — any correction could then not be credited). Rejected.
- Therefore the SEM build plants with **SEM's error-injection interface** (the method Xilinx specifies for SEM),
  driven over the SAME PS7 M_AXI_GP0 -> 0x43C0_0000 path, from xsdb, by a new small AXI-Lite harness
  (`rtl/sem_axi_harness.vhd`). The injection mechanism differs between arms (SEM's internal RMW vs the injector's
  RMW), so **landing is verified independently by JTAG readback in both arms** (held readback, §4) — that is what
  makes the arms comparable, not the injector.
- PS7 configuration is copied verbatim from `vivado/scrubber_injection_bd.tcl` (same FCLK0 = 100 MHz, same
  `ps7_init`), so `board_up`, DAP recovery and the 0x43C0_0000 window behave as in the scrubber campaigns.
  The AXI interconnect + proc_sys_reset (SRL users) are the same IP as in the scrubber build.

## 2. Build design (`build/sem_build.tcl`, `rtl/`, `constr/sem.xdc`; NOT run yet)
```
PS7 (identical config) -M_AXI_GP0-> axi_interconnect -> [external M_AXI_SEM] --+
                                                                                |
top: sem_top.v (generated by the build from the BD wrapper's port list)        |
  sem_harness_top.v : sem_0 (SEM 4.1) + ICAPE2 + FRAME_ECCE2 + sem_axi_harness.vhd <-+
  icap_clk = FCLK0 (100 MHz, BUFG) = AXI clock (one domain); icap_grant = 1
```
- Two builds: **SEM_ER** (`enhanced_repair`, primary: best SEM possible without external storage) and **SEM_R**
  (`repair`, the mode the coverage model's "SEM-style repair, 99.19 %" stands for). `CLOCK_FREQ=100`.
- `sem_axi_harness.vhd` register map (base 0x43C0_0000, 32-bit):

| off | name | |
|---|---|---|
| 0x00/0x04 | INJ_LO / INJ_HI[7:0] | 40-bit `inject_address` |
| 0x08 | CMD (wo) | b0 strobe (1-cycle `inject_strobe`), b1 clear stamps/counters/sticky, b2 flush monitor FIFO |
| 0x0C | STATUS | [7:0] status_{hb,init,obs,corr,class,inj,ess,unc}; b8 mon FIFO empty; b9 host->SEM FIFO full; b10 sticky txfull seen; b11 sticky FIFO overflow; [31:16] heartbeat edges |
| 0x10 | CYC_NOW | free 32-bit cycle counter (10 ns) |
| 0x14 | T_CMD | cycle of last strobe |
| 0x18 | T_OBS | cycle of last rising `status_observation` |
| 0x1C | T_CORR_R | first rising `status_correction` since clear |
| 0x20 | T_CORR_F | first falling `status_correction` since clear |
| 0x24 | T_UNC | first rising `status_uncorrectable` since clear |
| 0x28 | N_CORR[15:0], N_UNC[31:16] | edges since clear |
| 0x2C | MON_RD (ro, pops) | [7:0] byte, b8 valid — SEM's monitor report stream (4 KiB FIFO) |
| 0x30 | MON_WR (wo) | byte into SEM's monitor command input |
| 0x34 | N_INJ_DONE | falling edges of `status_injection` |
| 0x3C | ID | 0x5E4A_0001 |

- Latency in hardware cycles, not host polls: **detection = T_CORR_R − T_OBS** (SEM enters its correction state
  when FRAME_ECC/CRC flags the frame), **correction = T_CORR_F − T_OBS** (back to observation, frame rewritten).
  The trial enters observation by command right after the plant, so T_OBS is the moment the error becomes
  visible to SEM — the analogue of the scrubber's request-release -> capture (`timed=1`, `hw_scan_us`).
- Bitstream written with `.ll` / `.ebd` / `.msk` (ESSENTIALBITS yes) and archived with the repo's
  `archive_build.sh --run ... --bit ... --dcp ... --dest sem-ip/builds` (it accepts foreign runs; it is read
  from the repo, not modified). `report_utilization -hierarchical` gives SEM controller / harness separately.

## 3. Driving SEM during a trial (`harness/sem_lib.tcl`)
State machine per trial (every step polls STATUS; no command is issued before the previous one completed —
PG036 "Error Injection Interface Commands" rule):
1. `sem_idle` — command *Enter Idle*; wait `status_observation=0` and `status_correction=0`.
2. CMD b1 (clear stamps), CMD b2 (flush monitor FIFO).
3. For each bit of the event: `sem_inject F W b` — command *Error Injection* with the physical-address form
   built from (FAR, word, bit); wait for one falling edge of `status_injection` (N_INJ_DONE +1, ≤ 50 ms).
4. `sem_observe` — command *Enter Observation*; then poll ≤ `-watch` ms (default 2000 = many scans) until
   observation is back with N_CORR stable for 100 ms, or `status_uncorrectable` rises.
5. Read T_OBS/T_CORR_R/T_CORR_F/T_UNC/N_CORR/N_UNC, drain MON_RD into the log (raw report text, escaped), and
   parse SEM's own claims (the `PA`/`LA`/`WD`/`BT` tokens of its correction report) = "what SEM says it fixed".
6. Verdict (host): CORRECTED (corr edge, no unc, back in observation), UNCORRECTABLE (unc), MISSED (no edge in
   window), HUNG (no heartbeat edges / stuck state); after UNCORRECTABLE/HUNG: JTAG readback, then `board_up`,
   next row carries `reprog=1` (same rule as lib.tcl).
- **Command encodings are NOT taken on faith.** The constants in `sem_lib.tcl` (`SEM_CMD`, field layout
  `SEM_LAYOUT`) are my reading of PG036 and are marked UNVERIFIED. Step F1 (§6) calibrates them on silicon: SEM's
  own correction report prints the physical FAR/word/bit it found, and a held JTAG readback shows where the
  plant landed. The campaign script refuses to start unless `calib_ok` is recorded for the bitstream's sha256.
- Monitor back-pressure: if the 4 KiB FIFO fills, SEM stalls on `monitor_txfull` (latency would be distorted).
  The FIFO is drained after every trial and STATUS b10 (txfull ever seen) is logged per row; a row with b10=1 has
  its latency marked invalid.

## 4. Adjudication — the same JTAG readback flow
- `harness/sem_rb_cycle.sh` = copy of `vivado/rb_cycle.sh` with the staging/post scripts replaced:
  `sem_rb_prep.tcl` puts SEM in **Idle** (JTAG and ICAP share the packet processor; SEM must not scan while
  `readback_hw_device` runs — same reason the scrubber is frozen with the hand-off) and prints the identical
  contract line `PREP handoff=1 frames_static=1`; `rb_jtag.tcl` is used UNCHANGED from the repo;
  `sem_rb_post.tcl` returns SEM to observation (or leaves it idle with `keephold`).
- `harness/sem_rb_event_cycle.sh` = copy of `rb_event_cycle.sh`: `held` mode (planted under Idle, readback must
  show EXACTLY the event's bits — landing proof) and `full` mode (after observation: readback must be clean
  under the SEM build's `.msk`), msk looked up in `sem-ip/builds/*/MANIFEST.txt`; `rb_compare.py` unchanged.
- Readback granularity (board-time trade-off): per event for capacity cases, F1 calibration, every UNCORRECTABLE/
  MISSED/HUNG row, and the first 20 replay events; otherwise one readback per block of 25 rows. A residue found
  in a block cannot always be attributed by frame (dry run: replay list has 123 frame clashes within 25-row
  blocks), so a DIRTY block is bisected automatically: its rows are re-run one per readback (`sem_rb.sh event`).
- **Wrong-bit write** = a readback bit that differs from the golden bitstream (unmasked) and is NOT one of the
  planted bits still expected (held) — i.e. SEM wrote a bit nobody asked it to. Counted per arm; the scrubber
  arm's figure comes from its existing JTAG logs on the same lists.

## 5. Lists (same vectors) — `harness/sem_lists.py`
The scrubber lists are tied to the r119d_test build (bit sha / .msk / essential columns). Configuration addresses
are physical, so the SAME (FAR, word, mask) rows are re-used byte-for-byte; `sem_lists.py` only (a) re-checks each
bit against the SEM build's `.msk` (masked -> `neg_masked`, expected NOTLANDED in both arms), (b) tags rows whose
frame holds SEM-controller / harness cells in the SEM build's `.ll` as `self` (excluded from the head-to-head,
reported), (c) writes header `bit_sha256=<SEM build>` + `src_sha256=<scrubber list>` and a per-row
**pre-registered prediction** for SEM_R and SEM_ER (rule: per frame, 1 flipped bit -> correctable; 2 bits in
the same frame -> correctable only by ER when adjacent per PG036's definition, else uncorrectable; >2 ->
uncorrectable). Predictions are written BEFORE the run and compared after.

| run | source (r119d run dir `campaign/2026-11-26_r119d_run/lists/`) | rows |
|---|---|---|
| L-A  stratified single-bit | `campaign_vectors_r119d_test.tcl` (list A, seed 20261124) | 204 (172 injected + sham/ctrl/neg) |
| L-C  last-column set | the `colend` kind of list A (30) + `vivado/collast_final.tcl` targets if F0 shows time | 30–60 |
| L-K  capacity cases A–H | `capacity_events_r119d_test.tcl` (r117b_events.py seed 7, S=2; 12 events incl. A8/A16 variants), ×3 | 36 events |
| L-R  beam replay | `replay_events_S2_pne_r119d_test.tcl` events 1–300 of 655 (CERN-2018 shapes, retargeted) | 300 events |

Dry run of `sem_lists.py` today with the r119d_test build standing in for the SEM build (parsing check only):
list A reproduced the scrubber's own counts exactly (single 102, colend 30, w50ecc 30, w50hclk 10, sham 16,
ctrl 8, neg_refuse 4, neg_masked 4 — the re-masking finds the same 4 masked rows); capacity 12 events, predicted
SEM_R 6 C / 6 U, SEM_ER 12 C; replay (all 655) predicted SEM_R 583 C / 72 U, SEM_ER 610 C / 45 U.
These are the pre-registered predictions' shape; the real ones are regenerated from the SEM build's archive.

Notes: `neg_refuse` rows (columns 19–24, refused by the scrubber's guard) are run on SEM too and reported
separately (SEM has no guard; these are the dynamic AXI-SRL columns: expect either a correction or interference
with live SRL contents — that itself is a finding). `sham`/`ctrl` rows: sham = full trial without the strobe;
ctrl = SEM in idle/observe cycle only; both must show N_CORR=0, N_UNC=0.

## 6. Friday sequence and board time (after the r119d run ends 08:00 and its S8 step has committed)
| step | what | est. |
|---|---|---|
| B0 | build SEM_ER + SEM_R (`build/run_builds.sh`), archive both (maps) | **DONE 2026-11-27, 9 min total (BUILD.md)** |
| F0 | program SEM_ER, init time (status_initialization fall − FCLK up), 10-min idle: N_CORR must stay 0; JTAG baseline readback clean | 20 min |
| F1 | calibration: 8 bits (vary word, bit, minor, column, half, block 0) planted in Idle; SEM report + held JTAG readback must both name exactly those bits -> `calib_ok` | 20–40 min |
| F2 | L-A on SEM_ER (blocks of 25 + JTAG) | 30–45 min |
| F3 | L-C on SEM_ER | 10–20 min |
| F4 | L-K ×3 (36 events) on SEM_ER, held + full readback per event (~1.5 min each) | 55–75 min |
| F5 | L-R 300 events on SEM_ER (UNC rows: readback + reprogram) | 1.5–2.5 h |
| F6 | SEM_R: F0, F2, F4, F5 (repair mode) | 2.5–3.5 h |
| F7 | `sem_report.py`-style tabulation vs r119d numbers on the same rows | host only |
Board total: **≈ 4–5.5 h for SEM_ER alone, ≈ 7–9 h with SEM_R.** If the day is short, F6 drops to L-K + L-R.

## 7. Metrics
- corrected k/n per list and per arm, **Clopper–Pearson 95 %** two-sided (k = rows whose verdict is CORRECTED
  AND whose JTAG readback is clean; n = rows with planted=yes; VOID/NOTLANDED/self excluded and counted).
- Event-level for L-K/L-R: event corrected only if the readback is clean after the window.
- Latency: detection and correction in hw cycles -> µs; median / p95 / max per list; compared with the scrubber's
  `hw_scan_us` (timed=1 rows) — note SEM's detection latency is bounded by one full readback scan.
- Resources: LUT/FF/BRAM/LUTRAM of `sem_0` (+ ICAPE2/FRAME_ECCE2) from the hierarchical report; harness listed
  separately and NOT charged to SEM; scrubber = r119d_prod hierarchical (`scrubber_ip` only, injector excluded).
- Wrong-bit writes (count + addresses), uncorrectable flags, false corrections on sham/ctrl, init time.

## 8. Pass / falsify criteria (pre-registered)
- P1 (SEM sanity): L-A single bits: SEM_ER corrected = all planted rows; any MISSED/UNC on a planted single bit
  -> the SEM setup (not SEM) is suspect; stop and diagnose before comparing.
- P2 (model check): for every L-K/L-R event the pre-registered SEM prediction must match the readback-adjudicated
  outcome. Each mismatch falsifies the coverage model's SEM rule for that shape; ≥ 3 % mismatches -> the modelled
  "SEM-style 99.19 %" is withdrawn and replaced by the measured figure.
- P3 (thesis claim): the 2-D code's advantage is real only if, on the SAME events, the scrubber's corrected set
  strictly contains SEM_ER's on multi-bit-per-frame events and SEM_ER corrects no event the scrubber fails.
  Any event SEM_ER corrects and the scrubber does not -> reported as a counter-example and explained.
- P4: wrong-bit writes = 0 in both arms; ≥ 1 in either is reported with its address and readback.
- P5: sham/ctrl rows 0 corrections, 10-min idle 0 corrections (else SEM sees dynamic frames: §5 / RISKS R3).

## 9. Files (all in `sem-ip/`; nothing in the repo is modified — repo scripts are only READ or CALLED)
- `ip_query.tcl`, `ipq_enh.log`, `ipq_enhanced_repair/` — the catalog/customisation query that was run (no synthesis).
- `build/sem_build.tcl`, `build/run_builds.sh` — the two builds + archive (`archive_build.sh --dest sem-ip/builds`).
- `rtl/sem_axi_harness.vhd` (GHDL analyse+elaborate OK), `rtl/sem_harness_top.v`, `constr/sem.xdc`;
  `rtl/gen_<name>_sem_top.v` is generated by the build.
- Harness (copies/replacements, not patches to the repo):
  `harness/sem_lib.tcl` (replaces lib.tcl for this build: lib.tcl's board_up would write scrubber CTRL words
  into SEM's CMD register), `sem_calibrate.tcl` (F1), `sem_campaign.tcl` (≈ campaign_v3/replay for SEM),
  `sem_rb_prep.tcl` / `sem_rb_post.tcl` (replace rb_prep/rb_post), `sem_rb.sh` (= rb_cycle.sh + rb_event_cycle.sh;
  rb_jtag.tcl and rb_compare.py used unchanged), `sem_adjudicate.py` (residual vs wrong-bit classification on top
  of rb_compare's alignment), `sem_lists.py` (same rows + SEM mask/self/prediction columns), `sem_drive.sh`
  (blocks, adjudication, bisect, board lock).
- Friday command sketch (after 08:00 and the r119d S8 commit):
```
cd /home/jvra/Unipi/thesis-extras/sem-ip && build/run_builds.sh SEM_ER SEM_R
B=$(ls -d builds/SEM_ER_*); L=/home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-26_r119d_run/lists
for x in "campaign_vectors_r119d_test vec" "capacity_events_r119d_test events" "replay_events_S2_pne_r119d_test events"; do
  set -- $x; python3 harness/sem_lists.py --src $L/$1.tcl --form $2 --build $B --out lists/SEM_ER_$1.tcl; done
export HBIT=$B/SEM_ER.bit
harness/sem_rb.sh F0_baseline $HBIT clean                         # F0 (+ 10-min idle via sem_campaign sham rows)
xsdb harness/sem_calibrate.tcl lists/SEM_ER_campaign_vectors_r119d_test.tcl 8 1   # F1, then sem_rb.sh ... event on 3 of them
harness/sem_drive.sh LA  lists/SEM_ER_campaign_vectors_r119d_test.tcl vec 1 204   # F2/F3
harness/sem_drive.sh LK  lists/SEM_ER_capacity_events_r119d_test.tcl events 1 12 1 # F4 (x3)
harness/sem_drive.sh LR  lists/SEM_ER_replay_events_S2_pne_r119d_test.tcl events 1 300  # F5
```
