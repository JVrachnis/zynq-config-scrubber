# Rev. 1.20b - watchdog: canary request refused behind a held grant, 2026-11-28

Worktree `/home/jvra/Unipi/fpgaMaster-r120b`, branch `fix/r120b` from `fix/r120` @ 71e70b5. RTL + bench commit
501772a, build scripts 6d55815 (builds `*_6d55815+dirty`: "+dirty" = the per-build sed on wrapper/package, as
for r120; `rtl.diff` in each archive). No board was used; nothing outside this worktree was edited.
Input: `fpgaMaster-r120/campaign/2026-11-28_r120_fl/README.md` step 5 (b) (S5_04: canary ON FAIL).

## 1. The finding and the change
Silicon (r120_test, stall bit 0x401820 w82 b9 = par-calc channel holds the ICAP grant, pass frozen): canary OFF
2.6 s / unrec ~36 s (PASS); canary ON first fire 21.3 s (= abs), no escalation in 60 s (FAIL). The canary's
request is never granted, times out every 20 ms (`canary_op_timeout`, S_REQ/S_GNT -> op_fail -> back_off,
BACKOFF_C = 1024 cycles ~10 us) and is raised again. In Rev. 1.20 `inj` needed a CONTINUOUS request/grant
(cleared when `wd_inj` = 0) and scan and ep were CLEARED by any request/grant: all three restarted every 20 ms.

Change (`rtl/v1.8/scrubber_ip.vhd`, `wd_rep_g`; per replica as before; TMR, voting, armed-on-enable,
15-sweep forgiveness, abs-by-sweep all untouched):
| timer | Rev. 1.20 | Rev. 1.20b |
|---|---|---|
| inj (1 x 2.68 s) | counts while request/grant; cleared when the request drops or by a sweep | **accumulates** request/grant time; cleared only by a completed sweep (`scan_wrap`) and the common clears (soft reset, pause, freeze, disarm, unrec) |
| scan (1 x) | cleared by progress, episode, injector request/grant | cleared by progress, episode; **paused** while the injector holds the GRANT; a pending ungranted request has no effect |
| ep (4 x) | cleared by progress, injector request/grant | cleared by progress; **paused** while the injector holds the GRANT (pending base-tc kept) |
| abs (8 x) | cleared by a sweep | unchanged |
New signal `wd_inj_g` = injector grant (or the sim hold hook `sim_wd_fault(9)`).

