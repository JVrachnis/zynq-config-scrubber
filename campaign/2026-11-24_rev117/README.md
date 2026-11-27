# Rev. 1.17 integration + first light on silicon (2026-11-24)

Branch `integ/rev1.17` (worktree `fpgaMaster-int`). Integrator log; results are appended as they arrive.

## Stage 1 — integration (no board)

### 1.1 Starting state
- `integ/rev1.17` = `fix/wd-pcalc-bench` (+ `feature/hit-storm`) merged with `fix/alg-veto` (87b310d).
- Working tree: `core_tb_mid_write_race.patch` applied, `EXPECT_ALG_FIX` default true.
- `sim/alg_regress/run.sh`: 48 PASS / 0 FAIL / 4 XFAIL / 1 skipped (run by the supervisor before hand-over).
- `sim/core_tb/run_matrix.sh` (EXPECT_ALG_FIX=true, race patch applied), logs `/tmp/claude-1000/integ/core_tb_S*_G*.log`:

| S | G | result | AUDIT line |
|---|---|---|---|
| 2 | 64 | PASS | 136 write-backs, 0 worse, 0 changed nothing, XPASS 0 |
| 4 | 64 | PASS | 140 write-backs, 0 worse, 0 changed nothing, XPASS 0 |
| 4 | 128 | PASS | 140 write-backs, 0 worse, 0 changed nothing, XPASS 0 |

### 1.2 Merge of `feature/param-2d-hardening` (harness + docs)
- `git merge` automatic, no conflict, no RTL difference introduced (eb05126). `sim/core_tb/build.sh` (S2G64) after the merge: **ALL CHECKS PASSED**, 136 write-backs, 0 worse.

### 1.3 AXI wiring of the new status (Rev. 1.17)
CAPFLAGS, register 0x14 (`slv_reg5`), as implemented:

| bit | source | meaning | cleared by |
|---|---|---|---|
| 2:0 | cap_flags | unchanged (ECCERRORSINGLE, ECCERROR/capture held, CRCERROR) | CTRL b4 |
| 3 | `scrubber_ip.self_fault` | hit-storm self-fault, sticky (Rev. 1.16) | raw reset, CTRL b14 |
| 4 | `corr_guard_dbg(0)` | veto sticky: a subgroup was refused by the syndrome-consistency check | raw reset, CTRL b14 |
| 8:5 | `corr_guard_dbg(4:1)` = `edc_algorithm.veto_count` | vetoed subgroups, mod 16 | never (wraps) |
| 12:9 | `corr_guard_dbg(8:5)` = `syndrome_handler.recount_abort_cnt` | episodes dropped by the handler re-count, mod 16 | never (wraps) |
| 13 | `corr_guard_dbg(9)` | frame-buffer abort sticky (`edc_algorithm.fbuf_abort`) | raw reset, CTRL b14 |
| 18:14 | - | zero | |
| 23:19 | RST_DBG | recovery word, unchanged | |
| 31:24 | PCALC_DBG | unchanged | |

