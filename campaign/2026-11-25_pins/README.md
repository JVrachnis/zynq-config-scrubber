# 2026-11-25 - supervisor pins to the PS (Rev. 1.18 + EMIO / IRQ_F2P): builds r118e_*

Worktree `fpgaMaster-int`, branch `integ/rev1.17`, start HEAD a1442b7 (Rev. 1.18 record). No RTL edit under `rtl/`
(a canary module is being added in `../fpgaMaster-canary` off the same commit): only the block design, its generated
wrapper, `vivado/` scripts and this directory are touched.

Goal: a supervisor that needs nothing but the two pins `HEARTBEAT` (toggles on every completed pass, ~3.3 ms) and
`SELF_FAULT` (hit storm OR wd_unrecoverable, sticky until the acknowledge CTRL b14). Until now both were unconnected
cell pins of the block design; the supervisor was a host Tcl script reading AXI registers of the slave under test.

Log (appended as the work proceeds; each board run has its pass criterion written BEFORE the run).

## 0. Start state (17:10)
- host load at start: 6.25 / 6.18 / 8.78 (other jobs on the host); no xsdb / hw_server / vivado running.

## 1. Block design (17:12-17:14)
`vivado/r118e_bd_pins.tcl` (new; `vivado -mode batch -source vivado/r118e_bd_pins.tcl`, worktree-relative, idempotent)
applies the change to the tracked project and regenerates the tracked block-design files (the repo tracks
`scrubber2025.srcs/.../scrubber_injection.bd`, the generated wrapper / PS7 output products under `scrubber2025.gen/`
and the export `vivado/scrubber_injection_bd.tcl`, re-written by the script with `write_bd_tcl`). Stock parts only:

| what | PS7 parameter / net |
|---|---|
| EMIO GPIO, width 2, inputs | `PCW_GPIO_EMIO_GPIO_ENABLE 1`, `PCW_GPIO_EMIO_GPIO_IO 2`; `GPIO_I[0]` <- `HEARTBEAT`, `GPIO_I[1]` <- `SELF_FAULT` through one inline concat cell `pins_concat` (`xilinx.com:inline_hdl:ilconcat:1.0`, no out-of-context run); `GPIO_O` / `GPIO_T` open |
| PL -> PS interrupt | `PCW_USE_FABRIC_INTERRUPT 1`, `PCW_IRQ_F2P_INTR 1`; `IRQ_F2P[0]` <- `SELF_FAULT` (SPI ID 61; level high fits a flag that is sticky until the ack) |
| TTC0 clock input (extra, see section 2) | `PCW_TTC0_PERIPHERAL_ENABLE 1`, `PCW_TTC0_TTC0_IO EMIO`, `PCW_TTC0_CLK0_PERIPHERAL_CLKSRC External`; `TTC0_CLK0_IN` <- `HEARTBEAT` (the pin only exists with `External`) |

Unchanged, checked: **`ps7_init.tcl` is byte-identical before / after** (sha256 5ba15cde...; diff empty) - `lib.tcl`
needs no change and the `devcfg` handling (0xF8007000 = 0x4600E07F in `board_up`) is the same code on the same init.
The `.bd` diff is only the parameters above plus two derived values (`PCW_EN_EMIO_GPIO/TTC0`, `PCW_ACT_TTC0_CLK0_...
FREQMHZ`), the concat cell and three nets; clocks, M_AXI_GP0, MIO, DDR untouched. `APER_CLK_CTRL` already has the GPIO
clock on (ps7_init writes 0x01EC044D: bit 22 = 1, because MIO GPIO was enabled all along).
The top-level wrapper `scrubber_injection_wrapper.v` changes only in its date line (no new external port).
For the canary merge: if the canary branch brings its own `.bd` (new wrapper pin), take theirs, run
`update_module_reference` (`r117_build.sh <name> mref` does) and then `r118e_bd_pins.tcl` again: it re-applies the PS7
parameters and only adds the nets that are missing.