**Review of the suggested fix (where this deviates).** "Let inj accumulate" - taken as suggested. "Pause rather
than clear the scan timer while wd_inj = 1" - taken for the GRANT only. Pausing on the request too would give, for
the S5_04 stall, first fire = (stall -> the canary's next request, uniformly 0-1 s) + 2.68 s = up to 3.7 s, above
the 3.5 s board criterion (scan time before the request is frozen, inj starts from 0 at the request). A request
alone cannot stop a healthy scan for longer than one group hand-off (the arbiter re-arbitrates when par-calc
drops its request at the group end - microseconds), so time with a pending, ungranted request and no progress is
the scan's own stall and must count. With grant-only pausing the S5_04 stall fires on the scan timer 2.68 s after
the stall, independent of the canary's phase; inj covers the case the injector actually holds the port (stuck
request/grant, r118_hold A) and the episode-held phase after a reset with the canary asking. ep: same rule; its
paused branch keeps a pending base terminal count (otherwise a pause in the cycle after `ep_btc` would let
`ep_cnt` run through its 28-bit width - found in review, before any run).
**No false fire** (healthy scan): between two completed sweeps (3.4 ms) inj can collect at most one JTAG inject
(~70 ms, more under host load) or one canary operation (< 1 ms after its grant, ~1/s) - far below 2.68 s; a
stuck-high request/grant input with a healthy scan does not fire (every sweep clears inj). scan/ep resume after
a grant with the microseconds they had and are cleared by the next pass-done edge. Staged bursts under
HOLD_CORRECTION keep the scan sweeping (hold_corr inhibits corrections only), so inj is cleared between plants.
The 2026-09-01 relearn defect stays closed: the injector grant still holds off scan/ep, the hold-off is bounded
(inj, 2.68 s accumulated per sweep), and a soft reset does not re-learn golden (preserve_init).
Expected on silicon (S5_04 type, par-calc grant held): canary ON and OFF first fire ~2.6-2.7 s (scan timer);
ON: after each reset the stall recurs (par-calc grant again: scan 2.68 s; or episode-held with the canary
asking: inj, <= 2.68 s after the canary's first request, <= ~3.7 s) -> wd_unrecoverable at the 4th expiry,
~11-15 s; OFF unchanged (scan, ep, ep: unrec ~36 s). r118_hold A still ~2.7 s (inj).
Notes: WD_NOTES.md section 13; header comment of the watchdog block in scrubber_ip.vhd.

## 2. Bench evidence (GHDL; logs in `logs/`)
New core_tb **section 18** (and sim-only port `sim_hang_grant` on scrubber_ip: par-calc request forced, the
scan's start withheld = the 0x401820/0x40169C live signature "pc=1/1 sel=0 grant=001, frames flat"; the real
`scrubber_canary` of the bench requests, is refused, times out every `CAN_OPT_C`, backs off 1024 cycles and
re-requests - exactly the silicon mechanism). Two modes:
* **production timeout** (part of the regression; preloads at stimulus-defined moments):
  * 18 (a) S5_04: `PASS ... 3 fires, each within 900 us of a preload made while the request was pending,
    wd_unrecoverable at the next expiry` (abs preloaded 1 ms away: only a scan/ep/inj fire passes)
  * 18 (b) injector GRANTED, request dropped 10 us every 50 us: `accumulated inj fired 239.95 us after the start`
    (200 us left after the inj preload)
  * 18 (c) healthy scan + canary, ONE preload of everything, six 150 us sessions = 92702 injector cycles > the
    20000 left, sweeps between: `no fire`
* **scaled** (`-gSECTION_G=18 -gWD_TIMEOUT_G=2684355`: one timeout = 2**28/100 cycles, so the bench canary's
  200 us op timeout IS the silicon 20 ms on that scale; no preloads at all; `logs/section18_scaled.txt`):
  | check | bench | silicon-equivalent (x100) | board criterion |
  |---|---|---|---|
  | 18 (a) first fire after the stall | 26.875 ms | **2.69 s** | <= 3.5 s |
  | 18 (a) fires 2, 3 / unrec | 53.7 / 80.6 / 107.4 ms | 5.4 / 8.1 / **10.7 s** | escalation <= 20 s |
  | 18 (a) canary request drops/re-raises during it | 504 | | |
  | 18 (b) granted injector, drop every 200 us (=20 ms) | 28.23 ms (141 drops) | 2.82 s | |
  | 18 (c) 24 sessions of 1.4 ms (=140 ms) every 2 ms + canary | 3.49 M injector cycles = 1.3 timeouts, no fire | | no false fire |
  Same scaled run with the Rev. 1.20 timers (`evidence.sh r120b_r120 -gWD_TIMEOUT_G=2684355`): exit 1
  `FAIL: section 18 (a) [scaled]: fire 1 did not come within 2 timeouts (53.7 ms)` (= 5.4 s; Rev. 1.20 fires at abs).

Fails with the fix removed (`sim/core_tb/evidence.sh <variant> -gSECTION_G=18`, scratch copies under /tmp):
| variant | result |
|---|---|
| `none` (control) | exit 0, section 18 passed |
| `r120b_r120` - Rev. 1.20 timers (inj continuous, scan/ep cleared by request/grant) | exit 1 `FAIL: section 18 (a): expiry 1: no fire within 900 us of the preload ...` |
| `r120b_scan_clear` - scan/ep cleared by any request/grant | exit 1, same 18 (a) line |
| `r120b_pause_req` - scan/ep paused by a pending REQUEST too (the literal suggestion) | exit 1, same 18 (a) line |
| `r120b_inj_cont` - inj continuous (cleared when the request drops) | exit 1 `FAIL: section 18 (b): ... no fire 1 ms after the inj preload (200 us left, 20 drops) - each drop restarts the injector bound` |
| `r120b_inj_nosweep` - inj not cleared by a completed sweep | exit 1 `FAIL: section 18 (c): the watchdog fired on a healthy scan (canary on, 87688 injector cycles in 6 sessions ...)` |
| `r120_no_inj_bound` (re-targeted) -gSECTION_G=16 | exit 1 `FAIL: section 16 (b): ... did not fire the inj bound` |
Re-targeted to the 1.20b text: `r120_no_inj_bound`, `wd_inj_unbounded`, `wd_inj_nohold` (the last two not re-run).

Regression (RTL 501772a; scratch copies of HEAD, 4 configurations in parallel; full logs `logs/core_tb_*.log.xz`):
| bench | result | r120 reference |
|---|---|---|
| core_tb S2G64 geom 0 (= build.sh) | **ALL CHECKS PASSED**, `AUDIT: 460 write-backs; 0 made a frame worse` | 454 / 0 (section 18 adds 6) |
| core_tb S2G64 geom 1 | ALL CHECKS PASSED, 465 write-backs, 0 worse | 459 |
| core_tb S4G64 geom 0 | ALL CHECKS PASSED, 466 write-backs, 0 worse | 460 |
| core_tb S4G64 geom 1 | ALL CHECKS PASSED, 473 write-backs, 0 worse | 467 |
| sections 16 (a)-(c), 17 (a)-(d) (benches 16/17) | PASS in all four (16 (a) abs at 1.00002 ms, 16 (b) inj at 200.03 us, 16 (c) count 1..3 then unrec) | identical |
| alg_regress | `SUMMARY: 48 passed, 0 failed, 4 known limitation (XFAIL), 1 skipped` | identical |
| sim/axi_tb | `SUMMARY canary_axi_tb: 65438 checks, 0 failed` / ALL CHECKS PASSED (with new section F) | 65331 / 0 |
Logs: `logs/matrix.txt`, `logs/core_tb_S{2,4}G64g{0,1}.log.xz`, `logs/core_tb_S2G64g0_s16_s18_passlines.txt`,
`logs/evidence.txt`, `logs/section18_scaled.txt` (+ full `core_tb_section18_scaled.log.xz`), `logs/alg_regress.txt`,
`logs/axi_tb.txt`.

## 3. CTRL bit 18 and SCRUB_DIAG (r120_fl step 6 open item) - not a bug, bench check added
Silicon: STATUS[22:17] = 0x00 in every arm with CTRL b18 set, 0x12 with b18 = 0. Offline:
* the AXI slave uses slv_reg3(18) only for `HS_TEST_SEL` (one line); STATUS[23:16] = SCRUB_DIAG unconditionally;
  the 0x1C debug mux decodes CTRL[17], [13], [12], [10:8] only; in scrubber_ip `hs_test_sel` only selects
  `storm_lim`. No collision.
* STATUS[22:17] = SCRUB_DIAG[6:1] = two **3-bit wrapping** counters: [6:4] error_correction_done pulses, [3:1]
  start_error_correction pulses (reset with the core). The H1 rows explain every value: ctrl / sham = 0
  episodes -> 0x00; below = 8 frames in 8 columns = 8 episodes = 0 mod 8 -> 0x00; above with limit 16 = flag at
  exactly 16 episodes, then corrections inhibited = 0 mod 8 -> 0x00; above64 (limit 64, ~50 episodes) =
  2 mod 8 -> start 2 / done 2 = 0x12 (r119d identical).
* so the step-6 inhibit check ("diag frozen 1 s while the scan moves, sf = 1") is valid (the counters did not
  move), but reading 0 is no proof of a flag by itself; better board evidence: STATUS[31:24] / untouched frames,
  or diag before vs after with an episode count that is not a multiple of 8.
* `sim/axi_tb` section F (commit 8522ef0): with CTRL b18 set (canary off and on) every register incl. STATUS
  (SCRUB_DIAG = 0x5A in [23:16]), all eight debug selects + b12 and all control outputs equal Rev. 1.18, and
  HS_TEST_SEL follows b18: `SUMMARY canary_axi_tb: 65438 checks, 0 failed` (was 65331). Non-vacuous: a scratch
  slave that zeroes STATUS[23:16] under b18 fails (`logs/axi_tb_F_evidence.txt`:
  `FAIL: F SCRUB_DIAG (STATUS[23:16]) with CTRL b18: 00 / 00, expected 5A as with b18 = 0`).
No RTL change for this item.

## 4. Builds (05:11-05:28; `vivado/r120b_builds.sh` = r120_builds.sh with r120b names, `r120b_build.tcl` =
r120_build.tcl + optional `R120B_PLACE_DIRECTIVE`; maxThreads 2, nice 19, one build at a time; archives by
`archive_build.sh` as for r120)
| build | mode (OOC log) | LUT | FF | BRAM | vs r120 (LUT / FF) | WNS | worst path |
|---|---|---|---|---|---|---|---|
| r120b_prod (payload 55fb0d51) | TEST_MODE_G 0, S 2, G 64, HS 64 / 16 (select tied 0) | 4840 | 4232 | 20.5 | +77 / 0 | **+0.561** | syndr_handler/mem_module BRAM -> algorithm/i_read_syndromes_mem_reg/D |
| r120b_s4g64 (5f152f7f) | TEST_MODE_G 1, S 4, G 64 | 5638 | 4545 | 37.5 | +107 / 0 | +0.181 | attr_r_reg[11] -> syndr_handler/entry_group_reg[15]/CE |
| r120b_test (52efbd12) | TEST_MODE_G 1, S 2, G 64 | 4870 | 4288 | 20.5 | +83 / 0 | +0.188 | attr_r_reg[7] -> syndr_handler/rc_abort_cnt_reg[2]/CE |
* prod WNS +0.561 >= +0.2: ExtraTimingOpt not needed. FF unchanged (no new state); no worst path in the watchdog; the LUT delta is the
  pause enables on 2 x 28-bit counters x 3 replicas plus placement variance. Netlist (r120b_prod .ll):
  `wd_rep_g[0..2].inj_cnt` 28 bits each - nothing optimised away. `maps: ok` in all three MANIFESTs.
