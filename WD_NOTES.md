# WD_NOTES — Rev. 1.18 watchdog hardening

Branch `fix/wd-escalation` (worktree `fpgaMaster-wd`), base `integ/rev1.17` bbfaf25.
**Simulation only.** Nothing here has been on the board; no Vivado run was made (the board and
Vivado were in use by the r117d night run). Every number about LUT/FF/timing is an estimate and is
labelled so.

Files touched: `rtl/v1.8/scrubber_ip.vhd`, `rtl/v1.8/scrubber_ip_pkg.vhd`,
`rtl/v1.8/scrubber_wrapper.vhd`, `rtl/modules/fault_injection/fault_Injection_axi_interface.vhd`,
`sim/core_tb/core_tb.vhd`, `sim/core_tb/evidence.sh`, `sim/core_tb/wd_synth.sh` (new),
`vivado/lib.tcl`, `vivado/wd_test.tcl`, this file.

## 1. What was wrong (from the code, before any silicon diagnosis)

Rev. 1.17 `watchdog_p`: one process, two counters (`wd_cnt` 2.68 s, `wd_ep_cnt` 10.7 s), both
**held at zero while any of** `enable='0'`, `test_freeze='1'`, `parity_calc_done='1'`, injector
request, injector grant **was high**. Each is a level; a level can stick; a stuck level silenced
the watchdog for ever. Three of the ten scan-stalling bits of r117c never fired (README B.2), and
the two r117d bits of tonight did not fire in a 9 s window (which is also shorter than the
10.7 s episode limit, so those ten trials do not separate "never" from "late").

When it did fire it fired for ever (four bits: one fire per 2.68 s, scan never back; two bits:
continuous firing, +240 in 9 s). A soft reset cannot repair a flipped configuration bit.

And the watchdog was one un-replicated process in the fabric it guards.

## 2. Design (as implemented in `scrubber_ip.vhd`, block "Rev. 1.18 WATCHDOG")

### 2.1 Progress is an event
Progress = a **rising edge** of `parity_calc_done` (a scan or compare pass has just completed),
detected separately in each replica. The level proves nothing and clears nothing.

### 2.2 Three timers, every hold-off bounded
All three are cleared by progress, by the raw reset, during the watchdog's own soft reset, and by
a **commanded pause**: `enable='0'` (CTRL b5 `scan_pause`) and `test_freeze='1'` (CTRL b7).

| timer | limit (default, 100 MHz) | additionally held at zero by | catches |
|---|---|---|---|
| scan | `wd_timeout_cycles` = 2.68 s | a correction episode in flight (`sh_busy`, or algorithm request/grant with `err_corr_busy`); injector request or grant | the scan-loop hang |
| ep | `wd_ep_factor_c` (4) x timeout = 10.7 s | injector request or grant | a hang that starts inside an episode (audit D10) |
| abs | `wd_abs_factor` (8) x timeout = 21.5 s | **nothing** | everything else: it is the bound on the injector hold-off and the absolute last-resort limit in one |

- The injector hold-off is therefore bounded by `wd_abs_factor` timeouts measured from the last
  completed pass. One counter serves as "the injector's own timer" and as "the absolute limit":
  a second, longer absolute limit would be unreachable in a healthy replica (abs already ignores
  every hold-off) and so untestable; I did not add dead logic. If a different bound is wanted for
  the injector than for "anything", that is a second 4-bit compare on the same counter.
- Why the injector still holds off `ep` (instead of letting `ep` be the bound): otherwise a long
  but legitimate session ending at, say, 10.6 s would be followed by a fire 0.1 s after the
  scrubber gets the port back. With the hold-off, release is followed by a full allowance.
- Legitimate injector use against the 21.5 s bound: one `inject` holds the request ~70 ms
  (`lib.tcl`: 20 ms + 30 ms + JTAG latency), `inject_timed` about the same; between two
  injections the request is dropped and the scan completes passes within microseconds, which
  clears every timer. Multi-upset planting that keeps the request for the whole session is done
  under `test_freeze` in TEST builds (unbounded there, see below). A host that holds the bare
  request for more than 21.5 s with the scan parked gets one soft reset (golden preserved) and
  loses the port until it withdraws the request (`inj_revoke`, §3). Raise `wd_abs_factor`
  (max 15 = 40 s) if a flow needs more.
- **Unbounded hold-offs that remain, deliberately:**
  - `enable='0'` in every build (software pause; `scan_pause` is an AXI register bit, a stuck bit
    there stops scan and watchdog together - the heartbeat stops, the PS sees DEAD).
  - `test_freeze='1'` in TEST builds only. The production wrapper (`TEST_MODE_G=false`) ties the
    port to '0' (`test_freeze_g`), so in production the term is constant and
    **`enable='0'` is the only unbounded hold-off**.
  - TEST builds only: `FREEZE_CLK` gates the core clock, and the watchdog runs on the core clock;
    a stopped clock stops the watchdog. Not changed (moving the watchdog to `clk_free` would make
    it fire during a commanded clock freeze). Production has no BUFGCE.
- Long limits are a base counter of one timeout plus a 4-bit count of timeouts: no product has to
  fit an integer (8 x 2^28 = 2^31 does not). Each compare against a limit feeds one
  terminal-count **register** (`scan_tc`, `ep_btc`/`ep_tc`, `abs_btc`/`abs_tc`); the fire request
  of a replica is a register too. Nothing combinational longer than a 28-bit equality into one
  flip-flop.