Decisions:
- **CTRL bit 14** keeps its Rev. 1.16 semantics (level; write 1 then 0; the hit-storm detector is held in reset while 1) and now ALSO clears the two sticky bits 4 and 13. It does not touch the two mod-16 counters (they have no reset in the fix/alg-veto modules and survive the watchdog soft reset; software takes differences).
- Bit 4 is latched in `scrubber_ip` from the `veto_event` pulse (new process `corr_guard_p`), not taken from `alg_dbg(7)` as FIX2_NOTES §8 proposed: `alg_dbg(7)` is cleared by the core (soft) reset, so a veto followed by a watchdog fire would lose it. `alg_dbg(7)` is unchanged (ILA net).
- New port chain: `scrubber_ip.corr_guard_dbg(9:0)` -> `scrubber_wrapper` signal -> `fault_Injection_axi_interface.CORR_GUARD_DBG` (default zeros). Observation only: nothing feeds back.
- `sim_wd_near => '0'` in both synthesis wrappers (`scrubber_wrapper`, `scrubber_ip_wrapper`).
- `SELF_FAULT` is a port of `scrubber_wrapper` (hence a pin of the module-reference cell in the block design after `update_module_reference`); it is left unconnected in the BD (no PS interrupt, no package pin: either would change the PS configuration / XDC and was not asked for). Software reads it at 0x14 b3.
- `vivado/lib.tcl` (VL_REV vl3-2026-11-24-r117): helpers `sf`, `vetoinfo`, `guardstr`, `sf_ack`; `vl_pre`/`vl_close` record `sf veto_d rc_d vsticky fbuf` and both row formats (VL, VLE) carry them as the LAST columns. `lib.tcl` now derives the tree from its own location (`::HROOT`) and all 67 scripts source the `lib.tcl` next to them (they sourced the main tree's copy). `vl_selftest.tcl`: 44 checks, 0 BAD.
- Bench with the wiring: `sim/core_tb/build.sh` S2G64 **ALL CHECKS PASSED** (136 write-backs, 0 worse). The wrapper/AXI files have no bench (GHDL stub lacks FRAME_ECCE2/ICAPE2/BUFGCE); they are checked by Vivado synthesis.

### 1.4 Builds (Vivado 2025.2, `vivado/r117_build.sh`, archives in `builds/`)
`build_night.sh` / `matrix.sh` hard-code the main tree; `r117_build.sh` is the same recipe (XDC debug lines stripped, `-shreg_min_size 999`, OOC run of the module reference reset) relative to its own tree. The first build ran `update_module_reference` (port SELF_FAULT added to the BD cell; BD committed).
(table: see 1.5 once all three are built)

## Stage 2 — first light on silicon
Board steps run through `vivado/hrun.sh` / `rb_cycle.sh` with `HOUT=campaign/2026-11-24_rev117` (board lock `/tmp/board.lock`), plain planting only, guard-enabled builds only.

### 2.1 Sanity on `r117_test` — pass criteria (stated before the run)
- `S1_01` `vl_validate.tcl`: every stage gives its expected class (positives PASS; columns 19/20/invalid REFUSED; masked/phantom NOTLANDED; sham SHAM_OK; ctrl CTRL_OK; HOLD kept FAIL; scan paused FAIL; dirty/stale VOID). All 21 positions used were checked against the r117_test maps (`selfupset_ebd.py --query`): positives unmasked + non-essential, negatives masked.
- `S1_02` JTAG readback of the freshly programmed device vs `r117_test.bit` under `r117_test.msk`: **0 differing unmasked bits**.
- `S1_03` idle 360 s after a fresh program (`r117_idle.tcl`): self_fault = 0, veto sticky = 0, veto count = 0, re-count = 0, buffer abort = 0, `wd_fires` = 0 and recovery word CAPFLAGS[23:19] unchanged in every 1 s sample, raw ECC counter +0, scan alive at both ends → `IDLE_QUIET`. Any watchdog fire at idle = finding: stop and analyse.


### 2.1 RESULT — **FAIL at first light; campaign stopped** (2026-11-24 11:18–11:21)
`r117_test` (payload 3b3145df…, WNS +0.275) does not start on silicon: **the golden-parity init sweep never completes** (`init` = 0 for ever), so the scrubber never scans, never detects, never corrects. The new watchdog fires every 2.69 s on that hang (so D9 works: the counter reaches its timeout) and the soft reset re-enters the same endless sweep.

Evidence (all in this directory):

| log | what | result |
|---|---|---|
| `S1_01a_vl_validate_test_ABORTED_dirty_baseline.log` | `vl_validate.tcl`, aborted after 3 rows | every row VOID `dirty_baseline`: raw ECC counter +3.7 M per trial |
| `S1_01b_probe_r117_test.log` | `r117_probe.tcl`, 2 × 1 s at idle after programming | frames +1.05 M/s, **raw ECC events +1.045 M/s** (≈ every frame), filtered +3/s, `init=0`, scan state 0, calculator req/grant 1/1, `wd_fires` 1 → 2; captured FARs 0x800102, 0x000915, 0x00094D, 0x00090A … (block type 1 and non-existent minors: the read has left the scan range) |
| `S1_01c_probe_night_test.log` | same script, same session, `night_test.bit` (control) | `init=1`, scan state 2, raw +0, filtered +0, wd 0, no capture → host, cable, worktree scripts are fine |
| `S1_01d_timeline_r117_test.log` | `r117_timeline.tcl`, 20 ms sampling from the reset pulse | t=17 ms: `init=0`, raw already running, calculator holds the port; `wd_fires` +1 at **t = 2699, 5386, 8086 ms** (period 2.69 s = 2^28 cycles at 100 MHz); `init` never 1; recovery word b19 toggles with each fire; sf=0 veto=0 recount=0 fbuf=0 |

Diagnosis (RTL reading + the captures above): audit item **D7** as implemented in `fix/wd-pcalc-bench`.
- `scrubber_ip.scan_range_p` (new) turns the wrapper's `end_frame_addr` = 0x401BA9 into "the last frame of that column by the geometry table": `bot_col_minors(55)` = 43 → `scan_last_addr` = **0x401BAA**, `scan_end_excl` = 0x401BAB.
- `parity_calculator` now ends the init sweep when `locked_far = end_frame_addr` (the frame just streamed is 0x401BAA).
- On the device, column 55 has **42** frames (minors 0…41, last = 0x401BA9); the table's 43rd entry is the **row pad frame** (`vivado/z7geom.py` header; prjxray part.json). The FAR never reads 0x401BAA: after 0x401BA9 it leaves block type 0 (capture of 0x800102). The compare never matches, the sweep never ends. Before Rev. 1.17 the compare was `next_far = 0x401BA9` (true while 0x401BA8 is streamed), which a real FAR value satisfies.
- The bench cannot see it: its device model gives the last column `COL_MIN` ordinary frames with a regularly incrementing FAR, and `END_BACK_G = 2` encodes the same premise ("0x401BA9 against a last frame of 0x401BAA").
- Same premise in the handler: it is fed `scan_end_excl` = 0x401BAB for its end-of-range flush (`fecc_far = end_frame_addr`), a FAR value the device does not produce either; its other two flush conditions (time-out at a group boundary, memory nearly full) remain.

This is not an integration slip (the merge and the AXI wiring are not involved; `sf/veto/recount/fbuf` read 0, CAPFLAGS[23:19] behaves as before). It is a design premise of the D7 fix that is false on the device, so **no fix was committed** (rule of this stage: only a clearly diagnosed one-line integration bug may be fixed here). All three r117 bitstreams contain it. Stage 2 items 2.2–2.6 were NOT run as record runs.


### 1.5 Build table (whole design, post-route; `builds/<name>_<rev>/`)

| build | config | LUT | FF | BRAM tiles | WNS (ns) | `wd_cnt` in the netlist | maps |
|---|---|---|---|---|---|---|---|
| `r117_test` (023c520+dirty: BD update only) | TEST_MODE_G true, S2 G64 | 4023 | 3501 | 20.5 | +0.275 | yes (29 `wd_cnt_reg` + `wd_ep_cnt_reg`; no "removed" line in the synthesis log) | ok |
| `r117_prod` (9a92262+dirty: sed) | TEST_MODE_G false, S2 G64 | 3960 | 3447 | 20.5 | **+0.060** | yes | ok |
| `r117_s4g64` (9a92262+dirty: sed) | TEST_MODE_G true, S4 G64 | 4797 | 3758 | 37.5 | +0.188 | yes | ok |
| night_test 9573965 (Rev. 1.15, same flow) | test, S2 G64 | 3419 | 3249 | 20.5 | +0.242 | no (0 `wd_cnt_reg` in the committed netlist) | |
| night_prod 9573965 | prod, S2 G64 | 3370 | 3189 | 20.5 | +0.448 | no | |
| Rev. 1.12 figures given | S2G64 / S4G64 | 3289 / 4005 | 3114 / 3339 | 20 / 37 | +0.97 / +0.53 | | |

- Timing is met in all three, with little margin on `r117_prod` (+0.06 ns). Rev. 1.17 costs about +600 LUT / +250 FF over the night builds at S2G64 (+18 % / +8 %) and +790 LUT / +420 FF at S4G64 against Rev. 1.12.
- **Build-flow trap found:** after `update_module_reference` the module-reference IP definition (`…/bd/mref/scrubber_wrapper/component.xml`) carries `TEST_MODE_G = true` as a parameter and the generated instance passes it explicitly, so `sed` on the VHDL default no longer changes the build. The first `r117_prod` came out as a test build (synthesis log: `TEST_MODE_G bound to: 1`, same LUT/FF/WNS as `r117_test`) and was discarded. `r117_prod` above was rebuilt with `r117_build.sh r117_prod mref` (refresh after the sed; log: `bound to: 0`), and `vivado/scrubber2025` was restored from git afterwards. Rule: **every configuration made by sed on a wrapper generic needs `mref`; always grep the synthesis log for the bound value.** S and G are package constants and are not affected (`subgroups_per_group bound to: 4` in the s4g64 log).
- All three bitstreams contain the D7 end-of-range defect of §2.1 and do not run on the device.


### 2.1b Mechanism check on a DIAGNOSTIC build (`r117dA_test`) — not a fix, not a record run
To turn the diagnosis from a reading into a demonstrated cause, one bitstream was built from the committed tree plus `r117dA_diagnostic.patch` (one statement of `scan_range_p` commented out: `scan_last_addr` = `end_frame_addr` = 0x401BA9, the last real frame; `scan_end_excl` = 0x401BAA). The patch is NOT committed to the RTL; the bench's last-column check is expected to disagree with it (its model has an ordinary frame at 0x401BAA).

Prediction, stated before the run: on `r117dA_test`, `init` = 1 within milliseconds of the reset pulse, raw ECC counter static at idle, `wd_fires` = 0 over the timeline. If the prediction fails, the diagnosis is incomplete.
If it holds, three preview steps on the same diagnostic bitstream, with the pass criteria of §2.1 (`D1_02` vl_validate, `D1_03` JTAG baseline, `D1_04` idle 360 s). They say whether anything ELSE in Rev. 1.17 misbehaves on the device; they are not campaign figures.

Results on `r117dA_test` (archive `builds/r117dA_test_8c01c0b+dirty/`, payload in its MANIFEST, WNS +0.275; bench with the patch: default `END_BACK_G=2` FAILS — `TIMEOUT waiting for correction: post-golden-re-init single-bit (frame 37, col 1)` — and `END_BACK_G=1` gives ALL CHECKS PASSED, 136 write-backs, 0 worse; logs `/tmp/claude-1000/integ/dA/{a,b}.log`):

| step | log | criterion | result |
|---|---|---|---|
| mechanism | `D1_01_timeline_r117dA_test.log` | init=1 in ms, raw static, wd 0 | **holds**: t=17 ms `init=1`, scan state 2, raw +0, `wd_fires` 0 over 9 s → the D7 compare value is the cause of §2.1 |
| verdict layer | `D1_02_vl_validate_r117dA_test.log` | each stage its class | **3 ok / 23 BAD**, all 23 from one cause: the first column-55 vector (0x401B84 w30 b4) is detected and **never corrected** (FAIL: `ecdone_d=0`, 37 re-captures, `clean=0`), the frame stays dirty and every later row is VOID `dirty_baseline` (the layer working as designed). Row 1 (0x401A84, column 53) PASS: raw+3, ecdone+1, exact=1, `hw_cor_us`=72. Reproduced after the script's own reprogram ("same trial after reprogram": FAIL again) → column 55: 0/2 corrected, both visibly. Stage 8 column ends in columns 27/53/54: captured FAR as predicted, clean afterwards (6/6); 0x401BA8/9, 0x001BA8/9 w21 b8: raw+0 (masked positions, as on the night builds). |
| JTAG baseline | `D1_03_*` | 0 bits | **0 differing unmasked bits** vs `r117dA_test.bit` (alignment 100 %) |
| idle 360 s | `D1_04_idle360_r117dA_test.log` | IDLE_QUIET | **IDLE_QUIET**: 354 samples, 0 changes, `wd_fires` 0, self_fault 0, veto sticky/count 0, re-count 0, buffer abort 0, recovery word unchanged, raw +0, 3.5e8 frames scanned |
| column-55 single, JTAG-adjudicated | `D1_05_rb_col55_single_r117dA_test.*` | (diagnostic) | event FAILED visibly (`skipped=1`, `ecdone_d=0`, `clean=0`, veto 0, re-count 0, wd 0); JTAG readback: **exactly the planted bit** (0x401B84 w30 xor 0x10) and nothing else → **0 wrong bits written**; the no-progress mark-and-skip (D8) is in force (`skip=1` in the live word) |

Reading: with the init sweep ended on a real FAR the rest of Rev. 1.17 comes up and is quiet at idle (no spurious watchdog fire in 6 min, no self-fault, no veto), a single outside column 55 is corrected exactly, and the end-of-range column fails SAFE (nothing wrong written, upset left in place and declared) instead of silently mis-correcting as the night builds did — but it does not correct. So the one-statement change is **not** a fix: the end-of-range column (pad frame in the bounded pass but not in the golden sweep, handler flush address 0x401BAA/B that the FAR never shows) needs a design decision by the RTL side, and the bench model needs the device's real row end (42 frames + pad frame, FAR leaving block 0) or it will stay blind to this class.


### 2.1c The failing record build as found, by JTAG
`S1_02_rb_asfound_r117_test.*`: `r117_test` programmed, frozen (the test-freeze hand-off works even while the calculator hangs: `PREP handoff=1`), whole-device JTAG readback: **0 differing unmasked bits** vs `r117_test.bit`. The endless read does not write anything. After the thaw the hang is back (`init=0`, raw +308 713 in 300 ms, capture FAR 0x800102, `wd_fires` 1).

### 2.2–2.6 Status of the planned first-light items

| item | status | what is known anyway |
|---|---|---|
| 2.2 watchdog `wd_test.tcl`, n ≥ 5 | **not run** (no working record build; needs scan-stalling targets of the same placement) | On the hang of §2.1 the watchdog fires for the first time on silicon: `wd_fires` +1 at 2699 / 5386 / 8086 ms after the reset pulse (period 2.69 s, 20 ms host grid), recovery-word parity bit toggling; the soft reset re-enters the same hang, so "resumes correctly" is NOT shown. No fire in 360 s of idle on the diagnostic build. |
| 2.3 column-55 mis-correction reproducer, n ≥ 10 per build; frames 0x401BA9/A | **not run** | diagnostic build only: 0x401B84 w30 b4 not corrected 3/3 (2 in `D1_02`, 1 JTAG-adjudicated in `D1_05`: 0 wrong bits, upset left, skip declared). 0x401BAA is not a frame of the device (§2.1). |
| 2.4 stratified list A on test and prod | **not run** (lists for the r117 placements not generated either) | — |
| 2.5 capacity A–H | **not run** | — |
| 2.6 four-frame CERN_0-shaped pattern, n ≥ 30 | **not run** | — |
| replay probe | **not run** | — |

Board time used: 11:18–11:43 (25 min of the 3 h).

### 2.7 Board state at the end (11:43)
The record build cannot be left running (it never initialises), so the board was left on the last known-good archived bitstream: **`night_test.bit`** (sha256 a90e4023…, `builds/night_test_9573965`), programmed by `F1_01`, whole-device JTAG readback **0 differing unmasked bits**, thawed: `init=1`, scan alive (46 720 frames / 30 ms), raw +0, `wd` 0; `F1_02` (attach, 30 s): IDLE_QUIET. `/tmp/board.lock` removed, no xsdb / hw_server / vivado process.

### 3. For the RTL side (hand-over)
1. **D7 must be redone against the device's row end.** Facts: bottom column 55 has 42 frames (last 0x401BA9); `device_geometry_pkg` counts 43 because the bounded pass reads the row pad frame too; the FAR never shows 0x401BAA or 0x401BAB (after 0x401BA9 the read is in block type 1: capture 0x800102). An init sweep that must also take the pad frame cannot end on a FAR compare — it needs a frame count (as the bounded passes have) or the old compare one frame earlier plus an explicit count of the remaining frames. The handler's end-of-range flush has the same problem.
2. **The bench model must reproduce the row end** (42 frames + pad frame, FAR jumping out of block 0, raw ECC flag on what follows); `END_BACK_G` should be set from the device, not from the table. As it is, the matrix passes on an RTL that cannot initialise on silicon — and with the diagnostic patch `END_BACK_G=1` passes while column 55 does not correct on silicon.
3. On the diagnostic build column 55 fails safe but does not correct (0/3). Whether that is the golden/pass parity inconsistency (pad frame in one and not the other), the handler flush, or the column itself (the night builds needed up to 61 cycles there and mis-corrected silently) is open; `D1_05` shows `skipped=1`, `ecdone_d=0`, veto 0, re-count 0.
4. `r117_prod` closes timing with +0.06 ns only.
5. Build flow: a wrapper generic changed by sed needs `update_module_reference` (§1.5).
6. Everything outside the end-of-range column looked right in the little that was run on the diagnostic build (idle quiet 6 min, single corrected exactly with `hw_cor_us` 72, column-end captures as predicted, guard/NOTLANDED classes not reached because of the dirty frame). That build exists (`bitstream/r117dA_test.bit`) if a preview of items 2.2 / 2.5 / 2.6 away from column 55 is wanted before the D7 rework; I did not run them (stop rule of this stage).

Offline re-checks with the AXI wiring in the tree: `sim/core_tb/build.sh` S2G64 ALL CHECKS PASSED (136 write-backs, 0 worse); `sim/alg_regress/run.sh` 48 PASS / 0 FAIL / 4 XFAIL / 1 skipped; `tclsh vivado/vl_selftest.tcl` 44 checks, 0 BAD. The S4 matrix was not repeated after the wiring (observation-only logic).


---

## Stage A (Rev. 1.17b) — ground truth at the row ends, then the D7 rework

### A.1 Measured facts (written before the design; board 11:50–11:58, logs `A1_0*`)
Sources: (a) `devicefiles/Zynq7010_fecc_far_sequence.txt` (ILA, 2026-08-29, golden-init sweep, FAR one cycle before each SYNDROMEVALID pulse); (b) `A1_02_rowend_cap_night_test.log`, `A1_03_rowend_cap_r117dA_test.log` (`vivado/r117b_rowend_cap.tcl`: one bit planted under HOLD, every unfiltered AXI capture read for 400 ms = FAR / flags / syndrome in the pulse cycle, bit removed by the same XOR, `restored_clean=1` in all 19 rows); (c) the four whole-device JTAG readbacks of this directory; (d) `A1_01_c55_parity_r117dA_test.log` (`vivado/r117b_vec.tcl`, plain singles on the diagnostic build).

| question | measured |
|---|---|
| frames in column 55 | **42 real frames per half** (minors 0…41, last 0x001BA9 / 0x401BA9). Bottom column 0 also has 42. The table's 43 (top 55, bottom 0, bottom 55) counted the FAR values of a continuous sweep, i.e. one row pad frame each. |
| FAR at the pulse of frame F (capture path) | F+2 inside a column. Mid-row column end (col 53, 36 frames): 0x401AA2 → 0x401B00, 0x401AA3 → 0x401B01 (no hold). |
| FAR at the **top** row end | 0x001BA7 → 0x001BA9, **0x001BA8 → 0x001BA9 (FAR holds)**, **0x001BA9 → 0x400000**. ILA sequence of the sweep (one cycle earlier): …1BA8, 1BA9, **1BA9**, **400000, 400000**, 400001 … = frame 0x1BA9, two pad frames, frame 0x400000: the first pad frame carries the held address 0x001BA9, the second the next half's first address. |
| FAR at the **bottom** row end (end of the scan range) | 0x401BA7 → 0x401BA9, **0x401BA8 → 0x401BA9 (hold)**, **0x401BA9 → 0x800000** (block type 1). FAR never shows 0x401BAA / 0x401BAB. Same shape as the top end; the address after the hold is outside block 0. |
| flags / syndrome of the last real frames | normal: 0x401BA9 w50 b3 / b0 / b12 → syndrome 0x1008 / 0x1001 / 0x1000, ECCERROR set, same for 0x001BA8/9, 0x401BA8. Word 50 of minors 40/41 holds real cells (the only unmasked 32 bits of those frames); w21 b8 there does not land. |
| pad frame data / flags | all-zero in 4/4 JTAG readbacks (both pad frames after each half of block 0) and in the bitstream's FDRI stream; **no flag and syndrome 0**: 3 s of idle on a clean device with 43-frame passes over top and bottom column 55 (night_test and r117dA_test: 2.9 M frames each) leaves the capture latch empty and the raw counter at +0. Content is constant (no cells behind it). |
| frames streamed per bounded pass | by construction `pass_frames` (+ the dummy frame): with the table's 43 a column-55 pass = 42 frames + the first pad frame; a bottom-column-0 pass = 42 frames + frame 0x400080 (column 1, phantom, all-zero). The continuous init sweep 0x000900…0x401BA9 = 1316 + 2 pad + 1932 = **3250 frames** (the ILA file has 3250 pulses). |
| night_test at 0x401BA9 | never read: w50 b3 planted, raw +0, no capture (old range test ends every column-55 pass after 0x401BA8) — audit D7 confirmed on silicon. |
| r117dA_test, plain singles (`A1_01`) | **bottom column 55: 0/8 corrected** in every frame tried (minors 4, 5, 8, 27, 38, 39, 40, 41; even and odd): raw +345…1078, `ecdone` 0, veto 0, re-count 0 → no correction episode is ever started. **Top column 55: 4/4 corrected exactly** (minors 4, 5, 38, 39; `hw_cor_us` 48–84), 0x001BA8 w50 corrected exactly (raw +3, ecdone +1; reported FAIL only because the harness expects a capture at far+2 = 0x001BAA), **0x001BA9 w50 not corrected: 3 vetoes** (veto sticky set), upset left. |

Reading (to be reproduced in the bench before it counts):
1. **Attribution of the row's last frame.** `attributed_frame` = (FAR one cycle before the pulse) − 1. Because FAR holds, the pulse of 0x…1BA9 is attributed to 0x…1BA8: the algorithm is sent to the wrong (clean) frame; Rev. 1.17's syndrome veto refuses the write (top: 3 vetoes). The last frame of each half cannot be corrected by any revision so far.
2. **Pad-frame pulse at the bottom end.** With 43-frame passes the pad frame's pulse arrives with FAR 0x800000; `attributed_frame` ignores the block bits and returns 0x000000 = "minor 0, no error", which the handler takes as the first frame of a new group and clears `syndromes_in_group` just before the pass-completion flush → nothing is flushed, no episode (bottom column 55: 0/8, `ecdone` 0). At the top end the same pulse shows 0x400000 → attributed 0x001BAA (minor 42 of a "43-frame" column), harmless. The night builds flushed earlier on `fecc_far = end_frame_addr` (0x401BA9 shown at the pulse of 0x401BA7), which is why they did start episodes there — with the D1 garbage parity.
3. The pad frame never needs to be read by a bounded pass: 42 frames is the column.

### A.2 Design decision (Rev. 1.17b)
- `device_geometry_pkg`: the table means **real frames** — top 55, bottom 0, bottom 55: 43 → 42. Bounded passes, the masked-frame validity filter and the injector guard then describe the device; no pass reads a pad frame.
- Init (golden) sweep: bounded by a **frame count** computed from the table for `start_frame_addr … end_frame_addr` inclusive, plus 2 pad frames per row end crossed (3250 on the device); it ends on operation completion like every bounded pass. No FAR compare is left on the device's paths (the calculator keeps it only for the legacy unbounded pass, `pass_frames = 0`, which no in-range column uses). The two pad frames inside the sweep are zero; the first is XORed into top column 55's golden word (no effect), the second is overwritten by frame 0x400000.
- Handler: its `fecc_far = end_frame_addr` flush is disabled (address tied to all-ones); the flush is the bounded pass's completion, as for every other column.
- Attribution: a pulse whose FAR equals the FAR of the previous pulse **and** is the last minor of column 55 belongs to that frame itself (row end), not to FAR − 1.
- D1 (`start_calc` cleared on every exit) kept.

### A.3 Rework as committed (fc194a4) and bench evidence
RTL (comments "Rev. 1.17b"):
- `rtl/v1.8/device_geometry_pkg.vhd`: top 55, bottom 0, bottom 55 = 42; new `sweep_frames(first, last, top, bot)` (frames streamed by a continuous read from `first` to the end of `last`'s column, +2 pad frames when it crosses from the top into the bottom half; device: 3250) and `row_last_frame()`.
- `parity_calculator.vhd`: new port `init_frames`; `icap_num_of_frames` = `init_frames` during the init sweep; one signal `bounded`; the op-completion exit serves the init sweep too; the `locked_far = end_frame_addr` exit is left for the legacy unbounded read only (not reachable on the device). D1 hunks untouched.
- `scrubber_ip.vhd`: `scan_range_p` (0x401BAA/0x401BAB) removed, `init_frames_p` added; calculator gets `end_frame_addr` as it comes; handler `end_frame_addr` tied to all-ones (flush = `parity_calc_done` of the bounded pass); `mask_reg`: when the FAR sampled for a pulse equals the FAR sampled for the previous pulse of the same ICAP operation and is the last minor of column 55, the pulse is attributed to that frame (4 registers + a compare).
- Not changed: scan driver (wrap test on `end_frame_addr` = 0x401BA9), handler, algorithm, golden/calc memories, injector (its guard reads the same table: 0x…1BAA is now refused as invalid).

Bench (`sim/core_tb/core_tb.vhd`): the device model now streams the measured row end (FAR hold at the row's last frame, two all-zero unflagged pad frames carrying the held address and 0x400000 / 0x800000, block 1 = flagged garbage, every other valid block-0 frame zero and unflagged) from a device table of its own (`DEV_COLS`, z7geom/prjxray, not the RTL package); the DUT runs **with its production geometry table**; `END_BACK_G` removed. `GEOM_G=0`: bottom columns 54 (30) + 55 (42), start 0x401B00, `end_frame_addr` 0x401BA9 as in `scrubber_wrapper.vhd`; `GEOM_G=1`: top column 55 + bottom column 0 (row end and change of half inside the range, init sweep through the pad frames). Section 2 rewritten: last column first frame double-bit, single, last three frames, check bits and overall-parity bit of the last two frames, double-bit in the last frame, same-subgroup pair with the last frame, S adjacent frames ending with the last frame; at `GEOM_G=1` the same at the top row end plus the two frames either side of the pad frames. `run_matrix.sh` runs every (S,G) at both geometries.

| bench run | result |
|---|---|
| Rev. 1.17 RTL as merged (4d6942f), `rowend_evidence.sh r117` | **FAIL** `golden-parity init never completed` (scan range line: `end_frame_addr=4201385 -> last frame 4201386 (column of 43 frames)`) — the silicon failure of §2.1 |
| 4d6942f + `r117dA_diagnostic.patch`, `rowend_evidence.sh diag -gSECTION_G=2` | **FAIL** `TIMEOUT waiting for correction: D1: single bit in the last column (idx 60)`; log: three `SHDBG entry` lines, no flush, then `mark-and-skip: group skipped after 3 episodes without effect (had_write='0')` — the silicon signature of `D1_05`/`A1_01` (skip declared, ecdone 0). `-gGEOM_G=1`: `TIMEOUT … ROW END: LAST frame of the scan range`. (The minor-0 frame of the column is corrected in the bench; not tried on silicon.) |
| rework with the row-end attribution disabled (scratch copy, `if false`) | **FAIL** `TIMEOUT … ROW END: LAST frame of the scan range (end_frame_addr itself)`; next-to-last passes — silicon: top 0x001BA9 vetoed ×3 |
| rework, `run_matrix.sh` | **PASS** S2G64 geom 0 / 1: 143 / 148 write-backs, 0 worse; S4G64 geom 0 / 1: 149 / 156, 0 worse; `ALL CHECKS PASSED` ×4 (GEOM 1 skips check (c) of section 1: both columns share a golden slot, the hook then stages section 5's case) |
| `sim/alg_regress/run.sh` | 48 passed, 0 failed, 4 XFAIL, 1 skipped (unchanged) |

Scratch logs: `/tmp/claude-1000/r117b/` (`m_*/core_tb_S*_geom*.log`, `ev*/`, `algreg.out`).
Not covered by the bench: the cycle at which FAR steps relative to the pulse (model: 4 word cycles after it, as before; the AXI capture reads F+2 in the pulse cycle) — the handler's sampling points were not touched; a lone single-frame read of the row's last frame by another ICAP client (attributed to its neighbour as before; the handler's re-count drops such an entry).


## Stage B (Rev. 1.17b) — first light
Steps through `vivado/r117b_fl.sh` (= `hrun.sh` / `rb_cycle.sh` / `rb_event_cycle.sh` with `HOUT` here, board lock, guard-enabled builds, PLAIN planting, verdict layer). Board time starts 12:27.

### B.1 Sanity on `r117b_test` — pass criteria (written before the run)
- `B1_01` timeline (`r117_timeline.tcl 9`): `init=1` at the first sample (≤ ~20 ms after the reset pulse), raw counter static, `wd_fires` 0 for 9 s.
- `B1_02` `vl_validate.tcl` (stage-8 list via `VLV_COLEND`, positions checked against the r117b_test maps: all positives unmasked + non-essential, negatives masked; 0x400DA3 dropped — essential in this placement): every stage its class (positives PASS **including the column-55 rows that failed on r117dA**, guard REFUSED, masked/phantom NOTLANDED, sham SHAM_OK, ctrl CTRL_OK, HOLD kept FAIL, scan paused FAIL, dirty/stale VOID); stage 8 captures as measured in A.1 (0x401BA8 → 0x401BA9, 0x401BA9 → 0x800000, 0x001BA8 → 0x001BA9, 0x001BA9 → 0x400000) and clean afterwards.
- `B1_03` JTAG readback of the freshly programmed device: 0 differing unmasked bits.
- `B1_04` idle 300 s (`r117_idle.tcl 300`): IDLE_QUIET = recovery word unchanged, `wd_fires` 0, self_fault / veto sticky / veto count / re-count / buffer abort all 0, raw +0, scan alive at both ends.
STOP rule: any of — no init, a watchdog fire at idle, self_fault at idle, a veto on a single-bit vector, a result worse than the night builds — stops record runs.

### B.1 RESULT on `r117b_test` — **STOP at `B1_02`** (12:27–12:29); diagnosis; one fix (Rev. 1.17c)
Builds r117b (fc194a4 / a9dd3f5+sed, `vivado/r117b_builds.sh`, mode verified from the OOC synthesis log): `r117b_test` WNS +0.371 (TEST_MODE 1, S2 G64), `r117b_prod` +0.451 (TEST_MODE 0), `r117b_s4g64` +0.439 (S = 4). Archived in `builds/`. **Superseded by r117c below — they do not correct bottom column 55.**

| step | result |
|---|---|
| `B1_01` timeline | **init = 1 at t = 16 ms**, scan state 2, raw +0, `wd_fires` 0 over 9 s → the count-bounded init sweep works on the device (Rev. 1.17 never initialised) |
| `B1_02` vl_validate | row 1 (0x401A84, col 53) PASS exact; **row 2 (0x401B84 w30 b4, bottom column 55) FAIL**: raw +346, `ecdone` 0, veto 0, re-count 0, 37 re-captures — same signature as r117dA; every later row VOID `dirty_baseline`; run stopped by hand. STOP rule applied: no record runs. |
| `X1_01` live word after the same flip | `skip=1` 8 ms after planting, filtered +3, `ecdone` +0, `alg_dbg` 00: three entry-less episodes, then mark-and-skip. Fail-safe (nothing written; bit removed by XOR, clean). |
| `X1_02` / `X1_03` top column 55 | 0x001B84: corrected (raw +3, ecdone +1). **0x001BA7 3/3, 0x001BA8 w50 3/3, 0x001BA9 w50 b3 3/3 and b12 3/3 PASS, exact, `hw_cor_us` 48, veto 0** — the top half's last frame, vetoed 3× on r117dA, is corrected (table 42). |

**The bench passed and silicon did not: my row-end model was wrong by one clock cycle.** A.1 took the FAR "at the pulse" from the AXI capture (pulse cycle) and assumed the handler's sampling point (one cycle earlier) showed the held address. ILA build `r117b_ila15` (`vivado/insert_ila15.tcl`: the test configuration + 71 probe bits, every clock, depth 8192, trigger = handler stores an entry; WNS +0.398; captures `X2_0*.csv`, decoded by `vivado/ila15_events.py`):

| capture | what the device does |
|---|---|
| `X2_03` col 53, upset in minor 26 | ordinary frames: **FAR steps IN the pulse cycle** (F+1 the cycle before the pulse of frame F, F+2 from the pulse on); ECCERROR is a level until the next pulse. The handler flushes and leaves `store_error` two cycles after the pulse of the column's next-to-last frame (FAR = next column base; its "time-out" counter is always 0: the constant 128 does not fit its 7 bits), accepts its compare pass after the scan pass's two done pulses, one fifo write, correction done 5166 cycles after detection. |
| `X2_04` top col 55, minor 32 | 0x001BA7 → FAR 0x001BA9 at its pulse; 0x001BA8: FAR stays 0x001BA9; **FAR 0x001BA9 → 0x400000 ONE CYCLE BEFORE the pulse of 0x001BA9**; attribution = `attributed_frame(0x400000)` = last minor of top column 55 by the table = 0x001BA9 (0x001BAA with the old 43 → the three vetoes of A.1); flush at the pass's done pulse; corrected. |
| `X2_02` bottom col 55, minor 32 | the same shape: **FAR 0x401BA9 → 0x800000 one cycle before the pulse of 0x401BA9**. `attributed_frame` ignores the block bits: 0x800000 → 0x000000, masked, "minor 0, no error" = first frame of a new group → `syndromes_in_group` 1 → 0 one cycle later → done pulse finds nothing to flush → handler back to idle without an episode; repeated every pass, third time mark-and-skip. This — the pulse of the last REAL frame, not a pad frame — is why no upset in bottom column 55 was ever flushed on r117dA / r117b. (The night builds end that pass one frame earlier and flush on `FAR = 0x401BA9`.) |

Corrections to A.1: the FAR hold is real (0x…1BA8's pulse) but lasts until one cycle before the next pulse, not across it; a bounded 42-frame pass produces 42 pulses and no dummy-frame pulse; the Rev. 1.17b "two pulses with the same FAR" rule never fired at a pulse on the device and is removed.

**Rev. 1.17c** (one fix cycle, bench first):
- Bench: device model FAR timing as captured (`FAR_SI_G`, default true): FAR steps in the pulse cycle; at the last frame of a half-row one cycle before the pulse. With it the bench **fails on the Rev. 1.17b RTL**, and exposes a second, latent defect of the same family: the masked-frame filter is evaluated again one cycle after the pulse, when `attr_r` already names the next frame (the code comment said the identity held; on the device it does not) — a flagged masked frame starts an entry-less episode every pass and gets its column skipped (bench: skip on a clean device, the modelled dynamic frame; on silicon no masked frame is flagged today, idle is quiet).
- RTL: (1) `attributed_frame`: FAR 0x800000 (first address of block type 1) → last minor of bottom column 55; (2) `mask_reg`: `attr_r` is held through the cycle after a pulse; (3) the 1.17b hold rule and its four registers removed. Table (42), count-bounded init sweep, tied-off handler compare stay.
- **Third defect, found by the bench as soon as it had the device's FAR timing, then confirmed on silicon** (`X3_01`, r117b_test, plain, landing checked): two upsets in one mid-row column, one of them in the column's LAST frame — 0x401A84 + 0x401AA3 (bottom 53): **FAILED**, `ecdone` 0, **10 re-count aborts**, skip declared, both frames left; the control pair 0x401A84 + 0x401A90: CORRECTED, 2/2 exact. Cause (ILA `X2_03`): the handler's "FAR at a group boundary" flush fires at the pulse of the next-to-last frame (FAR leads by two frames), so the last frame is never in the flushed group; the Rev. 1.17 re-count then sees one flagged frame more than stored in every compare pass and drops every episode. Safe, but a legitimate two-frame event is never corrected (regression of Rev. 1.17 against the night builds' behaviour for this pattern). RTL (4): the handler's FAR input and its end address are tied to constants that never match — it flushes on the bounded pass's completion only, which is the path the ILA shows working for top column 55 (`X2_04`: flush at the done pulse, corrected) and the only path the bench had ever exercised.

Bench evidence, Rev. 1.17c (bench with `FAR_SI_G` = true; scratch logs `/tmp/claude-1000/r117b/evc*`, `m_*`):

| RTL | result |
|---|---|
| Rev. 1.17b as built (fc194a4), `rowend_evidence.sh fc194a4 -gSECTION_G=2` | **FAIL** `restart: device not quiet` — mark-and-skip on a clean device (masked-frame filter one cycle late) |
| this tree, 0x800000 branch of `attributed_frame` disabled | **FAIL** three entry-less episodes, mark-and-skip, `TIMEOUT … first frame of the last column` — the silicon signature of `B1_02` / `X1_01` |
| this tree, `attr_r` hold disabled | **FAIL** mark-and-skip on a clean device (2× before the first check) |
| this tree, handler FAR not tied off (state before fix 4), S2G64 / S4G64 geom 1 | **FAIL** `SHDBG RECOUNT abort: compare pass saw 2 flagged frame(s), stored 1` ×3, mark-and-skip, `TIMEOUT … two same-subgroup frames, one of them the last frame` — the silicon result of `X3_01` |
| this tree | see the matrix line below |
| this tree, `run_matrix.sh` | **PASS** S2G64 geom 0 / 1: 145 / 150 write-backs, 0 worse; S4G64 geom 0 / 1: 151 / 158, 0 worse (`ALL CHECKS PASSED` ×4, silicon FAR timing, new check "a frame and the LAST frame of the same column") |
| this tree, `sim/alg_regress/run.sh` | 48 passed, 0 failed, 4 XFAIL, 1 skipped |

### B.2 First light on the r117c builds (8d47f06) — pass criteria, written before the runs
Logs `C*`. Same harness and rules as B.1; the STOP rule stands (and the one fix cycle is spent: a failure now is reported, not fixed).
- `C1_01..04` sanity on `r117c_test`: as B.1 (init ≤ ~20 ms; vl_validate every stage its class incl. the column-55 positives and the row-end captures; JTAG baseline 0 bits; idle 300 s IDLE_QUIET).
- `C2` watchdog: `wd_screen.tcl` (search, not a record) finds bits that stall the scan on this placement; then `wd_test.tcl 5 9000` on them: every inj trial that stalls must be `WD_RECOVERED` (wd_fires advanced, scan back, init 1, canary detected) with the host only observing; sham / ctrl `WD_QUIET`; n ≥ 5 recovered trials; JTAG readback clean afterwards. `NO_WD` on any stalled trial = fail. Time-to-fire is a host figure (~100 ms grid; nominal 2.68 s).
- `C3` last column, on `r117c_s4g64` and `r117c_test`, n = 10 each, plain, `rb_event_cycle.sh … full full`: single 0x401B88 w24 b6; the two-frame event 0x401A84 w20 b3 + 0x401B84 w27 b3; singles 0x401BA8 / 0x401BA9 / 0x001BA8 / 0x001BA9 w50 b3; plus the column-end pair of `X3_01` (0x401A84 + 0x401AA3). Pass: every event CORRECTED with all frames exact, veto / re-count / skip 0, and the whole-device JTAG readback after the block shows **0 differing unmasked bits** (upset removed, nothing wrong written).
- `C4` stratified list A (`gen_vectors.py --n 160 --avoid-essential`, seed 20261124, one list per build) on `r117c_test` and `r117c_prod`, `campaign_v3.tcl` with injector readback and hardware timing: every kind its expected verdict; PASS rate per stratum with Clopper–Pearson 95 %; self_fault / veto / re-count / watchdog counts 0 on singles; JTAG readback after the block 0 bits (test build; the prod build has no TEST_FREEZE hand-off, so there the per-vector injector readback is the restore evidence and the JTAG readback is taken after a reprogram-free freeze attempt only if the hand-off is granted).
- `C5` capacity (FINDINGS 14.2 A–H, `r117b_events.py`, plain, landing by readback) on `r117c_test`: A, B, C, D, F, E′, H CORRECTED (as the old table); E and G not corrected, declared (skip), no wrong bit. A positive case vetoed or skipped = regression.
- `C6` CERN_0 shape in bottom column 44, n = 30, plain, JTAG-adjudicated: 0 wrong bits; veto / re-count counters reported. (The original column-19 partial-view race cannot be staged: column 19 is refused by the guard and no guard-disabled build is used.)

### B.2 RESULTS (r117c builds; board 13:02 →)
Builds (`vivado/r117b_builds.sh r117c_*`, each with `update_module_reference`, mode from the OOC synthesis log; archives `builds/r117c_*`):

| build | config (verified) | LUT | FF | BRAM tiles | WNS (ns) |
|---|---|---|---|---|---|
| `r117c_test` (8d47f06) | `TEST_MODE_G bound to: 1`, S 2, G 64 | see 1.6 | | | +0.337 |
| `r117c_prod` (8d47f06 + sed) | `TEST_MODE_G bound to: 0`, S 2, G 64 | | | | +0.180 |
| `r117c_s4g64` (8d47f06 + sed) | `TEST_MODE_G bound to: 1`, `subgroups_per_group bound to: 4`, G 64 | | | | +0.860 |

| step | criterion | result |
|---|---|---|
| `C1_01` timeline | init ≤ ~20 ms, raw static, wd 0 | **PASS** init = 1 at the first sample, wd 0 over 9 s |
| `C1_02` vl_validate | every stage its class | **PASS** `VL_VALIDATE: 26 checks, 0 BAD` — column-55 positives PASS; guard REFUSED ×3; masked / phantom NOTLANDED ×4; sham / ctrl ok; HOLD kept FAIL; scan paused FAIL; VOID ×2; stage 8: all nine column- and row-end captures as predicted (0x401BA8 → 0x401BA9, 0x401BA9 → 0x800000, 0x001BA8 → 0x001BA9, 0x001BA9 → 0x400000) and **clean after release** (the last two frames of each half are corrected) |
| `C1_03` JTAG baseline | 0 bits | **PASS** 0 differing unmasked bits |
| `C1_04` idle 300 s | IDLE_QUIET | **PASS** 296 samples, 0 changes, `wd_fires` 0, self_fault / veto / re-count / buffer abort 0, raw +0 |
| `C3_01` last column, `r117c_test`, 10 × 7 events, plain | all CORRECTED + exact, counters 0, JTAG 0 bits | **PASS with one harness observation.** 0x401B88 w24 b6 10/10; 0x401A84 + 0x401B84 10/10 (20/20 frames); 0x401BA8, 0x401BA9, 0x001BA8, 0x001BA9 w50 b3 10/10 each; veto / re-count / watchdog / self_fault 0 throughout; **JTAG readback after the 70 events: 0 differing unmasked bits.** Column-end pair 0x401A84 + 0x401AA3: 7/10 CORRECTED (the pattern never corrected on r117b); the other 3 are NOTLANDED: the injector's read-modify-write of 0x401AA3 (last frame of column 53) left ~25 extra words changed in the frame, the same pattern each time (`landing mismatch … w11:0x20000000 w20:0x00400008 w21:0x01000000 w30:0x00020000 …`) — an injector mis-plant, not an upset the test asked for. The scrubber repaired those frames too (ecdone 4 / 9 / 4, final image exact 2/2, one of the three passed through a skip: `busy` 85 %, `skipped` 1) — included in the clean JTAG readback. `vivado/vle_sum.py` gives the per-event table. |
| `C5_01` capacity A–H, `r117c_test`, plain, landing by readback (`vivado/r117c_events_test.tcl`) | positives CORRECTED, E / G declared | **PASS — same table as FINDINGS 14.2, now with landing evidence.** A (8 columns) 8/8 frames exact, A (16 columns) 16/16, B 2/2, C2 2/2, C4 4/4, D 1/1, F 2/2, E′ 2/2, H (8 adj2 frames) 8/8: all CORRECTED, veto / re-count / skip 0. E (2 adj2, same subgroup) and G (4 adj2, 2 per subgroup): landed 2/2 and 4/4, not corrected, **skip declared** (`skipped` 1), veto 0, 6 completed no-effect episodes each. No legitimate case vetoed or skipped. (That E / G received no wrong bit is the bench's and FINDINGS 14.3's statement; not re-adjudicated by JTAG here.) |
| `C6_01` CERN_0 shape ×30, bottom column 44, `r117c_test` | 0 wrong bits by JTAG | **SPOILED after 4 events — injector, not scrubber.** Events 1–4 CORRECTED (4/4 frames exact each, veto / re-count 0). Event 5: the injector's read-modify-write of 0x40161A left **69 garbage words** in the frame (`landing mismatch … w0:0x41F1A030 w1:0x10408388 …`); that frame carries 2096 essential bits of the design in this placement (live logic), `init` dropped (init drops +1, then +3), later events VOID `dirty_baseline`; stopped by hand, board reprogrammed by the next step. Repeated in a column without essential bits: `C6_02`. |
| `C4_01` stratified list A, `r117c_test` (`campaign_vectors_r117c_test.tcl`, 204 rows, seed 20261124) | every kind its verdict; counters 0; JTAG 0 bits | **PASS (injected kinds 172/172, CP 95 % [0.979, 1.000]).** single 102/102 [0.964, 1], colend, w50ecc, w50hclk all PASS; sham and ctrl all OK; neg_refuse all REFUSED; neg_masked 2 NOTLANDED + **2 landed and were corrected exactly** (rows 61, 108: 0x40119F w39 b19, 0x00141F w32 b28 — masked in the .msk yet real cells; a property of the list, not of the scrubber). Exact restore by injector readback 174/174. self_fault / veto / re-count / watchdog / init drops: **0**. No reprogram during the block. Hardware latencies: request release → capture median 1.83 ms, p95 3.29 ms, max 3.44 ms (one pass); capture → correction done median 56 µs, p95 72, max 88 µs. Per-kind table: `python3 vivado/vl_sum.py <log>`. `C4_02` JTAG readback after the block (attach, no reprogram): **0 differing unmasked bits**. |
| `C3_01` last column, `r117c_s4g64`, 10 × 7 events, plain | as on the test build | **PASS.** 0x401B88 w24 b6 (the JTAG-confirmed 30-bit mis-correction of night_s4g64) 10/10 exact; 0x401A84 + 0x401B84 (16 wrong bits on night_s4g64) 10/10, 20/20 frames; 0x401BA8 / 0x401BA9 / 0x001BA8 / 0x001BA9 10/10 each; column-end pair 9/10 + 1 NOTLANDED (the same injector mis-plant pattern on 0x401AA3 as on the test build — identical extra bits in two placements, so it is a property of the injector's read-modify-write of that frame, not of the design's content; repaired, final image exact). Veto / re-count / skip / watchdog 0. **JTAG readback after the 70 events: 0 differing unmasked bits.** |
| `C4_03` stratified list A, `r117c_prod` (`campaign_vectors_r117c_prod.tcl`, 204 rows) | as on the test build | **PASS (injected kinds 172/172, CP 95 % [0.979, 1.000]).** single 102/102; colend, w50ecc, w50hclk all PASS; sham / ctrl OK; neg_refuse REFUSED; neg_masked 2 NOTLANDED + 2 landed-and-corrected (masked but real cells). Exact restore by injector readback 174/174; self_fault / veto / re-count / watchdog / init drops 0; no reprogram. Latencies: scan median 1.61 ms, p95 3.22, max 3.44 ms; correction median 54 µs, max 84 µs. No JTAG readback at the end: the prod build has no TEST_FREEZE hand-off (the readback needs the ICAP released). |
| `C2_01b` watchdog screen, `r117c_test` (`wd_targets.py` → `wd_screen.tcl`, a search) | — | 77 candidate bits near the scan / calculator / ICAP state flip-flops, one plain flip each: 75 leave the scan alive and are repaired by the scrubber (clean within 1.5 s); **2 stall the scan**: 0x400D21 w22 b11 (wd +3 in 9 s, first fire ≤ 2.74 s) and 0x401622 w89 b13 (wd +176 in 9 s — the upset makes the watchdog itself fire continuously). In both the scan does **not** come back within 9 s. |
| `C2_02` `wd_test.tcl 5 9000` on those two | fires; scan resumes; n ≥ 5 | **The watchdog fires on silicon (night builds: NO_WD) — 0x400D21 w22 b11: 5/5 `WD_FIRED_NOT_RECOVERED`, `wd_fires` +3 per 9 s window (one fire per ~2.7 s), sham and ctrl `WD_QUIET`**. **0x401622 w89 b13: 5/5 `NO_WD`** — the scan stalls and `wd_fires` does not move in any of the five windows (sham / ctrl `WD_QUIET`; the +176 of the screen row was not reproduced): a stall the watchdog does not see, i.e. the flip also holds off or disables the counter (the code's own note lists the class: a stuck pause / foreign-owner condition resets `wd_cnt`). `C2_03` JTAG readback after the block: 0 differing bits. **"Scrubber resumes" is NOT shown on these targets:** the flipped bit is in the scrubber's own scan logic and stays there — a soft reset cannot repair a configuration upset that keeps the scan from running, so the scrubber never reaches the frame to correct it. Counted against the criterion as written (FAIL of "resumes"), and reported as what it is: for this class the watchdog converts a silent dead scrubber into a counted, repeating alarm; recovery needs reconfiguration from outside. A second screen (`C2_04`) looks for stalls that a reset does clear. |

### 1.6 Build table, Rev. 1.17b / c / d (whole design, post-route, archives in `builds/`)

| build | commit | config (from the OOC synthesis log) | LUT | FF | BRAM tiles | WNS (ns) | status |
|---|---|---|---|---|---|---|---|
| `r117b_test` / `_prod` / `_s4g64` | fc194a4 | test S2 / prod S2 / test S4 | 4910 / — / — | 3588 | 20.5 | +0.371 / +0.451 / +0.439 | superseded (bottom column 55 not flushed) |
| `r117c_test` | 8d47f06 | `TEST_MODE_G bound to: 1`, S 2, G 64 | **4989** | 3505 | 20.5 | +0.337 | **first-light build (B.2)** |
| `r117c_prod` | 8d47f06 + sed | `TEST_MODE_G bound to: 0` | 4944 | 3451 | 20.5 | +0.180 | first-light build |
| `r117c_s4g64` | 8d47f06 + sed | test, `subgroups_per_group bound to: 4` | 5637 | 3756 | 37.5 | +0.860 | first-light build |
| `r117d_test` | b606a3c | test S2 G64 | **3978** | 3505 | 20.5 | +0.177 | area fix only; sanity `D2_*` |
| `r117d_prod` | b606a3c + sed | prod | 3913 | 3439 | 20.5 | +0.245 | built, not run |
| `r117d_s4g64` | b606a3c + sed | test S4 | 4736 | 3762 | 37.5 | +0.327 | built, not run |
| (reference) `r117_test` / night_test | 023c520 / 9573965 | test S2 | 4023 / 3419 | 3501 / 3249 | 20.5 | +0.275 / +0.242 | |

- **Area finding (r117b, r117c): +970 LUTs of dead weight.** `sweep_frames()` evaluated on the two address PORTS of `scrubber_ip` is not folded by synthesis (hierarchical utilization of the routed checkpoints: `scrubber_ip`'s own logic 500 → 1471 LUTs, every sub-block unchanged). Rev. 1.17d (b606a3c) passes the count as an elaboration constant (generic `init_sweep_frames`, the wrapper computes it from the same two literals, `scrubber_ip` asserts the agreement in simulation): 3978 LUTs, i.e. 45 below Rev. 1.17; bench S2G64 geom 0 / 1 PASS with the same write-back counts as 1.17c (145 / 150, 0 worse). No functional change, but a new placement: the first-light record is r117c's; r117d got the short sanity below.
- Timing: all met. Worst paths — r117d_test and r117d_s4g64: syndrome memory BRAM output → `algorithm/uncorr_frames_in_subgr_reg` (the algorithm's use of the stored syndrome); r117d_prod: `attr_r_reg` → `syndr_handler/rc_abort_cnt_reg` CE (the Rev. 1.17 re-count compare). Both are in Rev. 1.17 logic; neither is a place where one register is obviously safe (the re-count compares the frame and syndrome of the pulse in the pulse cycle), so no pipeline stage was added.
- The r117_build flow trap of §1.5 holds; every build above went through `update_module_reference` and has its mode quoted from the log.

B.2 results, continued:

| step | criterion | result |
|---|---|---|
| `C6_02` CERN_0 shape ×30, **top column 55** (0x001B90/91 w50 b2/b1 + 0x001BA2/A3 w92 b31; four frames without essential bits), `r117c_test`, plain, landing by readback | 0 wrong bits by JTAG | **PASS: 30/30 CORRECTED, 120/120 frames exact, veto 0, re-count 0, skip 0, watchdog 0; JTAG readback after the 30 events: 0 differing unmasked bits.** (Plus `C6_01` events 1–4 in bottom column 44: 4/4.) The original column-19 partial-view race was not staged: column 19 is refused by the guard and no guard-disabled build was used. |
| `C2_04` second watchdog screen (234 more candidates) | — | 8 stalls: three fire the watchdog with the nominal period and stay dead (first fire ≤ 2.68 / 2.69 / 2.76 s; +3 fires in 9 s), two fire continuously (+240; one wrapped), two never fire (0x001623 w34 b11, 0x400D1A w22 b26), and **one is cleared by the reset: 0x00131A w63 b12** (one fire, scan back ≤ 2.66 s). Both screens together: 311 candidate bits, 10 stalls (3.2 %). |
| `C2_05` `wd_test.tcl 5 9000` on 0x00131A w63 b12 | `WD_RECOVERED`, n ≥ 5, sham / ctrl quiet, JTAG clean | **PASS: 5/5 `WD_RECOVERED`** — scan stalls at the first poll, `wd_fires` +1, **scan alive again after ≤ 2.44 / 2.52 / 2.52 / 2.50 / 2.62 s** (host poll, upper bounds; nominal time-out 2.68 s from the last completed pass), `init` = 1, canary detected and acked, the flipped bit healed by the resumed scrubber; sham `WD_QUIET`, ctrl `WD_QUIET`; the host only observed. `C2_06` JTAG readback after the block: **0 differing unmasked bits**. This is the first watchdog recovery on silicon (night builds: `NO_WD`, counter could not reach its time-out). |

Watchdog summary (r117c_test): the counter fires on silicon. Of 10 scan-stalling bits found, the reset restores the scrubber in 1 (5/5 repeats); in 4 it fires at the nominal period without effect because the upset persists in the scan path; in 2 it fires continuously; in 3 (0x401622 w89 b13: 5/5 `NO_WD` in `C2_02`; 0x001623 w34 b11 and 0x400D1A w22 b26 in the screen, one trial each) it does not fire at all. The last two classes are open findings for the RTL side, not regressions (the night builds never fired).

### B.3 Short sanity of the area-fixed build `r117d_test` (b606a3c; 14:38–14:48)
Criterion (before the run): the C1 criteria, plus the last-column events 3× each with a clean JTAG readback. Not a repeat of first light.

| step | result |
|---|---|
| `D2_01` timeline | init = 1 at t = 17 ms, wd 0 |
| `D2_02` vl_validate (0x400DA2 dropped: essential in this placement) | `VL_VALIDATE: 26 checks, 0 BAD`, row-end captures and corrections as on r117c |
| `D2_03` last column 3 × 7 events (0x401B88; 0x401A84 + 0x401B84; 0x401BA8/9; 0x001BA8/9; 0x401A84 + 0x401A90) | 21/21 CORRECTED, all frames exact, veto / re-count / skip 0; **JTAG readback: 0 differing unmasked bits** |
| `D2_04` idle 120 s | IDLE_QUIET (119 samples, 0 changes, wd 0, raw +0) |

### B.4 Not run / stopped / open
- 30-event plain replay probe: **not run** (board time went into the diagnosis: 11:50–11:58, 12:27–12:47, 13:02–14:51 ≈ 2 h 20 min of the 3 h). The long runbook (full replay, three-arm self-upset, soak) was not started, as instructed.
- Watchdog "resumes" criterion: met for the one stalling bit a reset can clear (5/5), not met for bits that keep the scan path broken; two classes (continuous firing, no firing) are open (B.2 summary).
- Capacity negatives E / G: declared, not JTAG-adjudicated for "zero wrong bits".
- **Injector read-modify-write mis-plants in PLAIN mode** (new observation; the 2026-11-24 harness note had 0 of 134): 5 in ~420 planted upsets today — 4× frame 0x401AA3 (last frame of column 53; the same ~25 extra words in two placements) and 1× 0x40161A (69 words, into live logic, which cost `C6_01`). The landing readback catches every one (NOTLANDED / partial), and the scrubber repaired the 0x401AA3 cases, but a mis-plant into a live frame can upset the design under test. For the long runbook: keep `-land rb`, prefer frames without essential bits for multi-frame events, and treat a NOTLANDED row with `landing mismatch` as an injector event. Not investigated further (injector RTL, outside this change).
- `neg_masked` rows: 2 of 4 per list land and are corrected (masked in the .msk, yet real cells) — the list's negative-control definition needs "masked AND not landing", not a scrubber matter.
- Bench: `GEOM_G=1` skips check (c) of section 1; the handler's vestigial FAR logic (flush conditions, `subgroup`, `delayed_far`) is tied off, not removed; `error_timeout_counter` is 7 bits for a constant of 128 (always 0) — harmless now that the FAR-based flush is off, worth deleting with the rest.
- Not touched: `docs/`, FINDINGS.md, the main tree.

### B.5 Board state at the end (14:51)
**`r117c_test.bit`** (sha256 68ac298c2ae63a92…, `builds/r117c_test_8d47f06+dirty`, Rev. 1.17c): programmed by `F2_01`, whole-device JTAG readback **0 differing unmasked bits**, thawed: `init` = 1, scan alive (46 786 frames / 30 ms), raw +0, wd 0; `F2_02` (attach, 30 s): IDLE_QUIET. `/tmp/board.lock` removed; no xsdb / hw_server / vivado process. It is the build with the complete first-light record; `r117d_test` (same logic, −1011 LUTs) passed the short sanity and is the one to rebuild lists for.

### B.6 Recommendation
Rev. 1.17c/d does on silicon what Rev. 1.17 was meant to do: it initialises (16 ms), is quiet at idle, corrects the last column of both halves including the last frame of each (0/9 → 70/70 and 69/70 events exact with clean JTAG readbacks; the night builds' two JTAG-confirmed mis-corrections are gone), keeps the capacity table, corrects 172/172 stratified singles on test and on prod with all guard counters at 0, and its watchdog fires and — where a reset can help — recovers. Before the long runbook: (1) run it on **r117d** (regenerate the vector / event / self-upset lists for the r117d placements; repeat `C3` and one `C4` block there, ~30 min); (2) decide what the three-arm self-upset campaign should count for the watchdog classes "fires without effect" and "does not fire" — they will appear at a few per cent of the scan-path bits; (3) keep landing readback on and treat injector mis-plants as their own class. With those three points settled, the long runbook can start.