* Archives: `builds/r120b_prod_6d55815+dirty/`, `builds/r120b_s4g64_6d55815+dirty/`,
  `builds/r120b_test_6f4c7b6+dirty/` (6f4c7b6 = the merge of fix/r120's campaign files, made while the test build
  ran; RTL identical to 501772a/6d55815); bitstreams `bitstream/r120b_{test,prod,s4g64}.bit`. Lists (list A,
  canary candidate, wd/self-upset targets) must be regenerated from these archives (new placement; 0x401820
  w82 b9 is r120_test-specific - re-screen the stall bits on r120b_test).
* Vivado project files restored to HEAD after the builds.
* **Caveat (coordinator, 05:2x):** a golden-parity bank-aliasing fix may come from `../fpgaMaster-bank`
  (investigate/bank). These builds were already running when that note arrived; if the fix is confirmed and
  merged, all three must be rebuilt (same script) and this table replaced.

## 5. Board plan (not run; criteria fixed here). Usual rules: PLAIN planting, guard refuses columns 19-24,
`uptime` per block, > 5 % VOID = block invalid, board ownership per the board agent, CTRL b18 = 0 except step 6.
1. **Sanity, r120b_test, canary OFF**: S0 hashes (bit = archive, lists = build); vl_validate 0 BAD; JTAG baseline
   0 bits; pins_idle 120 s: 0 pin alarms, wd_fires 0, unrec 0; idle_pc 30 attach IDLE_QUIET; boot 3 x 30 s CTRL=0:
   fires 0, unrec 0; CTRL 0x40001 reads back, sf 0, scan alive, then 0x1.