- Elaboration asserts (D9 kept): counter width holds `wd_timeout_cycles-1`; timeout 0 or >= 16;
  `wd_abs_factor` 1..15; `wd_max_fires` 0..14; warning if `wd_abs_factor < 4`.

### 2.3 The 2026-09-01 root cause stays fixed
(A soft reset during an injector operation -> golden re-init -> the injected error learned as
golden -> permanently uncorrectable frame.) Three things stand in the way now, and the long
comment in the RTL says so:
1. injector request/grant still hold off `scan` and `ep`;
2. the bound on that hold-off is 21.5 s against operations of tens of ms;
3. a watchdog soft reset does not re-initialise golden at all (`preserve_init => wd_rst`, already
   in Rev. 1.17 - the task brief's "every soft reset costs a golden re-init" is not what the code
   does; bench section 1 times it: init is back 16 cycles after the reset, not ~74 us).
Bench: section 1 ("golden PRESERVED"), section 10 (b) (a session inside the bound with a
double-bit upset planted during it: no fire, upset corrected afterwards from the intact golden),
`evidence.sh wd_inj_nohold` (the defect put back: fails).

### 2.4 Escalation
- Each fire: `wd_fires`+1, 16-cycle soft reset (`core_reset`), golden preserved, consecutive
  count +1.
- The consecutive count is cleared by a completed **sweep** (`scan_wrap`: the scan went round the
  whole device), not by a completed pass. A pass or two after the reset is not a recovery: the
  hang may sit at one column (bench (e2) makes exactly that).