## 2. HEARTBEAT at 3.3 ms and a slow PS tick: decision
The Rev. 1.18 sweep counter (CAPFLAGS 18:15, `pass_count_i`, 4 bit) is the ONLY pass counter and it sits behind the AXI
slave; the pin is its LSB (`HEARTBEAT <= pass_count_i(0)`), so a level sample slower than ~3 ms aliases.
(a) IMPLEMENTED, the alarm decision of `pins_sup.tcl`: sample the level fast. `pins_alive`: reads DATA_2_RO until both
    levels have been seen (a few reads); "not alive" only after T = 100 ms AND >= 16 reads at one level (so a stalled
    host / a slow link cannot alarm with two unlucky samples). A bare-metal PS loop does the same at > 1 kHz.
Two stock alternatives that need NO fast sampling and NO RTL, wired / set up here and measured on the board (4a, 4b):
(a') the edge latch of the PS GPIO controller: INT_TYPE_2 b0 = edge, INT_ANY_2 b0 = both edges, interrupt masked
    (INT_DIS_2); INT_STAT_2 b0 latches every HEARTBEAT edge in PS hard logic, write-1-to-clear. A PS tick of any period
    > 3.3 ms does test-and-clear: 0 = no completed pass since the last tick. (`pins_edge`, `pins_edge_get`.)
(a'') TTC0 counter 0 clocked by HEARTBEAT (EMIO clock input): a 16-bit count of rising edges = passes / 2, wraps after
    ~430 s; the PS reads a number, not a level (`pins_ttc`). Costs three PS7 parameters and one net, no PL logic.
(b) RECOMMENDATION to the RTL owner, only if (a') / (a'') are not wanted (not implemented, no RTL edit here): a divided
    heartbeat `HEARTBEAT_SLOW <= pass_count(N)` toggling every 2^N passes. For a PS tick of period P the level must be
    stable for >= 2 P to be sampled without aliasing and a stopped scan must be seen in a bounded number of ticks:
    P = 10 ms -> half period >= 20 ms -> 2^N x 3.3 ms >= 20 ms -> **N = 3** (toggle every 8 passes = 26.4 ms; a full
    period 52.8 ms; "no change in 4 ticks = 40 ms" is the alarm; N = 4, 52.8 ms, for a 20 ms tick). `pass_count_i` is
    4 bits wide today: bit 3 IS that signal (the RTL change is one more output pin, no new register). A "stretched
    alive" pin (retriggerable one-shot set by every pass, cleared after e.g. 50 ms) is the alternative if the PS is
    to read a level without remembering the previous one; it costs a counter, and a stuck-at-1 on it is silent - the
    toggling form is the safer one (both stuck values alarm).

## 3. Scripts (self-tested without a board)
- `vivado/pins.tcl`: `pins_init`, `pins_raw`, `pins_hb`, `pins_sf`, `pins_sample N`, `pins_alive ?T? ?minN?`,
  `pins_check` (the decision: "SF", "HB", "SF+HB" or ""), `pins_edge`, `pins_edge_get`, `pins_ttc`, `pins_ttc_rate`.
- `vivado/pins_sup.tcl N LIST WINDOW SEED START`: the pins-only supervisor trial loop (block mode as `sup_block.tcl`:
  resume index, the block ends after a fatal or after any pin alarm). `ps_trial` = `vl_sup_trial` with the pin
  decision made first in every monitor iteration and the AXI supervisor (frame-counter heartbeat + 1 s host canary)
  kept as the truth label; the observation continues after the host alarm (3 s after BLIND, 13.5 s after DEAD, 46 /
  90 s for the hold cases) so that the slower pin can answer. Arms per 7: 5 essential, 1 sham, 1 ctrl (N = 140 ->
  100 : 20 : 20). Lines `PSUP,...` (header of the script).
- `vivado/pins_selftest.tcl` (`tclsh`): `vl_mock.tcl` + a model of the PS side (GPIO data / edge latch, TTC, knobs
  `sf_at`, `blind_at`, `slow`). **31 tests, 0 failed** (17:20): healthy / dead / paused / stalled-host cases of
  `pins_alive` and `pins_check`; trials: healthy ALIVE_HEALED no alarm; sham / ctrl no alarm; scan dies -> DEAD + HB
  (and SELF_FAULT time recorded when it rises 10.7 s later); blind with the heartbeat moving -> BLIND and NO pin alarm
  (the pin-missed class is representable); blind + SELF_FAULT -> SF; SELF_FAULT in a ctrl trial is reported as a pin
  false alarm.

## 4. Builds (17:14-17:22; `vivado/r118_builds.sh r118e_prod r118e_test` = sed + `r117_build.sh <name> mref`, test last)
RTL = Rev. 1.18 as committed (a1442b7; the prod sed is restored by the script, `git status rtl` clean afterwards).
Mode from the out-of-context synthesis log of each build.
| build | mode (synthesis log) | LUT | FF | BRAM | r118 (LUT / FF / BRAM, WNS) | WNS | worst path | watchdog replicas (`.ll` of the archive) |
|---|---|---|---|---|---|---|---|---|
| `r118e_test` (bit sha256 ca830667) | `TEST_MODE_G bound to: 1`, S 2, G 64 | 4142 | 3764 | 20.5 | 4150 / 3764 / 20.5, +0.168 | **+0.303** | `attr_r_reg[9]` -> `syndr_handler/rc_abort_cnt_reg[0]/CE` | same count as r118_test: 294 `wd_rep_g.*` bits, 337 with the counters / flags (one grep on both archives) |
| `r118e_prod` (bit sha256 1de577b1) | `TEST_MODE_G bound to: 0`, S 2, G 64 | 4100 | 3710 | 20.5 | 4105 / 3710 / 20.5, +0.564 | **+0.453** | syndrome memory BRAM -> `algorithm/uncorr_frames_in_subgr_reg[1]/D` | 294 / 337, as r118_prod |
FF and BRAM identical (the PS7 pins cost no fabric register; the concat is wiring); LUT -8 / -5 (placement / optimisation
noise; no logic was added). Timing met on both; the new placement moves WNS by +0.14 / -0.11 ns.
Archives: `builds/r118e_test_a1442b7+dirty`, `builds/r118e_prod_a1442b7+dirty` (`maps: ok (payload identical ...)`; the
label says +dirty because the block design was uncommitted at build time: it is what this commit holds).
Lists for the r118e_test placement in `lists/`, from its own archive: `campaign_vectors_r118e_test.tcl` (A,
`gen_vectors.py --n 160 --seed 20261124 --avoid-essential`, 204 rows), `selfupset_targets_r118e_test.out`
(`selfupset_ebd.py --n 3000 --seed 20261124`, 3484 essential), `wd_candidates_hamming2_r118e_test.txt` (`wd_targets.py
--re FSM_hamming2_current_state --n 80`: the net class of the three WD_UNRECOVERABLE bits of r118_test). The
`VLV_COLEND` positions, the host canary 0x401A84 w20 b3 and the last-column bits re-checked with `selfupset_ebd.py
--query` on r118e_test: all value 0, non-essential, unmasked.

## 5. First contact (P0, on r118e_prod while r118e_test was building, 17:19, load 5.7): the access recipe works
`P0_probe_r118e_prod.log`. After `ps7_init` nothing has to be enabled: APER_CLK_CTRL = 0x01EC044D (GPIO clock on),
DIRM_2 = OEN_2 = 0 (inputs). **`mrd 0xE000A068` & 3 = {SELF_FAULT, HEARTBEAT}.** 0.36-0.41 ms per read over JTAG;
3 x 1000 reads: fraction of 1s 0.486 / 0.506 / 0.497, 83-101 level changes; `pins_alive` true after 3-16 reads (2-12 ms).
Edge latch (INT_STAT_2 b0, interrupt masked, type edge, any edge): 0 after 1 ms, 1 after >= 2 ms: **it latches with the
interrupt masked**. TTC0: 147-148 rising edges/s -> pass period 3.40-3.42 ms. Scan paused (CTRL 0x21) and enable low
(CTRL 0x0): 300 reads all one level, `pins_alive` 0 after 100 ms, edge latch 0, TTC +0; released: all back, canary ok.

## 6. Board validation on r118e_test: criteria (written 17:24, before any run on that build; budget 90 min)
4a sanity. PASS = `vl_validate` 26 checks 0 BAD (negatives negative); JTAG baseline 0 differing bits under the mask;
   idle 120 s (`pins_idle.tcl`): every 1 s pin decision without alarm (0 HB, SELF_FAULT pin never 1), edge latch never
   empty, TTC rate in every second within 135..160 /s, 20000 level samples with a fraction of 1s in 0.45..0.55,
   AXI side: 0 watchdog fires, unrec 0, self_fault 0, raw ECC counter +0, scan alive at both ends. FAIL / STOP: any pin
   alarm at idle (a pins-only supervisor with a false-alarm rate at idle is not usable), or the build not clean.
4b pins follow the scrubber. PASS = (i) 5 pause / release cycles (`pins_probe.tcl`): paused -> `pins_alive` 0 within
   T + link time, edge latch 0, still dead after 0.3..1.5 s; released -> alive again within 100 ms; SELF_FAULT stays 0;
   canary ok after. (ii) one WD_UNRECOVERABLE bit of THIS placement (quick `wd_screen.tcl` over the hamming2-state
   candidates, WDS_WIN 13 s, stop at the first stall that ends with the flag), `pins_sf.tcl`: EMIO bit 1 rises in the
   same poll as CAPFLAGS b14 (0 polls with pin != flag), ~10.7 s after the stall, 3 fires before it, heartbeat pin
   dead long before; 2 x 3000 reads all 1 (latched); 0 right after the acknowledge; rises again after the re-armed
   watchdog's next three fires. Then reprogram + JTAG baseline 0 bits. If no such bit is found in the candidates in
   ~6 min: report it, use the SELF_FAULT events of 4d as the evidence (not staged).
4c no regression. PASS = list A (204 rows, 172 injected) `campaign_v3.tcl 400 r118e_test 1 <list> 1 1`: every injected
   row PASS, negatives negative, 0 VOID (> 5 % VOID = not valid), counters (drops / wd / sf / veto / re-count /
   vsticky / fbuf) 0 in all rows; JTAG after (attach): 0 differing bits.
4d pins-only supervisor (`pins_sup.tcl`, N = 140 = 100 essential : 20 sham : 20 ctrl, window 6000 ms, T = 100 ms,
   fresh board per trial, reprogram + JTAG baseline after every block that ends on a fatal or on a pin alarm).
   Reported, not pass/fail: fatals n (AXI supervisor + readback = truth label), pins-only coverage k/n with
   Clopper-Pearson 95 %, which pin, time to alarm (ub), the pin-missed fatals with FAR / word / bit / class / live word.
   PASS for the false-alarm side = 0 pin alarms in sham and ctrl (0/40 -> one-sided 95 % bound 7.2 %) and 0 pin
   alarms in ALIVE_HEALED essential trials other than SELF_FAULT raised by a real hit storm (reported one by one).
   Expectation from rev118 T5 (5/8 pins, 3 misses BLIND with skip_active): fatal rate 4..15 %, misses of the same class.
   VOID > 5 % of the trials = block not valid. Host load (`uptime`) with every result.

## 7. Results on r118e_test
### 4a sanity (17:23-17:28, host load 4.9 -> 16.4: other jobs on the host): PASS
| item | result | log |
|---|---|---|
| `vl_validate.tcl` (`VLV_COLEND` re-checked for this placement) | **26 checks, 0 BAD**, 0 JTAG recoveries | `PA_01_vl_validate_r118e_test.log` |
| JTAG baseline (reprogram, whole-device readback under the `.msk`) | **0 differing bits** | `PA_02_rb_baseline_r118e_test_compare.txt` |
| idle 120 s, `pins_idle.tcl` (attach) | **PINS_IDLE_OK**: 119 one-second pin decisions, **0 alarms**, SELF_FAULT pin never 1, edge latch never empty, TTC rate 145.6..147.3 /s in every second (pass period 3.40 ms), `pins_alive` needed at most 7 reads / 52 ms (the 52 ms is one stalled read under load 11-16: this is why the decision needs >= 16 reads AND 100 ms); AXI side: 0 watchdog fires, unrec 0, self_fault 0, raw ECC +0, scan alive | `PA_03_idle120_r118e_test.log` |
| level statistics at idle | 10 x 2000 reads (0.38-0.47 ms per read): **fraction of 1s 0.5043** (per batch 0.489..0.523), 2802 level changes in 20000 reads | same log, `SAMPLE` lines |

### 4b(i) pause / release (17:28, load 15.6): PASS
`PB_01_pause_r118e_test.log`. Scan paused (CTRL b5): 300 reads all one level, `pins_alive` 0 (137 reads in 100 ms),
decision HB, edge latch 0 in 50 ms, TTC +0 in 507 ms, AXI sweep counter static. Released: alive after 7 reads, edge 1,
TTC 75 in 511 ms. Enable low (CTRL 0x0): the same (HB), enable high: back, canary ok, device quiet. Five timed cycles:
not-alive decided 101-102 ms after the pause write (= T), still dead after 0.3 / 0.6 / 0.9 / 1.2 / 1.5 s, alive again
3-8 ms after the release; SELF_FAULT pin 0 throughout; end: AXI sane, canary ok, 0 fires.

### 4b(ii) SELF_FAULT forced through wd_unrecoverable (17:29-17:34, load 13): PASS
Quick screen `PB_02_wd_screen_r118e_test.log` (80 hamming2-state candidates of this placement, `WDS_WIN=13000`): 77
ALIVE, **3 STALL, all three WD_UNRECOVERABLE** (3 fires at ~2.6 / 5.3 / 8.0 s, `unrec=1`, scan never back, AXI sane):
0x40141E w85 b0, 0x4014A3 w85 b5, 0x401422 w85 b23 (placement-specific; kept in `lists/wd_unrec_bit_r118e_test.txt`).
`PB_03_pins_sf_r118e_test.log` (`pins_sf.tcl 0x40141E 85 0`, one plain flip on a fresh board): **PIN_SF_OK**
| observation | result |
|---|---|
| heartbeat pin after the flip | not alive, decided at 101 ms (ub); 2 x 3000 reads later: one level only |
| watchdog | 3 fires at 2589 / 5294 / 7976 ms (ub) |
| **EMIO bit 1 (SELF_FAULT)** | **rises at 10684 ms (ub), in the same poll as CAPFLAGS b14** (pin - CAPFLAGS - pin read in every poll, 40 ms grid: **0 polls** where the pin disagreed with b14 \| b3 over 36 s); CAPFLAGS b3 (hit storm) 0: the event is wd_unrecoverable |
| latched | 2 x 3000 reads 2 s apart: pin 1 in 3000 / 3000 and 3000 / 3000 |
| acknowledge (CTRL b14) | pin 0 at the next read (twice), CAPFLAGS b14 0 |
| re-armed | 3 more fires, **pin 1 again 10637 ms after the ack**, again in the poll of CAPFLAGS b14 |
IRQ_F2P[0]: the GIC pending bit of SPI 61 (ICDISPR1 0xF8F01204 b29) read 0 throughout with the GIC left as ps7_init
leaves it (distributor disabled, no software): the routing is in the netlist (`.IRQ_F2P(scrubber_wrapper_0_SELF_FAULT)`)
but **the interrupt path is NOT validated by this read** (see PE below if run).

### 4c no regression: stratified list A of the r118e_test placement (17:34-17:45, load 11-16): PASS
`PC_01_stratA_r118e_test.log` (`campaign_v3.tcl 400 r118e_test 1 lists/campaign_vectors_r118e_test.tcl 1 1`, 204 rows):
**172/172 injected PASS** (single 102/102, colend 30/30, w50ecc 30/30, w50hclk 10/10), exact restore by injector
readback 173/173; SHAM_OK 16/16, CTRL_OK 8/8, REFUSED 4/4, neg_masked 3 NOTLANDED + 1 landed-and-corrected (row 149
0x40119F w39 - the same position and the same known "masked but real cell" class as on r118_test / r118_prod: PASS);
**0 VOID**, 0 JTAG recoveries; counters drops_d / wd_d / sf / veto_d / rc_d / vsticky / fbuf 0 in all 204 rows.
hw_scan_us median 1919 (p95 3296), hw_cor_us median 56 (max 84) - as r118. JTAG after (attach, no reprogram):
`PC_02_rb_after_stratA_r118e_test_compare.txt`: **0 differing bits**; `devcfg` 0xF8007000 = 0x4600E07F in `rb_post`
(the devcfg handling works unchanged with the new PS7 configuration).

### 4d pins-only supervisor (`pd_sup.sh`, 17:45-; resumed 18:38 as `pd_sup2.out` after the first 3000 s budget at trial 89)
Interim notes, written while the block runs (final table below when it ends):
- **`PD_rb_b002 rc=1` is a missing readback, not a dirty one.** `PD_rb_b002.log`: `PREP FAILED - no readback` - the
  `rb_prep.tcl` xsdb (program + freeze) printed nothing at all within its 300 s `timeout` (17:57:44 -> ~18:03; host
  load 52 at that moment, the same stall that made trials 18/19 overrun), so `rb_jtag.tcl` was never run and
  `rb_compare.py` failed on the absent `PD_rb_b002.bin` (FileNotFoundError -> rc 1). `rb_post` then attached to the
  board as it was (18:07:32, `ATTACHED=1`, not programmed by this script): scan running, capf 0x6, AXI sane. So the
  reprogram after the b002 alarm is not proven to have happened and **there is no configuration readback after the
  trial-19 alarm**. The board state for what followed is trustworthy anyway: every block begins with `ps_up`
  (`board_up` = `fpga` + `ps7_init`) and every trial runs on a freshly programmed board (`reprog=1` in every VLS row),
  and the next readbacks (b003 .. b007, after BLIND / DEAD / BLIND / DEAD / BLIND) are all 0 differing bits.
  Trial 19 is VOID (`pins_pre:SF`) and is not counted, so the gap costs no result; it costs the "readback after every
  pin alarm" evidence for that one event.

**4d result (140/140 trials, 9 blocks `PD_sup_b001..b009`, 17:45-19:03; `PD_summary.txt` = `pd_sum.py`, recounted from the
raw PSUP / VLS rows: identical).** Host 1-min load at the block ends 12 / 52 / 18 / 13 / 10 / 27 / 42 / 37 / 40 (other
users' jobs: RapidRAW, niced simulations); three trials overran their 6 s window by a host stall (18: 47 s, 19: 67 s,
49: 57 s, all 17:50-18:30); every other trial 6.0-6.3 s.
| arm | n | verdicts | pin alarms in the non-fatal trials |
|---|---|---|---|
| essential | 100 | ALIVE_HEALED 88, DEAD 4, BLIND 3, VOID 5 | 0/88 (CP 95 % 0..4.1 %) |
| sham | 20 | SHAM_OK 20 | **0/20** |
| ctrl | 20 | CTRL_OK 20 | **0/20** (sham + ctrl 0/40: one-sided 95 % bound 7.2 %): **false-alarm PASS** |
- **VOID 5/140 = 3.6 %** (<= 5 %: valid); per block b002 2/16, b003 1/17, b004 1/53, b008 1/28, the rest 0. Four are
  `jtag_recovery` on the same frame column: 0x40139B w100 b18, 0x40139C w51 b27, 0x40139C w51 b30, 0x00139B w51 b29: the injection
  itself breaks the AXI path (`APB AP transaction error` on the CTRL write, DAP status 0xF0000021) at loads 12..52 -
  target-determined, not host load. One is trial 19 (`pins_pre:SF`, explained below).
- **fatal 7/95 = 7.4 % (CP 3.0..14.6 %)** (expectation 4..15 %). **Pins-only coverage 6/7 = 85.7 % (CP 42.1..99.6 %)**;
  HEARTBEAT 5/7, SELF_FAULT 5/7; the pin alarm came before (or at) the host alarm in 6/6 caught fatals:
| trial | bit | host verdict, ms ub | first pin, ms ub | HB / SF ms ub | end state |
|---|---|---|---|---|---|
| 3 | 0x40149E w82 b15 | DEAD 680 | HB 183 | 183 / 29459 | injector lines stuck from the fabric (inj_req+inj_grant), 3 fires, unrec |
| 36 | 0x4015A1 w20 b29 | BLIND 3814 | HB 215 | 215 / - | init 0, scan 0 |
| 89 | 0x40140B w62 b8 | BLIND 3473 | **SF 2241** | - / 2241 | hit storm (CAPFLAGS b3), heartbeat moving |
| 92 | 0x4015A2 w84 b26 | DEAD 305 | HB 207 | 207 / 10750 | 3 fires, unrec |
| 100 | 0x40170F w34 b5 | BLIND 2826 | **none** | - / - | skip_active 1, 1 fire, CAPFLAGS 0x1A0C00D6, live 0x0128A789, TTC 855 (scan moving) |
| 106 | 0x401616 w62 b30 | DEAD 312 | HB 217 | 217 / 10750 | 4 fires, unrec |
| 134 | 0x401593 w88 b18 | DEAD 324 | HB 226 | 226 / 10815 | 4 fires, unrec |
  The edge latch was empty in exactly the HEARTBEAT set (5/7) and in 0/128 non-fatal trials; TTC 834..8291 per trial.
  The one miss is the rev118 T5 class (BLIND, skip_active, heartbeat alive). Readbacks after every fatal block: b001,
  b003..b008 **0 differing bits**; b002 none (above). Host stalls of 47-67 s produced no pin alarm (the HB decision
  needs >= 16 reads at one level AND 100 ms: a stalled host makes fewer reads, not an alarm).
- Side observation: live b2:0 (fire count) = 1 at the end of 74/140 trials, healthy ones included: a fire at boot,
  see 4e(ii).

## 8. 4e follow-ups on r118e_test (19:04-19:27, load 30-40)
### (i) injector held by a slow host: `pe_hold.tcl`, `PE_01_hold_r118e_test.log` - cannot escalate
| case | held | fires | unrec / SELF_FAULT pin | after |
|---|---|---|---|---|
| A request only (CTRL 0x3) | 25.1 s | 1 at 21.67 s | 0 / 0 | `inj_REVOKED` at the fire, scan back at once, canary ok |
| A | 45.3 s | 1 at 21.48 s | 0 / 0 | same; no second fire although the request stayed up 24 s more |
| A | 70.0 s | 1 at 21.47 s | 0 / 0 | same |
| B request 25 s, start AFTER the revoke | 25.1 s | 1 at 21.61 s | 0 / 0 | late start harmless, canary ok |
| C full mask-0 injection, request left up | 25.2 s | 1 at 21.41 s | 0 / 0 | canary ok |
| R 4 x 22 s, re-requested at once (two writes) | 88.5 s | 4 (21.5 / 21.7 / 21.6 / 21.7 s into each hold) | 0 / 0 | sweeps resume after every revoke -> consecutive count reset |
Rule (RTL, `wd_p` / `wd_obs_p`): a fire is a soft reset and increments the consecutive count; a completed sweep
(`scan_wrap`) or the ack resets it; the 4th expiry with count 3 sets wd_unrecoverable. A request standing at a fire
is revoked until the injector writes it low, so the scan sweeps within ms of every injector-caused fire: **a host
holding the injector can cost one soft reset per hold (golden kept), never wd_unrecoverable.**
### (ii) trial 19 "SELF_FAULT before the injection": the watchdog runs before the scrubber is started - FINDING
`pe_boot.tcl` (`PE_02_boot`): on a freshly programmed board live b2:0 is already 1 at the end of `ps7_init`, before
any CTRL write, whenever fpga-DONE -> end of ps7_init took > ~2.7 s (3.0 / 3.7 / 3.9 s: 1 fire; 2.3 s: 0). The
wrapper drives the watchdog's `enable => not scan_pause` (`scrubber_wrapper.vhd` l. 296); the scan waits for
CTRL b0 (`icap_ready`), which nothing gives to the watchdog, so its scan timer runs from configuration.
`pe_boot2.tcl` (`PE_03_boot_delay`), CTRL held 0 for D s after programming:
| D | fires (ms after fpga) | wd_unrecoverable / SELF_FAULT pin | after CTRL 0x1 |
|---|---|---|---|
| 2 s | 1 (2843) | 0 | scan, canary ok |
| 6 s | 2 (2893, 5662) | 0 | scan, canary ok |
| 12 s | 3 (2888, 5670, 8325) | **1 at 10856 ms, pin 1 at the same poll** (frames 0: the scan never ran) | scan runs, heartbeat pin alive, **SELF_FAULT stays 1**; ack clears |
| 25 s | 3 (2963, 5487, 8098) | **1 at 10959 ms** | same |
Trial 19 is this: under load 52 the host took > 10.7 s between `fpga` and board_up's first CTRL write, the board
started with wd_unrecoverable set (scan healthy, corrections inhibited -> the later BLIND). Not an injector hold.
**Design finding (no RTL change made): a host / PS software that programs the PL and starts the scrubber (CTRL b0)
more than 10.7 s later - e.g. FSBL loads the bitstream, the Linux driver comes up later - gets SELF_FAULT on a healthy
device; 2.7 s is enough for one soft reset.** Workaround in software: acknowledge (CTRL b14) right after the first
enable. Suggestion to the RTL owner: hold the watchdog timers while `icap_ready = 0` as for the commanded pause
(`enable => icap_ready and not scan_pause`); CTRL b0 is a software register like b5, so this adds no new class of
silent hold-off.
### (iii) the pin-missed fatal under an emulated in-fabric canary: `pe_canary.tcl` (`PE_04`, `PE_05`)
Fresh board, plain flip of the fatal bit, 3 s, then three healthy single-bit plants ~2.5 s apart, each checked for
detection (capture at FAR+2) and correction (frame readback) within 2 s. P1 0x401A84 w20 b3 (host canary), P2
0x401710 w30 b31 (the frame next to 0x40170F), P3 0x001388 w46 b8.
| fatal | boards | detected | corrected | raw ECC counter per 2 s |
|---|---|---|---|---|
| none (control) | 2 | 6/6 (7-17 ms) | 6/6 | +3 |
| **0x40170F w34 b5 (trial 100, pins missed)** | 5 | **0/15** | P1 5/5, **P2 0/5**, P3 5/5 | +600..1280 (the fatal frame re-detected every pass) |
| 0x40140B w62 b8 (trial 89, caught by SF only) | 3 | 9/9 (101-1775 ms) | 0/9 (SF set: corrections inhibited) | - |
Trial 100's bit leaves the scrubber correcting most of the device, never reporting a plant (the capture latch is
taken by the dirty fatal frame every pass) and never correcting the skipped region around 0x40170F. An in-fabric
canary therefore catches it **if its miss criterion is "my FAR not reported within the interval"** (2 misses ->
SELF_FAULT in ~2-4 s, 5/5 boards), or if its frame lies in the skipped region; **a canary that only checks that its
bit was restored, at a fixed position outside that region, would miss it** (P1 / P3 restored 10/10).
### (iv) IRQ_F2P[0] and TTC
`PE_06_irq` (`pe_irq.tcl`, WD bit 0x40141E w85 b0): with ID 61 disabled the pending bit stays 0 even with the
distributor on. `PE_07_irq2` (`pe_irq2.tcl`; SELF_FAULT via the 12 s boot delay, ID 61 enabled and targeted at CPU0,
CPU interface left off): **pending 1 and ICCHPIR = 0x3D (61) while SELF_FAULT = 1; 0 after the ack** (level
sensitive, ICDICFR3 = 01); GIC restored afterwards. The IRQ path works; an ID that is not enabled never shows pending
on this GIC. TTC0 pass counter: 145.6-147.3 /s at idle (4a), +0 under pause (4b), 45-52 per 300 ms in 4e(iii).
### End state (19:26)
`PE_final` (`./fl.sh rb PE_final r118e_test`): reprogrammed, **0 differing bits**, released: scan running, CAPFLAGS 0,
unrec 0 (live fire count 1 = the boot fire of 4e(ii)); no xsdb / hw_server left, `/tmp/board.lock` removed.