2. **List A on r120b_test and r120b_prod** (regenerated): 172/172 PASS, sham/ctrl OK, neg_refuse 4/4,
   neg_masked >= 3/4, 0 VOID, wd=0 drops=0 skip=0 in every row; JTAG attach 0 bits (prod: exact=1 per row).
3. **Canary idle 10 min (r120b_test)**: canary_pick on the r120b_test archive, candidate 20/20; canary ON 600 s:
   passes 600 +-10 %, misses 0, canary_fail 0, SELF_FAULT 0, **wd_fires 0** (accumulated inj must not fire on
   the canary's own requests: ~1/s, < 1 ms each, sweeps between), raw_d = can_raw_d; JTAG attach 0 bits.
4. **Watchdog** (r120b_test): (a) r118_hold A: exactly ONE fire <= 3.5 s (inj), request revoked, scan back,
   unrec 0; B pause / C freeze 0 fires. (b) screen the r120b_test stall candidates (wd_screen, 8 s, canary OFF)
   for the par-calc-granted signature (live0 pc=1/1 sel=0 grant=001, frames flat); protocol bit = the first such
   bit. `wd_test_live.tcl 3 60000` canary ON and OFF + sham/ctrl: **PASS = every inj row first fire <= 3.5 s
   after the stall in BOTH ON and OFF, and WD_UNRECOVERABLE (unrec_end 1, SELF_FAULT pin) within 20 s (ON) /
   40 s (OFF)**; FAIL = any WD_FIRED_NOT_RECOVERED without escalation in 60 s, or ON first fire > 3.5 s.
   Expected: ON ~2.7 s first fire, unrec ~11-15 s; OFF 2.6 s / ~36 s. sham/ctrl WD_QUIET.
   (c) 2-3 further stall bits (scan-driver type and episode-held type), canary OFF and ON, 100 s window:
   every stalling row ends WD_UNRECOVERABLE (or WD_RECOVERED); with the canary ON the scan-driver type must now
   also fire <= 3.5 s (the canary's granted ops pause, no longer clear, the scan timer). canoff + JTAG 0 bits.
5. **Hit storm, test limit (r120b_test)**: hs120.tcl arms as in r120_fl step 6 (ctrl / sham / below / above x3 /
   above64). above: sf 1 <= 3 s, sf_src hs only, pin + IRQ 61, untouched > 0, 0 wrong, after ack clean. The
   SCRUB_DIAG inhibit read is 0 mod 8 by construction (section 3): judge the inhibit on untouched frames while
   the frame counter moves. JTAG 0 bits.
6. **Short three-arm self-upset block (r120b_test, canary ON)**: pins_sup PINS_ARMS 6211, N 100 (60 essential /
   20 control / 10 sham / 10 ctrl), 6 s window, list from the r120b_test archive: 0 pin/AXI alarms in
   sham/ctrl/control, every fatal caught by a pin, no row with >= 4 WD fires without unrec, VOID <= 5 %, JTAG
   0 bits after every fatal block and at the end.
STOP: false alarm at idle or in sham/ctrl, any WD fire during list A / canary idle, JTAG residue, MISCORRECTED.

## 6. Files
RTL: `rtl/v1.8/scrubber_ip.vhd` (wd_rep_g timers, `wd_inj_g`, sim-only `sim_hang_grant`, comment block). Bench:
`sim/core_tb/core_tb.vhd` (section 18, injector monitor, scaled mode), `sim/core_tb/evidence.sh` (r120b_*
variants, re-targeted patterns), `sim/axi_tb/canary_axi_tb.vhd` (section F). Scripts: `vivado/r120b_builds.sh`,
`vivado/r120b_build.sh`, `vivado/r120b_build.tcl`. Notes: WD_NOTES.md 13. fix/r120 (2d02ece, r120_fl campaign
files only) merged in 6f4c7b6. TRM/FINDINGS/thesis not edited.