- With the count at `wd_max_fires` (3), the next expiry issues **no** reset: sticky
  `wd_unrecoverable`, timers cleared and stopped, corrections inhibited (the same gate as
  `self_fault`, one register later so the gate stays one LUT), wrapper pin `SELF_FAULT` high.
  The N-th reset is given its chance first; the flag comes one limit later:
  scan-loop hang 4 x 2.68 = 10.7 s after the stall begins, episode hang 4 x 10.7 = 43 s.
  (A stuck injector request does not escalate: the first fire, at 21.5 s, revokes it - §3.
  The PS learns of DEAD from the heartbeat within milliseconds; the flag says "and resets did
  not help".)
- Everything else stays observable: scan, capture, AXI, heartbeat run on if they can; if the
  stall ends by itself the sweep counter moves again while the flag stays.
- Cleared by the raw reset or `self_fault_ack` (CTRL b14). **Decision: the ack re-arms the
  watchdog** (flag and count to zero, timers from zero, three more attempts). Reason: after the
  PS has repaired or reprogrammed, or an operator has looked, a disarmed watchdog would be a
  silent hazard; and the ack is the existing "I have seen it" of this design. While the ack bit
  is HELD high the watchdog keeps firing without escalating (= Rev. 1.17 behaviour): a stuck ack
  bit degrades the escalation, it does not silence the watchdog. CTRL b14 keeps all its Rev.
  1.16/1.17 effects (hit-storm detector, veto / buffer-abort stickies).
- `wd_max_fires = 0` disables escalation.

### 2.5 Heartbeat
`pass_count` (4 bits) counts completed sweeps; raw reset only (a soft reset neither clears nor
toggles it). Bit 0 is the wrapper pin `HEARTBEAT`: one toggle per sweep, 3.3 ms on the xc7z010,
so ~150 Hz while healthy, still in any stall and while paused/frozen. CAPFLAGS 18:15 = the
counter (bit 15 = the pin). It is one un-replicated counter: a supervisor must check the RATE in
a window (too few AND too many edges), because one upset can stop a toggle and - less likely -
make its enable stick. For a polling host the 4-bit counter aliases every 53 ms; `frames_now`
(dbg select 2) remains the robust AXI liveness figure.

### 2.6 Self-protection (generic `tmr_enable`, as elsewhere in the project)
Three complete replicas (`wd_rep_g`): own edge detector, own three timers and terminal-count
registers, own copy of the small state (reset-hold counter, consecutive count, unrecoverable
flag, reset flag), own voters on the copies and on the three fire requests (DONT_TOUCH on the
registers and on each replica's voted nets so synthesis cannot merge the replicas). Single:
the two final voters (`wd_rst`, `wd_unrecoverable`), the raw inputs, the observation logic
(`wd_fires`, `pass_count`, the registered inhibit).
- Timers are not voted bit by bit (that would be ~90 voters): all replicas clear on the same
  events, so a flipped counter heals at the next completed pass, tens of microseconds in a
  healthy scrubber. What is voted is each replica's registered fire request.
- The small state re-samples the vote every cycle (the project's feedback-voter style): a flipped
  copy heals in one cycle.
- Why the long counters are replicated too (the brief asked whether it is worth it): on r117c two
  of ten scan-stalling bits made the watchdog fire continuously - the likeliest reading is an
  upset in the watchdog's own counter/compare. With un-replicated counters one such upset either
  silences the watchdog or turns it into a reset generator that takes a healthy scrubber down,
  and escalation does not catch a storm in which sweeps complete between resets. Cost in §6.
  `tmr_enable=false` builds one replica (hardness A/B, and the fallback if timing objects).

## 3. Reset scope of the soft reset (`core_reset = reset or wd_rst`)

Read from the code at module/port level plus the exceptions the code documents; a
register-by-register audit of `syndrome_handler` / `edc_algorithm` internals was NOT done.

| what | clock | reset by `wd_rst`? | note |
|---|---|---|---|
| `icap_controller` | `clk_free` | yes, all of it | state -> `UNSYNCED_S`; this is what gets it out of `FAILED_SYNC_S` ("remain here until reset") and out of a read burst that waits for one event |
| `icap_arbiter` | `clk_free` | yes, all of it | state, `arbiter_register`, `selected_channel`, **`grant_register`**, `icap_granted` |
| `parity_calculator` | `clk` | yes, except `initialized_a/b/c` | `preserve_init => wd_rst`: the golden store stays valid, no re-init |
| `syndrome_handler` | `clk` | yes | except `rc_abort_cnt` (initial value only, on purpose) |
| `edc_algorithm` (FSM, ICAP interface, read arbiter, FIFO pointers) | `clk` | yes | except `i_veto_count` (initial value only) |
| `golden_parity_mem`, `calc_parity_mem` control | `clk` | yes | |
| scan driver, `diag_proc`, `alg_fx_p`, `mark_skip_p` | `clk` | yes | the scan restarts at `start_frame_addr`; a mark-and-skip in force is forgotten (the column is tried again) |
| BRAM contents: golden parity store, calc parity, syndrome memory, frame buffer | - | no | golden is kept on purpose; the others are rewritten per pass / per episode |
| TMR'd registers | `clk` | with their module (`initialized` kept) | |
| `hit_storm_p`, `corr_guard_p`, `init_drop_p`, veto / re-count counters | `clk` | no (raw reset / ack / never) | evidence must survive a fire |
| watchdog replicas, `wd_fires`, `pass_count`, `inj_revoke` | `clk` | no | raw reset (`wd_fires`: none) |
| `freeze_handoff_p` | `clk_free` | no | has no state to be stuck in: with `test_freeze='0'` its else-branch clears everything every cycle |
| AXI slave + injector FSM (CTRL bits `scan_pause`, `hold`, `test_freeze`, `freeze_clk`, injector request/start; capture latch) | `S_AXI_ACLK` | no | `S_AXI_ARESETN` only; software state, must not be wiped by the PL |
| BUFGCE, ICAPE2 / FRAME_ECCE2 (configuration-logic state) | - | no | the controller's re-sync after the reset is what recovers the port |

Stalls that can live outside the reset's reach, and what was done:
- **Injector request left standing** (CTRL b1 is a register in the AXI slave; host gone or bit
  flipped). The arbiter is reset, the request is still up, it wins again, the scrubber never gets
  the port back. Extending the reset to the AXI slave is not safe (it would wipe the PS's CTRL
  word under a live AXI master). Instead: **`inj_revoke`** - a request that is up when the
  watchdog fires is masked at the arbiter until the injector withdraws it. Every legitimate use
  writes the request low before raising it (`lib.tcl inject`: `ctrl $base` first), so a live
  injector sees no difference, and no fire can come while a request is younger than 21.5 s unless
  the scrubber itself hangs. Visible to software: CTRL b1 = 1 while the live word shows
  `inj=0/..` (`wdholds` prints `inj_REVOKED`). Bench section 10 (b2).
- `scan_pause` / `test_freeze` / `freeze_clk` stuck: commanded pauses by definition; not
  recoverable from inside, heartbeat stops, PS decides.
- Configuration-logic state (ICAP left mid-packet): the controller re-syncs after each reset;
  if that does not help, N fires and `wd_unrecoverable`.
- Ordered ICAP hand-off (`tf_stop` -> controller idle -> `tf_release`): the watchdog cannot
  fire during `test_freeze` (hold-off), and `freeze_handoff_p` is not reset by `wd_rst`. If
  `test_freeze` is raised within the 16 cycles of a soft reset, the controller is in reset
  (`busy='0'`), so `tf_release`/`ICAP_FREE` rise at once and the injector is granted a port whose
  controller is `UNSYNCED_S` rather than parked in `SYNCED_S` - the same situation as an
  injection right after the power-on reset (the controller syncs on the first start). Not
  changed. TEST builds only: if `FREEZE_CLK` stops the core clock inside those 16 cycles,
  `wd_rst` stays asserted on the `clk_free` modules for the length of the clock freeze.

## 4. What each mechanism covers and what it does not

| mechanism | covers | does NOT cover |
|---|---|---|
| edge progress | any level stuck on `parity_calc_done` | a `parity_calc_done` that keeps pulsing while the scan goes nowhere (livelock on one group): the timers are cleared; the heartbeat (sweeps) stops, so the PS still sees DEAD |
| scan / ep / abs timers | transient hangs of the scan loop, inside an episode, under a stuck injector request or grant | a hang with `enable='0'` stuck; TEST builds: `test_freeze` stuck, core clock stopped |
| soft reset | state that a reset restores (FSMs, arbiter, controller, FIFO pointers) | **a flipped configuration bit in the scan / calculator / ICAP path** - the reset re-enters the hang (r117c: 4 of 10 stalling bits) |
| `inj_revoke` | a standing injector request after a fire | - |
| escalation | endless resets on a stall that resets do not clear: stops after 3, reports | it repairs nothing. A reset storm in which whole sweeps complete between fires is not escalated (count cleared each time) - with three replicas that needs two upsets |
| heartbeat | DEAD detection by the PS without AXI | its own flip-flop/enable (un-replicated): check the rate in a window |
| three replicas | one upset anywhere inside one replica (timer, compare, edge detector, its copy of the small state, its voters): neither a spurious fire nor silence | the two final voters, the single input nets (`parity_calc_done`, `scan_wrap`, `enable`, ...), two upsets in different replicas, latent faults (there is no "replicas disagree" status bit: no CAPFLAGS bit left) |

The honest claim after this change: **the watchdog recovers transient hangs; it reports the rest
(`wd_unrecoverable` / `SELF_FAULT`, heartbeat still) instead of resetting for ever; repairing a
flipped bit in the scrubber's own logic is the PS supervisor's job (PCAP reprogram).**

## 5. Interfaces

### Generics (`scrubber_ip`, defaults in `scrubber_ip_pkg`)
| generic | default | meaning |
|---|---|---|
| `wd_timeout_cycles` | 2^28 (2.68 s) | unchanged; 0 = watchdog off |
| `wd_abs_factor` | 8 (21.5 s) | absolute limit / injector hold-off bound, in timeouts; 1..15 |
| `wd_max_fires` | 3 | consecutive fires before `wd_unrecoverable`; 0 = never; 0..14 |
| `tmr_enable` | true | existing generic; false = one watchdog replica |
(`wd_ep_factor_c` = 4 stays a constant.) The wrapper passes none of them (defaults).

### Ports added
`scrubber_ip`: `wd_unrecoverable` (out), `pass_count(3:0)` (out), `wd_dbg(8:0)` (out, bench),
`sim_wd_fault(9:0)` (in, simulation hooks, default 0). `self_fault` is unchanged (hit storm only).
`scrubber_wrapper`: **`HEARTBEAT`** (out). `SELF_FAULT` = hit-storm self-fault OR
`wd_unrecoverable`. `Fault_Injection_v1_0_S00_AXI`: `WD_STATUS(4:0)` (in, default 0).

### AXI (CAPFLAGS, 0x14) - bits 18:14 were verified free (`slv_reg5(18 downto 14) <= 0`)
| bit | meaning | cleared by |
|---|---|---|
| 14 | `wd_unrecoverable`, sticky | raw reset, CTRL b14 (which also re-arms the watchdog) |
| 15 | heartbeat = LSB of the sweep counter (wrapper pin `HEARTBEAT`) | - |
| 18:15 | completed sweeps mod 16 | raw reset |
All other bits unchanged (3 = hit-storm self-fault only; 13:4 guards; 23:19 recovery word, b19 =
`wd_fires` parity; 31:24 PCALC). `core_live` (0x1C with CTRL b12) unchanged; b25 now shows the
injector request AFTER the revoke mask.

### Scripts (this worktree only)
`vivado/lib.tcl`: `::WD` (timeout_ms 2684, ep_factor 4, abs_factor 8, max_fires 3),
`wd_longest_ms`, `wdunrec`, `sweeps`, `wdholds` (which hold-offs are asserted now: pause, freeze,
clk, inj_req, inj_grant, inj_REVOKED, episode), `wdinfo` (one line).
`vivado/wd_test.tcl`: window `auto`/`0` = 1.5 x the longest limit (32.2 s), `esc` = 51.5 s; a NOTE
if a shorter window is given; `WDLIVE` lines (live word decoded + hold-offs at the first stalled
poll, at each change, at the end); columns `unrec_end, fire_ms, holds, live_stall` inserted
before the verdict (the first 14 columns and "verdict = last" are unchanged); verdict
`WD_UNRECOVERABLE`. Syntax-checked with tclsh against stubs; **not run on the board**.

## 6. Resources (ESTIMATE - no Vivado run)

`sim/core_tb/wd_synth.sh` cuts the watchdog out of `scrubber_ip.vhd`, analyses it with
`ghdl --std=93` (clean) and synthesises it with `ghdl --synth --std=93` (no latch):
- flip-flops in the unoptimised ghdl netlist: **346** with three replicas, **126** with
  `tmr_enable=false`. Two of them (`wd_pcd_d`, `wd_pass_tgl`) feed only `wd_dbg(8)`, open in the
  wrapper. The Rev. 1.17 watchdog had 74 (29 + 31 counter bits, 5 hold, 1 reset, 8 fires).
  **Estimate: +270 FF.** Per replica: 3 x 28 counter bits, 2 x 4 tick bits, 5 terminal-count
  flags, edge detector, fire request, 11 bits of small state.
- LUTs, estimated by hand (one LUT per counter bit, six per 28-bit constant compare, twelve voters
  and about twelve next-state LUTs per replica): ~140 per replica, ~430 in all against ~85 before.
  **Estimate: +340 LUT** (about +7 % of r117c_test's 4989; the xc7z010 has 17600).
- Timing: the replicas touch the rest of the core through a handful of nets (`wd_rst`, the
  inhibit register, `inj_revoke`); the longest new path is a 28-bit carry chain or a 28-bit
  equality into one flip-flop. `wd_rst` is now a 3-input voter on three flip-flops instead of one
  flip-flop (one LUT, can merge with `reset or wd_rst`). The correction gate got one input and no
  level (it reads a register). With +0.18..+0.33 ns of slack this still has to be SEEN in a
  build; if it does not close, `tmr_enable` cannot be used as the fallback without also
  switching off the handler/calculator TMR - a separate generic would be a three-line change.
- The brief asked whether replicating the long counters is worth ~90 FF. It costs ~200 FF (two
  more replicas of 98). Reason for paying: §2.6. The cheaper variant (counters single, only the
  flags/small state voted) leaves "one upset in the counter or its compare silences the watchdog
  or makes it fire for ever" exactly as observed on r117c.

## 7. Bench evidence (`sim/core_tb`, S=2 G=64 GEOM 0, production timeout through `sim_wd_near`)

`sim_wd_near` now preloads three timers: scan 200 us, episode 400 us, absolute 600 us short of
their limits (so each hang is still caught by the timer that catches it in real time). Needs
`wd_timeout_cycles > 60000`; sections 9..13 are skipped with a shorter `WD_TIMEOUT_G`.
"Before" = `evidence.sh <variant>`: the worktree copied to a scratch directory with ONE mechanism
reverted (to the Rev. 1.17 behaviour where there was one). The Rev. 1.17 RTL itself cannot run
sections 9..13 (the ports and hooks they use do not exist there). Commands:
`EVDIR=/tmp/wd_ev ./evidence.sh <variant> -gSECTION_G=<n>`; control `evidence.sh none ...`.

| check | section | variant (what is reverted) | BEFORE (variant) | AFTER (this branch) |
|---|---|---|---|---|
| (a) `parity_calc_done` stuck high | 9 | `wd_pcd_level` (progress = level, as Rev. 1.17) | `FAIL: (a) watchdog silenced by parity_calc_done stuck high (no fire 2000000000000 fs after the preload; 200 us were left on the scan timer)` | `PASS: (a) parity_calc_done stuck high: fired 200020000000 fs after the preload; scan back once it is released` |
| (b) injector request stuck | 10 | `wd_inj_unbounded` (injector holds off every timer, as Rev. 1.17) | `FAIL: (b) watchdog silenced by an injector request stuck high (no fire 2000000000000 fs after the preload; the absolute limit was 600 us away)` | `PASS: (b) injector request stuck high: fired at the absolute limit, 600020000000 fs after the preload` |
| (b) legitimate session inside the bound; golden not disturbed (2026-09-01) | 10 | `wd_inj_nohold` (injector no hold-off at all = the 2026-09-01 defect) | `FAIL: (b) watchdog fired during a legitimate injector session (550 us held, the bound was 600 us away) - the 2026-09-01 hazard` | `PASS: (b) injector session inside the bound: no fire, golden intact (the double-bit planted during it is corrected)` |
| (b2) request left standing after the fire | 10 | `wd_no_revoke` | `FAIL: (b) the scan did not come back after the fire: the injector request, still high, took the port again (the soft reset does not reach it)` | `PASS: (b2) the request left standing is revoked by the fire: scan back without the injector letting go; a fresh request gets the port again` |
| (c) injector grant stuck (as the watchdog sees it), scan starved | 10 | `wd_inj_unbounded` | (the run stops at (b), same mechanism) | `PASS: (c) injector grant stuck high: fired at the absolute limit, 600020000000 fs after the preload; quiet once the scan runs again` |
| (d) hang inside an episode -> episode limit | 6 | `d10` (an episode holds off the episode timer) | `FAIL: (d) hang inside an episode: fired 600040000000 fs after the preload, not at the episode limit (400 us)` (Rev. 1.17 with the same defect: never; here the absolute limit catches it) | `PASS: episode watchdog fired on a hang with the handler busy; golden preserved` (now with the 300..500 us window asserted) |
| (e) stall the reset cannot clear | 11 | `wd_no_escalate` (as Rev. 1.17) | `FAIL: (e) no escalation after 3 consecutive fires: wd_unrecoverable='0', fires since the last one: 1` | `PASS: (e) 3 fires, then wd_unrecoverable: no further reset in 3 more expiries, golden never re-initialised, corrections inhibited, sticky` |
| (e) corrections inhibited | 11 | `wd_no_inhibit` | `FAIL: (e) a correction was started while wd_unrecoverable (write-backs +1, dirty frames 0)` | same PASS line; then `PASS: (e) acknowledge clears the flag, the held upset is corrected, the watchdog is armed again` |
| (e2) one pass after each reset, never a sweep | 11 | `wd_pass_recovers` (count cleared by any completed pass) | `FAIL: (e2) a single completed pass after each reset was taken for a recovery: wd_unrecoverable='0' after 3 fires, fires since: 1` | `PASS: (e2) one pass per reset and no sweep: escalated after 3 fires` |
| (f) stalls the reset does clear | 12 | `wd_no_consec_clear` | `FAIL: (f) stall 1: consecutive count 1 after a completed sweep (expected 0), wd_unrecoverable='0'` | `PASS: (f) 5 stalls in a row, each cleared by its reset: one fire each, count back to 0 after the sweep, no escalation` |
| (g) heartbeat | 9 | `wd_no_heartbeat` | `FAIL: (g) heartbeat: 0 toggle(s) in 1 ms of healthy scanning (one per completed sweep expected)` | `PASS: (g) heartbeat: 13 sweeps counted in 1 ms, still for 500 us of stall, back after it` |
| (h) one faulty replica | 13 | `wd_no_vote` (every vote returns replica 0) | `FAIL: (h) a stuck fire request in replica 0 fired the watchdog (fires +3)` | `PASS: (h) each replica in turn with a stuck-high fire request, stuck reset copies, stuck escalation copies and a stuck-low fire request: no spurious fire, no reset, no escalation, real stalls still fire` |
| TEST_FREEZE is a hold-off (Rev. 1.17 check, kept) | 7 | `wd_freeze` (pattern updated to the new code) | `FAIL: watchdog fired while the scan was parked by TEST_FREEZE (a commanded silence, not a hang)` | passes in the full run |
| D9 static (Rev. 1.17 check, kept) | 1 | `d9_range` (counters 24 bits wide) | elaboration: `scrubber_ip: the watchdog counters (24 bits) cannot reach wd_timeout_cycles = 268435456 - the watchdog could never fire` | elaborates |

Notes on the checks:
- (h) forces, for each replica in turn and as LEVELS held for 100..300 us: its fire request high
  (healthy scan: no fire); its reset-hold counter at 16 and its reset flag high (no reset); its
  consecutive count at 15 and its unrecoverable copy high (no flag, a correction still runs);
  its fire request low during a real stall (the fire still comes, < 300 us after the preload).
  These are hooks at the replica's registers (`sim_wd_fault`), not flips of individual counter
  bits, and the two final voters are not exercised. The `wd_no_vote` variant shows the first
  failure only (replica 0, spurious fire).
- (c) is a fault in the watchdog's VIEW of the grant (the arbiter's real grant register is reset
  by the soft reset and has no hook); the stall is supplied by `sim_hang`.
- (e) "no further golden re-inits": `scrub_diag(0)` (init, live) is sampled high after each of
  three further expiries and `wd_dbg(7)` (soft reset) low; a re-init would take ~74 us of init
  low and is not excluded between samples by this check alone - the fire counter is, and a
  re-init without a reset has no cause in this stimulus.
- A race found by (e2) and fixed: an acknowledge arriving 1..2 cycles after `wd_unrecoverable`
  found the fire request still standing and produced one more fire. The request is now gated
  with the replica's own `v_unrec`/`v_rst`.

## 8. Silicon test plan (nothing below has been run)

Stalling bits are placement-specific (`wd_targets.py` header): the r117c/r117d bits will not hit
the same logic in a Rev. 1.18 build. So the plan has a part on the bitstream that exists and a
part for the build that does not.

**A. Tomorrow, on `r117d_test`, with THIS worktree's `wd_test.tcl`/`lib.tcl` (no new build).**
The Rev. 1.17 RTL reads 0 in CAPFLAGS 18:14, the scripts cope. Longest limit there is the
episode limit, 10.7 s -> window 17000 ms.
`wd_test.tcl 5 17000 0x400D1F 69 24 0x40129B 74 13` (and the r117c bits on `r117c_test`:
`0x401622 89 13  0x400D21 22 11  0x001623 34 11  0x400D1A 22 26`).
Read per trial: `wd_fires_d`, `fire_ms`, `holds`, the `WDLIVE` lines. Expected classes:
- `fire_ms` near 10700 with `holds=episode` -> a late fire (episode hang); last night's NO_WD in
  9 s was the window. Rev. 1.18: same time, then escalation.
- no fire in 17 s, `holds=inj_req`/`inj_grant` -> silenced by a stuck injector line. Rev. 1.18:
  fires at 21.5 s, request revoked.
- no fire in 17 s, `holds=none`, scan state parked in ISSUE (`scan=1`) -> `parity_calc_done`
  stuck high (not in the live word; inferred) - or the watchdog itself was hit. Rev. 1.18: fires
  at 2.68 s in the first case; in the second, one replica is outvoted.
- no fire, `holds=pause` -> the bit flipped `scan_pause`: unbounded by design, heartbeat only.

**B. Rev. 1.18 build (`r118_test`, `r118_prod`), before any record run.** Synthesis log: the
`wd_rep_g[0..2]` registers exist (~340 FF under `scrubber/wd_rep_g*`; D9 was a removed register),
no "merged"/"removed" message on them, WNS >= 0. Then: idle 360 s (`r117_idle.tcl` + `wdinfo`):
`wd_fires` 0, `unrec` 0, `sweeps` moving in every sample, `HEARTBEAT` ~150 Hz if wired; list A
(172 rows) as on r117c: 172/172 with `wd_fires` 0 (the 2026-09-01 regression on silicon).
Directed, no bit hunting, `wd_test`-free:
- `ctrl 0x3` (request held, no Start) for 40 s: scan parked, ONE fire at ~21.5 s after the last
  sweep, then scan back with CTRL b1 still 1 (`wdholds` = `inj_REVOKED`), `unrec` 0.
- `ctrl 0x21` (pause) 60 s: no fire. TEST build: `freeze` 60 s: no fire; thaw: scan back.
STOP rule as in README: a fire at idle, or `unrec` at idle, stops record runs.

**C. Rev. 1.18 build: stalling bits of ITS placement.** `wd_targets.py` -> `wd_screen.tcl` (use a
32 s observation there too), then `wd_test.tcl 5 auto <bits>` (window 32.2 s; `esc` = 51.5 s for
bits that show `holds=episode`). Expected classes, per stalling bit, 5/5 each:
- `WD_RECOVERED`: one fire, scan/init/canary back, `unrec_end` 0 (the 0x00131A class).
- `WD_UNRECOVERABLE`: `wd_fires_d` exactly 3, `fire_ms` ~2.7/5.4/8.1 s (scan-loop) and
  `unrec_end` 1 by ~10.7 s, no fire afterwards, CAPFLAGS b3 still 0, sham/ctrl `WD_QUIET`;
  then by hand: `sf_ack` -> three more fires and `unrec` again (re-armed).
- `NO_WD` within 32.2 s is a finding unless `holds=pause`; continuous firing (`wd_fires_d` > 3
  in one window) is a finding (it needs two replicas or a final voter).
- a bit inside ONE watchdog replica should come out `NOT_STALLED`/quiet - invisible from
  outside (no disagreement bit).

## 9. Merge notes (for `integ/rev1.17`; nothing was pushed or merged)

- `git merge fix/wd-escalation` (base bbfaf25). Conflicts only if the night run committed to the
  same files; `vivado/lib.tcl` / `vivado/wd_test.tcl` are the likely ones (my changes: one block
  before `proc sf_ack`, and `wd_test.tcl` header/`wd_trial`/the CSV header).
- Interface changes: §5. `scrubber_wrapper` has a new pin `HEARTBEAT` -> `update_module_reference`
  (r117_build.tcl prints the pin list); leave it open or take it to EMIO GPIO / an interrupt for
  the PS supervisor (that changes the PS configuration - not done here). `SELF_FAULT` now also
  means `wd_unrecoverable`.
- BEHAVIOUR CHANGES a campaign must know: (1) the watchdog fires on stalls it used to ignore;
  (2) at most 3 consecutive fires, then `unrec` and NO corrections until `sf_ack` - a script that
  sees detections without corrections must read 0x14 b14 as well as b3; (3) a bare injector
  request held > 21.5 s with no pass completing is reset once and revoked; (4) `sf_ack` (CTRL
  b14) now also clears `wd_unrecoverable` and re-arms the watchdog; while it is held high there
  is no escalation; (5) `core_live` b25 shows the request after the revoke mask.
- `campaign/2026-11-24_r117d_run/summarise.py` reads WD rows by column name (the inserted columns
  do not disturb it) but does not know the verdict `WD_UNRECOVERABLE`: add it to its classes
  before a Rev. 1.18 watchdog run. `s3_watchdog.sh` passes `5 9000`: use `auto`.
- `lib.tcl ::WD` mirrors the RTL defaults; change both together.
- Bench: `sim_wd_near` needs `wd_timeout_cycles > 60000` now (was > 20000); sections 9..13 and
  the (d) timing are skipped below that. `evidence.sh`: the Rev. 1.17 variants `d9_range`,
  `d9_noassert`, `d10`, `wd_freeze` were re-pointed at the new code (their old patterns no
  longer exist); all four still fail as intended.
- Not touched: `docs/`, FINDINGS.md, `hit_storm_p`, the correction path, the calculator.

## 10. Open doubts

1. **No synthesis.** DONT_TOUCH on signals declared inside a generate, three processes driving
   separate elements of one array signal, static asserts with `numeric_std` calls: all legal
   VHDL-93 and analysed by GHDL; Vivado has not seen them. Check that the replicas are neither
   merged nor removed, and the slack.
2. **Edge progress on silicon.** If some legitimate state holds `parity_calc_done` high without
   edges for > 2.68 s while enabled, not frozen, no episode and no injector, Rev. 1.17 was silent
   and Rev. 1.18 fires. I found none in the scan driver (it waits for the level to DROP before
   every pass); the idle test of plan B is the check.
3. `tmr_enable` also switches the handler/calculator TMR: there is no way to drop only the
   watchdog replicas if timing objects. A separate generic is a three-line change.
4. The consecutive count is cleared by `scan_wrap`, a single net: stuck high = no escalation
   (Rev. 1.17 behaviour), stuck low = a false `unrec` only after three real fires.
5. The `(e)` timing choice: the flag comes one limit AFTER the N-th fire (the N-th reset gets its
   chance). For an episode hang that is 43 s. If the PS supervisor wants the flag sooner, flag at
   the N-th expiry instead (one line) or lower `wd_max_fires`.
6. `inj_revoke` is un-replicated and has no status bit of its own (inferred from CTRL b1 vs
   live b25). Stuck high it only disables the injector.
7. The reset-scope table was not checked register by register inside `syndrome_handler` and
   `edc_algorithm`.
8. The bench hang is always `sim_hang` (calculator request starved) or a forced level; an upset
   in real scan logic may behave differently after the reset - that is what plan C is for.

## 11. Full runs on this branch (RTL of commit 4b31a66; logs under /tmp/wdt, not kept)

- `sim/core_tb/build.sh` (S2G64, GEOM 0): `==== CORE CLOSED-LOOP TB: ALL CHECKS PASSED ====`,
  `AUDIT: 152 write-backs; 0 made a frame worse (0 of them in 0 XFAIL check(s)); 0 changed nothing; XPASS: 0`.
  Base bbfaf25: 145 write-backs. The 7 more are the new sections' own injections ((b) 2, (e) 1,
  (f) 1, (h) 3). With the new RTL and the OLD bench the count was 145, as on the base.
- `run_matrix.sh 2 64`: geom 0 / 1 PASS, 152 / 157 write-backs, 0 worse (base 145 / 150).
- `run_matrix.sh 4 64`: geom 0 / 1 PASS, 158 / 165 write-backs, 0 worse (base 151 / 158).
- `sim/core_tb/wd_synth.sh`: `ghdl -a --std=93` of the watchdog cut-out clean; `ghdl --synth
  --std=93`: no latch, no warning; 346 FF (126 with `-gtmr_enable=false`).
- `ghdl -a --std=93c` on `scrubber_ip.vhd`, `scrubber_wrapper.vhd`,
  `fault_Injection_axi_interface.vhd`: the same error lines as the base versions (8 / 6 / 54, all
  inherited: `std_logic_unsigned` overloads, the unisim stub lacks FRAME_ECCE2 / BUFGCE / ICAPE2,
  sub-units not analysable in that mode) - nothing new. In `--std=08 -frelaxed` (the bench's
  mode) the AXI interface analyses clean and the wrapper's only errors are the three missing
  unisim components; the wrapper has no bench, so its new wiring is checked by analysis only.
- `sim/alg_regress/run.sh` (JOBS=1): `SUMMARY: 48 passed, 0 failed, 4 known limitation (XFAIL), 1 skipped  (RTL = working tree)`;
  per-write audit `129 frame writes audited ...; 6 made a frame worse (i3:1, k2:1, k4:1, k5:1, j2:2); outside the documented exceptions ...: 0`
  - the same line as `sim/alg_regress/results/after_fix.txt`. (`alg_tb` runs the core with
  `wd_timeout_cycles => 20000`, i.e. the new limits are 200 us / 800 us / 1.6 ms there and the
  escalation is live; no case changed.)
- One bench edit was made after the section-10 control and `wd_inj_*`/`wd_no_revoke` variant runs
  (it is part of 4b31a66; `wd_inj_nohold` was re-run after it): in section 10 (b) the "fired during a legitimate
  session" assertion now comes before the "scan parked" one (with the hold-off removed the fire
  revokes the request, and the stimulus check used to speak first). The full runs above were made
  with that order.

## 12. Rev. 1.20 - the 0x40169C blind spot (campaign/2026-11-27_followup step 4, campaign/2026-11-27_rev120)

Silicon (r119d_test, canary ON): scan hung with the par-calc channel holding the port; the fabric canary's
injector request (t = 0.2-0.4 s) held scan and ep; at ~16.8 s the arbiter handed the port over and the torn-down
pass ended with a parity_calc_done edge = PROGRESS, which cleared abs -> first fire at 38.3 s. After every
reset ~1.3 sweeps, then the same hang; the sweep cleared the consecutive-fire count -> no escalation ever.

Review of the proposed patch (wd_abs_sweep_fix.patch), as applied with changes:
1. abs cleared by `scan_wrap` only - taken as proposed (scan and ep keep `prog`).
2. forgiveness after `wd_recover_sweeps_c` = 15 sweeps in triplicated voted state (`wd_swc_x`) - taken, with a
   fix: in the patch the "swc >= 15 -> consec := 0" assignment came AFTER the fire increment in the same cycle,
   so the first fire after a long healthy run left the count at 0 (escalation one fire late). Here the
   forgiveness is evaluated first and the fire compares/increments the forgiven value.
3. injector hold-off bound (the patch's optional item) - implemented as a fourth per-replica timer `inj`: one
   timeout (2.68 s) of continuous request/grant with no completed sweep = fire. Cleared by the request/grant
   going low or by a sweep, NOT by a pass-done edge. Not the 100 ms grant age suggested: JTAG `inject` holds the
   request ~70 ms (more under load) and a fire revokes the request, so 100 ms would make campaign injections
   fail under host load. A stuck-high wd_inj input with a healthy scan does not fire (sweeps clear inj).
   Expected on 0x40169C with the canary on: fire ~2.7-3.1 s after the stall (was 38.3 s), wd_unrecoverable at
   the 4th expiry (~11-13 s) instead of never.
4. bench: the sim_wd_near abs preload moved 3 -> 5 margins (600 us -> 1 ms): abs now needs a completed sweep,
   and section 10 (b) holds the injector 450 us before releasing; 150 us was not enough for a bench sweep plus
   the correction of the double-bit planted during the session.
Changed behaviour to expect on silicon: `r118_hold.tcl` A (stuck request) now fires at ~2.7 s, not ~21.5 s;
stalls that the reset clears but that recur within 15 sweeps (~50 ms) now escalate after 3 fires.
Bench: core_tb section 16 (a) hand-off edge, (b) inj bound, (c) one sweep per reset -> escalation; sections
12 (f) / 13 (h) wait 15 sweeps for the forgiveness. evidence.sh r120_abs_prog / r120_no_inj_bound /
r120_first_sweep each FAIL section 16 (results in campaign/2026-11-27_rev120/README.md).

## 13. Rev. 1.20b - canary request refused behind a held grant (campaign/2026-11-28_r120_fl step 5 (b), campaign/2026-11-28_rev120b)
Silicon (r120_test, 0x401820 w82 b9, canary ON, S5_04): par-calc holds the ICAP grant, pass frozen; the canary's
request is never granted, times out every 20 ms (canary_op_timeout), drops ~10 us (BACKOFF_C) and comes back.
Rev. 1.20 `inj` was cleared when the request dropped (continuous only), scan and ep were CLEARED by any request:
first fire only at abs (21.3 s), no escalation in 60 s. Canary OFF was fine (2.6 s, unrec ~36 s).
Change (scrubber_ip `wd_rep_g`, per replica, TMR / boot arming untouched):
1. `inj` ACCUMULATES request/grant time; cleared only by a completed sweep (scan_wrap) and the common clears
   (soft reset, pause, freeze, disarm, unrec) - not when the request drops.
2. scan and ep are PAUSED (not cleared) while the injector holds the GRANT (`wd_inj_g`); a pending, ungranted
   request neither clears nor pauses them. Deviation from the suggestion "pause while wd_inj = 1": pausing on
   the request too gives first fire = (stall -> next canary request, up to 1 s) + 2.68 s = up to 3.7 s, above
   the 3.5 s board criterion; a request alone cannot stop a healthy scan for longer than one group hand-off, so
   that time is the scan's own stall. With grant-only pausing the S5_04 stall fires at 2.68 s from the stall.
   ep keeps its pending base terminal count while paused (otherwise a pause in the cycle after btc would let
   ep_cnt run through its width).
No false fire: inj sees at most one JTAG inject (~70 ms) or one canary op (< 1 ms after grant) between two
completed sweeps (3.4 ms); scan/ep resume with the microseconds they had and are cleared by the next
pass-done edge. Bench: core_tb section 18 (a) S5_04 with the real scrubber_canary + new sim-only
`sim_hang_grant`, (b) granted injector with a dropping request, (c) healthy scan + canary + sessions with
more injector time than the bound; scaled mode `-gWD_TIMEOUT_G=2684355` (2**28/100: bench canary op timeout
200 us = silicon 20 ms). evidence.sh r120b_r120 / r120b_inj_cont / r120b_scan_clear / r120b_pause_req /
r120b_inj_nosweep each FAIL section 18.
