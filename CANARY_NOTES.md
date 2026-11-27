# CANARY_NOTES.md - in-fabric canary (Rev. 1.19, branch feature/canary)

Worktree `/home/jvra/Unipi/fpgaMaster-canary`, base `integ/rev1.17` a1442b7 (Rev. 1.18).
Simulation only. Nothing here has been on the board; section 9 is the silicon plan.

## 1. Why

Rev. 1.18 on silicon (campaign/2026-11-25_rev118): the watchdog recovers or flags stalls and the
wrapper has two supervisor pins, HEARTBEAT and SELF_FAULT. One fatal class is invisible to both: the
scrubber is BLIND (0x40131C w60 b15: configuration port dead, scan FSM cycling, heartbeat toggling;
and the "BLIND with skip_active" rows of T5). 5 of 8 fatals shown by the pins, the 3 misses all
blind. The host supervisor catches blindness with a canary. This moves that check into the fabric
and ORs its verdict onto SELF_FAULT.

## 2. Design as built

New module `rtl/modules/canary/scrubber_canary.vhd`, instantiated inside the AXI slave
(`fault_Injection_axi_interface.vhd`) next to the injector core, on the free-running clock.
One cycle, once per `canary_period`:

| step | what | independent of the scrubber by |
|---|---|---|
| pre-check | READ-ONLY read of the target frame through the injector (new `read_only` port of `fault_Injection.vhd`: the read without the write-back) | FRAME_ECC must attribute the read to the target FAR and flag nothing. Otherwise NOTHING is written (port dead / frame not clean -> a miss) |
| plant | read-modify-write of one bit, chained under the SAME arbiter grant as the pre-check (nothing can come between) | - |
| window | wait; watch the FRAME_ECC outputs for the target frame: flagged with the canary's own single-bit syndrome = detected, read clean again = corrected; bounded by `canary_timeout` | the canary taps the FRAME_ECCE2 outputs itself (with `scrubber_ip.attr_r`, the shared frame attribution), not the handler's flags |
| verify | READ-ONLY readback: canary bit back AND word equal to the pre-plant word AND frame flagged clean | the scrubber's "done" is never used |
| restore | bit still there (time-out, or commanded off): the canary flips it back itself (RMW) and confirms with one more read | only if the read is credible: attributed to the target and flagged |

Verdicts (status page 0 [15:12]): 1 PASS; misses 2 TIMEOUT (restored by the canary), 3 NOT
DETECTED (bit absent, never seen flagged: plant lost / scan blind), 4 PRE-CHECK DIRTY, 5 PRE-CHECK
UNREADABLE, 6 STUCK (cannot verify / restore), 11 LATE; not counted: 7 FOREIGN (another upset
shared the frame), 8 ABORTED (commanded off in the window), 9 SKIPPED (injector not available),
10 RESOLVED (a bit left by a reset taken out).
`canary_max_miss` consecutive misses -> sticky `canary_fail` -> wrapper `SELF_FAULT <= self_fault or
wd_unrecoverable or canary_fail`. Cleared by the raw reset or CTRL b14 (re-arms: miss count zero,
dead-man from zero).

Preconditions for a NEW cycle (`go`): enabled, target valid (FAR guard), golden parity
initialised, no HOLD / TEST_FREEZE / SCAN_PAUSE / clock freeze, no self_fault / wd_unrecoverable
latched, no skip in force for the target's (half, column), no relearn pulse; and per injector
operation: AXI path idle (request, start, readback select all 0, core not busy) and handler idle
(`sh_busy` = 0), checked again after the grant.

Deviations from the brief, and improvements (each because of a flaw found on the way):

1. **Read-only pre-check and verify** (new injector op). The injector core always wrote back what it
   read. On the 0x40131C signature the read is garbage: a mask-0 "readback" would have WRITTEN
   garbage into the frame. The canary never writes on a read it cannot trust.
2. **PASS needs the bit to have been SEEN flagged.** "Readback equals pre-plant" alone passes
   trivially when the plant write was dropped (bench b2). A frame scanned CLEAN while the bit is
   planted ends the window at once (blind scan found within one sweep, not after the time-out).
3. **The canary's own reads are hidden from the handler** (`quiet` -> `hold_correction`, only while
   the canary holds the grant with the handler idle). Without it the verify read itself reveals
   the bit and the scrubber "corrects" it from the canary's read: a scan-blind scrubber would
   pass (bench b3 with -gCAN_DEFEAT_G=4 shows it).
4. **Golden re-learn is closed by "resolve, then learn again"**, not by gating the init: `planted`,
   the active target and the pre-plant word have NO reset; after a raw reset (or a run-time golden
   re-init) the canary first takes its bit out, then - if a parity was learned meanwhile
   (`taint`) - pulses `scrubber_ip.canary_relearn` (core reset WITHOUT `preserve_init`). Gating
   the init would have meant holding the parity calculator in reset, where it REQUESTS the port.
5. **Busy / CTRL b2 bug avoided**: the AXI slave drops every register write while `Busy` = 1 and
   clears CTRL b2 on it. With a second user of the core that would have lost host writes at
   random. `Busy` (STATUS b1) is now the core's busy on behalf of the AXI path only.
6. **Target parity** (1.19b; 1.19 had a 38-bit shadow copy): a flipped bit of the target register
   must not turn the canary into a periodic injector elsewhere: parity wrong -> target invalid ->
   no plant -> dead-man.
7. No rotation in RTL (see 7); no timing in "sweeps" (cycles are simpler and the generic is
   explicit).

Injector sharing: `inj_request <= axi_request or can_req` (registered), start / FAR / word / mask /
read_only / readback address muxed by `own`. The canary claims the core only when the AXI path is
idle; an AXI request or start arriving before the canary's operation has started makes it back off
(1024 cycles) and retry; once started an operation completes (one frame read [+ write]: ~5 us on
silicon, never abandoned half-way). CTRL b13 (host reading the frame buffer) also blocks it.

## 3. AXI map (all existing bits unchanged)

CTRL 0x0C: b0..b14 as Rev. 1.18 (verified in the source: b0 ready, b1 request, b2 start, b3 desync,
b4 capture ack, b5 pause, b6 hold, b7 test freeze, b10:8 debug select, b11 clock freeze, b12
live word, b13 frame-buffer readback, b14 self-fault ack). New:

| bit | meaning |
|---|---|
| CTRL b15 | canary enable. Reset value = generic `CANARY_ENABLE_G` (and 0 if `CANARY_PERIOD_G` = 0). Readable in CTRL and on page 0 b0 |
| CTRL b16 | rising edge: target := FAR register 0x00 [25:0], WORD register 0x04 [6:0] = word, [12:8] = bit |
| CTRL b17 | 0x1C shows a canary page; sub-page in CTRL[9:8] (the existing select bits) |
| CTRL b14 | (existing ack) also clears `canary_fail`, the miss count and the dead-man: re-arms |

0x1C with CTRL b17 = 1:

| CTRL[9:8] | bits |
|---|---|
| 0 status | [0] enabled, [1] canary present, [2] target valid (FAR guard, word /= 50, parity right), [3] bit planted / unresolved, [4] canary_fail, [5] cause: misses, [6] cause: dead-man, [7] cycle running, [11:8] consecutive misses, [15:12] last verdict, [31:16] passes (mod 65536) |
| 1 target | [25:0] FAR, [26] parity tainted (relearn pending); last cycle: [27] detected, [28] foreign syndrome, [29] timed out, [30] restored by the canary, [31] aborted |
| 2 | [6:0] word, [12:8] bit, [29:13] plant-to-seen-clean latency of the last window in us (saturating; live while a window is open; 1.19b) |
| 3 counters | [15:0] raw error events of the canary's own frame (mod 65536), [23:16] misses total (saturating), [27:24] cycles not counted (saturating), [31:28] pre-emptions by the AXI path (saturating) |

CAPFLAGS 0x14 and STATUS 0x10 are full and unchanged: b3 stays "hit storm", b14 "wd_unrecoverable";
`canary_fail` is on the pin and on page 0 b4. Capture latch (0x14/0x18/0x1C sel 0): an event of
the canary's own frame while its bit is planted is NOT captured (`capture_mask`).

## 4. Generics and defaults (core clock 100 MHz: `us_pre` 0..99 in the AXI slave)

| wrapper generic | default | |
|---|---|---|
| CANARY_PERIOD_G | 100 000 000 (1 s) | cycle start to cycle start; 0 = canary absent (injector wired as before, no logic) |
| CANARY_TIMEOUT_G | 10 000 000 (100 ms, 30 sweeps of 3.3 ms) | plant -> seen corrected |
| CANARY_MAX_MISS_G | 2 | consecutive misses -> canary_fail |
| CANARY_DEAD_G | 800 000 000 (8 s) | no verdict for this long while enabled and not commanded off -> canary_fail |
| CANARY_ENABLE_G | false | reset value of CTRL b15 |
| CANARY_FAR_G / _WORD_G / _BIT_G | 0 / 0 / 0 (FAR 0 is refused by the guard) | reset value of the target register |
| (AXI slave) CANARY_OP_TMO_G | 2 000 000 (20 ms) | one injector operation, request to done |
| (scrubber_canary, 1.19b) tick_us / dead_tick / clk_per_us | 1000 / 100 000 / 100 | the timers above are specified in clock cycles but COUNTED in ticks: period, time-out and operation time-out in a shared tick of tick_us us_tick pulses (1 ms), the dead-man in its own prescaler of dead_tick cycles (1 ms). A wait lasts >= its generic and < generic + 1 tick; the period is exact. Not wrapper generics (core_tb uses 2 us / 1000 cycles) |

Time-out reasoning: the bit is read within one sweep (3.3 ms); an episode in flight elsewhere, a
16-frame burst (ms each) or three no-effect episodes before a skip are all tens of ms at most; a
skip of the canary's own column (5.4 s) stops new plants, it does not stretch a window.

**Blind-detection time** = max_miss x period + timeout = **2.1 s worst case with the defaults**
(fault just after a plant was detected: next cycle misses at <= period + timeout, the one after at
<= 2 x period + timeout). Port-dead and scan-blind cases miss within microseconds resp. one sweep
of the plant, so typically 1.0 .. 2.0 s. Dead-man class (canary cannot run: skip stuck on its
column, invalid / corrupted target, injector never available): 8 s.

## 5. Hazards and how each is closed (bench: sim/core_tb section 14, evidence in 8)

| hazard | mechanism | bench |
|---|---|---|
| canary bit learned as golden (D6: learned upset is never corrected again) | `planted` + active target + pre-plant word survive reset; resolved before anything else; a parity learned meanwhile is discarded (`canary_relearn`); watchdog soft reset keeps golden (preserve_init) and needs nothing | d1 raw reset, d2 soft reset, d6 run-time re-init |
| HOLD / TEST_FREEZE / PAUSE / disable / fault latched while planted | window aborted, bit restored by the canary at once, cycle not counted; no plant while commanded off | d3, d4, d5 |
| real upset in the same frame / word | syndrome at detection is not the canary's own -> cycle not counted; the 2-D code corrects both; per-write audit | e1, e2 |
| real upset already in the frame | pre-check: nothing planted | e6 |
| real upset same subgroup / other column / during the canary's episode | nothing special needed; corrected exactly | e3, e4, e5 |
| canary reads feeding the handler | `quiet` (see 2.3); operations only with the handler idle | b3, g |
| hit-storm (64 writing episodes without a clean pass) | 1 episode per cycle, ~300 clean sweeps between cycles on silicon (3 in the bench) | g: 100 cycles > limit 64, no self-fault; log shows "clean pass after 1 writing episode(s)" |
| mark-and-skip no-progress, veto, re-count, frame-buffer abort | each canary episode changes the frame | g: guard word unchanged, no skip |
| watchdog | a canary operation holds the port for microseconds (bound 21.5 s); a request standing at a watchdog fire is revoked by Rev. 1.18 and the canary's operation time-out drops it | g (0 fires), d2 |
| statistics | passes, misses, raw events of the canary frame counted apart (page 0 / 3); capture latch gated | see 6 |
| dead canary = silent canary | dead-man: three independent counters cleared only by a CHANGE of the FSM's verdict toggle, three fail flags, 2-of-3 voter, each replica re-samples the vote (DONT_TOUCH, as the watchdog replicas of Rev. 1.18) | c2, h |
| corrupted target register | even parity over FAR / word / bit (1.19b; was a shadow copy) -> invalid -> dead-man | (analysis; path = h) |
| AXI injector and canary on one core | AXI priority, back-off, `Busy` per owner | f1, f2, f3 |

## 6. What the harness must do (vivado/lib.tcl, this worktree)

* `canary on | off | status ?key? | target FAR WORD BIT | raw | fail`, `canary_status` (dict),
  `canpage n`. `canary target` checks the readback of the target and the guard verdict (and so
  that the bitstream has a canary at all).
* Default `::VL(canary_hw) 0`: `vl_pre` switches the canary off and waits until its bit is out,
  `vl_close` switches it back on if it was on. Record injections are never disturbed.
* `::VL(canary_hw) 1`: canary stays on through trials. Then `raw_now` also counts the canary's own
  frame: subtract the difference of `[canary raw]` over the same interval. The capture latch needs
  no change (gated). A trial target must not be the canary's frame.
* `readframe` / `readwords` always suspend it (shared frame buffer). `board_up` restores target
  and enable afterwards (the register holds the build default after configuration).
* `vivado/canary_pick.py --build builds/<name>` -> 4 candidates in different columns with
  evidence, from that build's .ebd (+101-word offset, checked) / .msk / .ll.
  On r118_test: 0x401B01 w48 b15, 0x000C81 w51 b15, 0x000D01 w51 b15, 0x401B81 w48 b15 (44 columns
  have a candidate). The host canary 0x401A84 w20 b3 also qualifies (`--check`).

## 7. What the canary does NOT cover

1. **A fault in the canary or in the injector path with the correction path intact** raises a
   false alarm (pre-check unreadable, stuck, dead-man). Fail-safe, but it is an alarm about the
   monitor, not the scrubber; page 0 [15:12] and [6:5] tell which.
2. **One frame of one column.** A pass proves: the port reads and writes, the FAR addressing of
   that frame, FRAME_ECC on it, the scan visiting it, the handler, the single-frame correction
   (which in this design merges the golden parity of that subgroup - D6 - so one golden word and
   one calculated-parity word are exercised) and the write-back. It does NOT prove: any other
   column or golden entry, multi-frame subgroups, the even-multiplicity (parity-located) path,
   the masked-frame filter, the row-end handling, or that a skip / mask stuck on ANOTHER column is
   absent. The T5 "BLIND with skip_active" rows were blind for the host canary in a different
   column, so the expectation is that they are blind here too - to be measured (plan step 5),
   not assumed.
3. **Rotation is not in the RTL.** The target is one register. Rotation over 2-4 targets
   (both halves; `canary_pick.py` prints four) can be done by the PS / host with `canary target`
   (takes effect at the next cycle, never inside one - bench i). A target that needs the parity
   path (two bits in one frame) would need a second bit in the mask and the double-bit syndrome
   as the expected one: specified here, not built (cost: ~40 FF, one more compare; risk: during
   the window the subgroup has a double error, so a real upset there is at the code's limit).
4. **SELF_FAULT itself stuck low** (the OR, the pin, the PS input). HEARTBEAT is separate; a
   supervisor that wants this covered has to toggle-test the pin (ack + a forced fail), which
   does not exist. Only the fail flag and the dead-man are triplicated; the FSM, the miss counter
   and the target are single (an upset there: false alarm, a late alarm bounded by the dead-man,
   or - target - an invalid target caught by the parity check).
5. **Stale reads on every channel** (the injector reads stale data too): the canary cannot see
   its bit to take it out. It is flagged (NOT DETECTED x 2) and one non-essential bit stays
   flipped until the device is reconfigured or the scrubber sees again.
6. **A raw reset during the plant's write** can leave a partly written frame - the injector's
   own, older hazard; the canary adds one such write per second (~1 us of each second).
7. **While its bit is planted** (one sweep + one correction, ~0.5 % of the time) a real upset in
   the same frame is a double error for the 2-D code (corrected in the bench, e1/e2) and the
   subgroup's margin is one bit smaller.
8. **Not running**: under HOLD / TEST_FREEZE / PAUSE / clock freeze (commanded: the dead-man is
   held too), with self_fault / wd_unrecoverable already latched, and while the host holds the
   injector (dead-man after 8 s: a host that parks the injector must switch the canary off).
9. The capture-latch gate assumes the target is neither the first nor the last minor of its
   column (`canary_pick.py` criterion 6); elsewhere the event may be captured like any other.
10. The AXI-slave wiring is simulated on the real slave (sim/axi_tb, 8) but with an ICAP
    responder, not the ICAP controller / FRAME_ECC; a target-register upset (parity) is analysed,
    not simulated. First light must still check the map (plan 1, 3).
11. Timer resolution (1.19b): period / time-out / operation time-out count a shared 1 ms tick,
    the dead-man its own 1 ms prescaler; every wait is >= its generic and at most one tick longer.
    A stopped FSM tick or us_tick is caught by the dead-man; a stopped dead-man prescaler is
    latent (needs a second fault to matter).

## 8. Evidence (simulation only; Rev. 1.19b RTL = commit f3e25e1; logs in sim/core_tb/canlogs/)

Regression (canary in the inject path: request and HOLD one register later; canary disabled in
sections 1-13, enabled only inside section 14):

| run | result | log |
|---|---|---|
| core_tb S2G64 geom0, Rev. 1.19 as committed (7866500, before the size cut) | ALL CHECKS PASSED, 334 write-backs, 0 worse | j_full_S2G64_pre.log (+ .full.log) |
| core_tb S2G64 geom0, 1.19b (`./build.sh`) | ALL CHECKS PASSED, 335 write-backs, 0 worse, XPASS 0 | full_S2G64_geom0_119b.log (+ .full.log) |
| run_matrix S2G64 geom1 | 2 64 PASS geom 1 AUDIT: 340 write-backs; 0 made a frame worse (0 of them in 0 XFAIL che | matrix_S2G64_geom1.txt, core_tb_S2_G64_geom1.log |
| run_matrix S4G64 geom0 | 4 64 PASS geom 0 AUDIT: 341 write-backs; 0 made a frame worse (0 of them in 0 XFAIL che | matrix_S4G64_geom0.txt, core_tb_S4_G64_geom0.log |
| run_matrix S4G64 geom1 | 4 64 PASS geom 1 AUDIT: 348 write-backs; 0 made a frame worse (0 of them in 0 XFAIL che | matrix_S4G64_geom1.txt, core_tb_S4_G64_geom1.log |
| sim/alg_regress `REF=HEAD` | SUMMARY: 48 passed, 0 failed, 4 known limitation (XFAIL), 1 skipped  (RTL = HEAD) | alg_regress.log |
| sim/axi_tb (new) | ALL CHECKS PASSED, 65 331 checks | axi_tb.log (+ .full.log) |

No check in sections 1-13 was changed or loosened. Timing-sensitive differences with the canary
disabled, measured in sim/axi_tb against the Rev. 1.18 slave itself: a host injection's first
ICAP start is ONE clock later (10 ns: the registered injector multiplexer), HOLD_CORR one clock
later (registered); every register read is identical. Section 1-13 checks are all ms-scale.

Defeats (section 14 with ONE mechanism removed, `-gCAN_DEFEAT_G`; `can_defeat.sh`; each must FAIL)
and the matching PASS line of the full run (full_S2G64_geom0_119b.full.log):

| defeat | mechanism removed | FAIL line (log canlogs/def_<d>_sub<s>.log) | PASS line on 1.19b |
|---|---|---|---|
| 1 | relearn after a reset in the window (taint) | (d1) after the reset (a parity learned with the bit in makes every later cycle miss): 0 of 3 canary passes ... canary_fail='1' | (d1) raw reset in the window: bit taken out by the canary (planted survives the reset), parity learned again, 3 passes after it |
| 2 | `planted` / target survive the raw reset | (d1) the canary bit was left in the device across a raw reset - the golden parity learns it: device not clean | same (d1) |
| 4 | own reads hidden from the handler (quiet) | (b3) the canary's bit was not taken out by the canary alone: ... guard word changed: true (the handler acted on the canary's own reads) | (b3) ... each planted bit restored by the canary itself, the scrubber wrote nothing, guard counters unchanged |
| 8 | abort + restore when commanded off in the window | (d3) under HOLD: canary restores 1, plants 0, passes 1, last verdict 2 (bit left in under HOLD until the time-out) | (d3) HOLD in the window: bit taken out by the canary at once, no plant and no miss while held |
| 16 | dead-man | (h) an enabled canary that reaches no verdict raised nothing in 4 ms - a dead canary is silent; also (c2/h) a canary that cannot run (its column skipped) raised nothing in 4 ms | (h) no verdict for 2.406 ms (dead-man 2.4 ms): canary_fail, cause = dead-man; (c2/h) dead-man 2.404 ms |
| 32 | restore by the canary | (c1) passes 0, last verdict 6, consecutive misses 2, canary_fail='1', planted='1', dirty frames 1 (bit left flipped) | (c1) 2 misses, each bit taken out by the canary, device clean |
| 64 | AXI priority / back-off | (f3) the AXI path never won the injector from the canary (0 pre-emptions in 12 phases) | (f3) 12 AXI injections timed onto the canary's claim: every one landed and was corrected, the canary backed off 4 time(s) |
| 128 | pre-check (credible read before any write) | (b1) the canary wrote through a port it could not read; also (e) audit: injector-channel write is not a clean canary plant (frame idx 20 word 33 bit 7, wrong bits before 1) | (b1) verdict 5 (pre-check unreadable); nothing written; (e6) nothing planted (verdict 4) |

Every defeat fails a check; no check needed strengthening. Correction to 2.3 above: with defeat 4
the b3 scrubber still raises canary_fail (the stale-read model makes the handler's write-back a
no-op), the check that discriminates is "guard counters unchanged / bit taken out by the canary
alone" - the handler acting on the canary's reads is what is shown.

Stale passes: all of section 14 (a, b1-b3, c1, c2/h, d1-d6, e1-e6, f1-f3, g, h, i) is in the full
runs above, on the final RTL (registered relearn, e3/e5 subgroup frame 24 for S=4); S2G64 PASS
lines are quoted in the table; S4G64 in core_tb_S4_G64_geom*.log.

AXI wiring (sim/axi_tb/canary_axi_tb.vhd, real `Fault_Injection_v1_0_S00_AXI`, three copies in
lock-step: Rev. 1.18 from a1442b7 / canary present / canary absent; ICAP responder per copy;
FRAME_ECC silent so every pre-check is unreadable):
* A (canary disabled): all 8 registers after reset, a lib.tcl-protocol injection (one write, at
  the host FAR), 0x1C with every CTRL[10:8] select with and without b12, SCAN_PAUSE / HOLD_CORR /
  TEST_FREEZE / FREEZE_CLK / SELF_FAULT_ACK: identical to Rev. 1.18 (125 checks).
* B: page 0 after reset (present 1, enabled 0, target 0 invalid), canary absent reads 0; target
  loaded only on the RISING edge of b16 (b16 held: one load; FAR changed without b16: no load);
  page 1 FAR, page 2 word/bit; dynamic column 20 and ECC word 50 refused (valid 0).
* C: b15 enable on page 0; 2 misses (verdict 5) -> CANARY_FAIL 1.0-3.1 ms after enable; page 0
  fail / cause-misses / misses >= 2; the canary never wrote (only read-only operations); b14 clears
  CANARY_FAIL, causes and the miss count; disabled: no operation in 3 ms. Throughout C, ~21 000
  host write + read-back pairs (MASK) and STATUS reads: identical to Rev. 1.18 (no write lost).
* D: invalid target + enable: no operation, CANARY_FAIL by the dead-man in [3, 4.1) ms (cause
  dead-man, not misses); b14 clears.
* E: 16 host injections started 0..135 cycles after the canary claimed the core (half of them
  request + start back to back): exactly one write each, at the host FAR, in all three copies; no
  register difference; STATUS identical except Busy in 8 reads (see 8.1); host write at most
  350 ns later than in Rev. 1.18 (= the rest of one canary read operation in this bench).
* Not simulated: an upset of the target register (parity -> invalid). GHDL 6 cannot `force`
  through an external name; analysed only.

VHDL-93 (`sim/axi_tb/std93.sh`, ghdl --std=93 -fsynopsys -fexplicit, this tree vs a1442b7):
scrubber_canary.vhd, fault_Injection.vhd, fault_Injection_axi_interface.vhd clean. scrubber_ip.vhd
6 and scrubber_wrapper.vhd 5 error lines, both identical to Rev. 1.18 (inherited: `mark_debug`
attribute specs on ports outside the entity, rejected by --std=93 in icap_controller,
parity_calculator, syndrome_handler, algorithm_* and scrubber_ip itself; the wrapper's 4: no
declaration of FRAME_ECCE2, BUFGCE, ICAPE2 in the unisim stub, and scrubber_ip not found as a
consequence). `ghdl --synth --std=93` of scrubber_canary (`sim/axi_tb/can_synth.sh`, production
generics): no latch, 316 flip-flops (unoptimised netlist; 475 at 7866500).

### 8.1 Scrutiny

(a) **Busy.** The AXI slave drops a register write while `Busy` = 1 and clears CTRL b2 on it.
`Busy` = core busy AND NOT canary-owned, a subset of the Rev. 1.18 condition (core busy): no
write is dropped that Rev. 1.18 accepted; writes during canary operations are accepted (axi_tb C:
every MASK write read back equal to Rev. 1.18). The price: during a canary operation STATUS b1
reads 0 while the core is busy for the canary, and a host start that arrives then waits (b2 stays
set, not cleared) until the canary's operation chain ends, then runs once (axi_tb E: 8 STATUS
reads with Busy 0 where Rev. 1.18 had 1; one write each). lib.tcl `inject` never meets this: it
sets request, waits 20 ms, starts, waits 30 ms; the canary claims the core only with request,
start and b13 all 0 (`axi_want_r`), and an operation chain in flight at the request ends within
microseconds, so at the start the core is free (added latency 1 clock). Worst case for a host
that does not wait: one canary chain = pre-check + plant (2 frame operations) or verify + restore
+ confirm (3), ~5 us per operation on silicon (35 cycles in the bench). No loss or duplicate:
Start stays 1 until the AXI-owned Busy rises, the core takes a start only in state 0, and the
canary releases the core only with the core idle; core_tb f1-f3 + axi_tb E. A host that polls
Busy right after a back-to-back start could read 0 before its operation began - a protocol that
waits >= 1 ms (all of lib.tcl) cannot.

(b) **Canary reads hidden from the handler (`quiet` -> hold_correction).** `quiet` is 1 only
while the canary holds the injector grant, set after the grant has been stable 4 cycles with the
handler idle (`sh_busy` re-checked), cleared when it lets go: one chain of 2 or 3 one-frame
injector operations (~10-15 us on silicon). While the injector holds the ICAP the scan reads
nothing, so the only FRAME_ECC events withheld are the canary's own reads of its own frame. A
real upset is therefore delayed, not lost: elsewhere it is flagged at its frame's next scan after
the port is released (delay <= the quiet window); in the canary's frame it is seen by the
pre-check (verdict 4, nothing planted, corrected by the next sweep: e6) or by the window /
verify (foreign syndrome, not counted, both bits corrected exactly: e1, e2; same subgroup e3, e5;
other column e4). An episode already running when `quiet` rises keeps running (hold only filters
new flags). Upper bound in a fault: S_BUSY has no time-out (an operation is never abandoned
half-way), so a hung injector operation keeps `quiet` up as long as it holds the port - the scan
is stopped by the same port, and the Rev. 1.18 watchdog bounds that (revokes the injector
request, 21.5 s absolute). Side effect found: hold_correction also clears the handler's
mark-and-skip no-progress streak (`fail_cnt`, scrubber_ip line ~1236); a `quiet` window between
two no-effect episodes restarts the 3-episode streak, i.e. a skip can come at most one streak
(tens of ms) later per canary cycle. Harmless, not changed (g: no skip, 100 cycles).

(c) **Size.** See 10.

## 9. Silicon test plan (nothing below has been run)

0. Build r119_test / r119_prod from this branch (add `rtl/modules/canary/scrubber_canary.vhd` to
   the project; `update_module_reference` for the new wrapper generics). Record WNS (r118_test had
   +0.17 ns) and the utilisation delta against section 10.
1. Canary DISABLED (reset state): list A regression 172/172, counters 0, 0 fires - the injector
   multiplexer, `Busy` per owner and the registered request change nothing for the host.
   `canary status`: present 1, enabled 0, valid 0.
2. `canary_pick.py --build builds/r119_test_*`; each of the 4 candidates 20x through the AXI
   injector with the scrubber running: corrected every time, counters 0, JTAG readback clean,
   design alive. Only then is a candidate a target.
3. `canary target ...; canary on`. Expect passes +1/s, misses 0, latency <= ~5 ms, HEARTBEAT
   unchanged, SELF_FAULT 0. 10 min: >= 600 passes, veto / re-count / skip 0, 0 fires, raw-counter
   difference = `canary raw` difference, whole-device readback 0 differing bits.
4. Blind probe 0x40131C w60 b15 with the canary on: SELF_FAULT within 2.1 s (time it on the
   pin), verdict 5; control with the canary off: nothing in 30 s (as T6_02). Then the 10 BLIND
   rows of T4_03.
5. T5 again, same list, n = 101 essential + sham + ctrl, fabric canary on, host canary kept as
   the reference: fatals shown by the pins (was 5/8; the 3 BLIND + skip rows are the question),
   alarm latency, false alarms in the 24 sham / ctrl trials (want 0).
6. Hazards on silicon: 100 raw resets at random phase with the canary on (after each: init,
   passes resume, readback clean, no skip); HOLD / TEST_FREEZE / clock-freeze toggling; list A
   with `::VL(canary_hw) 1` (172/172, 0 VOID, raw - canary raw = expected).
7. Acknowledge re-arms; dead-man (enable with an invalid target: flag at 8 s); target changed at
   run time between the 4 candidates.

## 10. Resources and timing (ESTIMATE - no Vivado run in this worktree)

* `sim/axi_tb/can_synth.sh` (`ghdl --synth --std=93`, production generics): no latch; **316
  flip-flops** in the unoptimised netlist of scrubber_canary (Rev. 1.19 at 7866500: 475, same
  method). Largest now: pre_word 32, act_far 26 (+ act_word 7, act_bit 5, exp_w 7), lat 17, the
  dead-man's prescaler 17, passes 16, raw events 16, dead-man counters 3 x 13 (+ 3 x 3 flags),
  scnt 11 (back-off 1024 cycles), FSM tick prescaler 10, period 10, time-out 7, op time-out 5,
  statistics 16, the rest flags / FSM.
* Cut in 1.19b (each re-run in the full core_tb and sim/axi_tb): period / time-out / op time-out
  27 + 24 + 21 -> 10 + 7 + 5 bits plus one 10-bit tick prescaler; dead-man 3 x 30 -> 3 x 13 plus
  ONE 17-bit prescaler (its own, not the FSM tick: kept independent so a stopped FSM tick is still
  caught); latency copy 19 removed, latency 19 -> 17 bits; mask register 32 -> decoded from
  act_bit (one LUT level in front of the core's own Fault_Word register, from registers);
  readback copy 32 -> 3 registered compares; syndrome 13 -> 7; AXI slave target shadow 38 -> 1
  parity bit. AXI slave additions now: target 38 + parity 1 + page register 32 + ~6 control
  = ~77 (was ~114). **Total ~395 FF (was ~590); LUT estimate ~450-550 (was 650-800).**
* The ~300 FF target is NOT reached. What remains is state the function needs: the active target
  and pre-plant word (77 with the syndrome, must survive a reset), the AXI target register (38), the page register
  (32, kept: it keeps the 0x1C read path at one extra mux level), the dead-man (56, triplicated),
  timers (43), statistics the harness uses (raw events for `::VL(canary_hw) 1`, passes, misses,
  pre-emptions: 52). Further cheap options, not taken: statistics to 8 bits (-30, breaks the
  harness's interval arithmetic for long polls), page register removed (-32, one more mux level on
  the AXI read path), back-off in ticks (-5, changes the f3 timing), dead-man single counter with
  triplicated flag only (-26, one upset in the counter = false alarm or late alarm).
* Timing, by construction (slack on r118_test +0.17 ns; r118e builds +0.30 / +0.45): every input
  from the scrubber core is registered before use (`sh_busy`, init, skip compare, `attr_frame`
  compare, FRAME_ECC tap); the readback compares are registered (32-bit equality / one-hot XOR
  compare from the core's rb_data register and pre_word); the counters are <= 17 bits and every
  terminal compare is `>=` against a constant; `hold_out`, `relearn`, the injector request and
  start are registers. New combinational logic on existing paths: one 2:1 mux in front of the
  injector core's FAR / word input registers and a 5-to-32 decode + mux in front of its mask
  register (from registers); one 2:1 mux level and one select term in the 0x1C read path; one AND
  on the capture-latch enable; `core_reset` a third OR input and `preserve_init` an AND (both
  from registers); the target-valid register gets a 38-input parity (2 LUT levels) beside the
  FAR guard. In a production build `hold_correction` is `quiet` (the error-flag filter has the
  same shape as in a test build). To be confirmed by the first build.

## 11. Merge notes

Touched (all "Rev. 1.19" in comments):
* new `rtl/modules/canary/scrubber_canary.vhd`
* `rtl/modules/fault_injection/fault_Injection.vhd` - `read_only` port (default '0': unchanged)
* `rtl/modules/fault_injection/fault_Injection_axi_interface.vhd` - generics `TEST_MODE_G`,
  `CANARY_*`; ports `CANARY_ATTR`, `CANARY_SKIP_GROUP`, `CANARY_FAIL`, `CANARY_QUIET`,
  `CANARY_RELEARN`; canary + target register + pages; `Busy` = AXI-owned busy; `HOLD_CORR` is now
  registered (one cycle later) and contains `quiet`; the injector request has one more register
* `rtl/v1.8/scrubber_ip.vhd` - ports `attr_frame_o`, `skip_group_o`, `canary_relearn`
  (`core_reset` and `preserve_init`); nothing else
* `rtl/v1.8/scrubber_wrapper.vhd` - generics `CANARY_*`, SELF_FAULT OR, `hold_corr_g` in a
  production build = `canary_quiet`, the new connections
* `sim/core_tb/core_tb.vhd` (injector core + canary instantiated, engine: blind modes, injector
  writes audited apart, section 14, generics `CAN_DEFEAT_G`, `CAN_SUB_G`), `build.sh` (new file,
  STOP cap 400 ms), `run_matrix.sh` (STOP 400 ms)
* `vivado/lib.tcl` (canary helpers; `ctrl` keeps b15 while the canary is wanted on; `vl_pre` /
  `vl_close` / `readframe` / `readwords` / `board_up` suspend / resume / restore),
  new `vivado/canary_pick.py`
* no change to `docs/`, FINDINGS.md, the block design or any Vivado project file.

To merge: `git checkout integ/rev1.17 && git merge feature/canary`. Both branches start at a1442b7;
since then integ/rev1.17 (41f7d12, ffe6347, d862a4b) changed no file that feature/canary changes
(checked: `comm` of the two `git diff --name-only a1442b7` lists is empty - block design, builds,
pins scripts, campaign lists only; RTL, sim and lib.tcl untouched), so the merge is textually
conflict-free. 1.19b adds sim/axi_tb/ (bench + can_synth.sh + std93.sh) and
sim/core_tb/can_defeat.sh; no new wrapper generics (tick_us / dead_tick are canary generics with
production defaults). Then in Vivado: add the
new source file to the project of the block design, `update_module_reference` (new generics and
ports; all have defaults; default = canary present, disabled, no target), **then re-run
`vivado/r118e_bd_pins.tcl`** (idempotent; it re-routes HEARTBEAT / SELF_FAULT of
scrubber_wrapper_0 to EMIO GPIO 0/1, IRQ_F2P[0] and TTC0 - an `update_module_reference` that
re-creates the module's pins can drop those nets; the script fails loudly if a pin is missing),
validate the block design, rebuild, plan step 0. SELF_FAULT on EMIO bit 1 / IRQ 61 then also
carries `canary_fail` (wrapper OR); pins_sup.tcl needs no change, but a SELF_FAULT from the
canary is told apart only by canary page 0 b4 (CAPFLAGS b14 is `wd_unrecoverable` only).
`vivado/scrubber_synth.tcl` globs `modules/*/*.vhd` and picks the file up by itself.
`r118_builds.sh` (sed on `TEST_MODE_G`) needs no change: the wrapper hands the generic down.
A build with no canary at all: `CANARY_PERIOD_G => 0`.

## 12. Verification log (Rev. 1.19b, appended as it runs; summary in 8)

* 1.19b size cut (scrubber_canary + AXI slave): timers counted in ticks (FSM: shared 1 ms tick
  from us_tick, generic `tick_us`; dead-man: its OWN 1 ms prescaler on the clock, `dead_tick`,
  so a stopped FSM tick / us_tick is still caught); dead-man replicas 3 x 30 -> 3 x 14 bits;
  `lat_us` copy removed (page 2 latency = last window, live while one is open, 17 bits);
  `can_mask` register -> decoded from `act_bit` (`can_wr`); `word_q` (32) -> three registered
  compares (`rb_bit_ok`, `rb_eq`, `rb_plant_ok`); `exp_syn` 13 -> 7 bits; target shadow (38 FF) ->
  one even-parity bit. Bench: `tick_us => 2`, `dead_tick => 1000`.
* New bench `sim/axi_tb` (canary_axi_tb.vhd, build.sh): the real AXI slave, three copies in
  lock-step (Rev. 1.18 from git a1442b7 / canary / canary absent).
* Left running at hand-back (2026-11-25 ~19:50, host heavily loaded, ~1 ms simulated per minute):
  `.runs/chain.sh` (untracked) - run_matrix S2G64 geom1 and S4G64 geom0 (started 19:20 / 19:36 in
  the copies .runs/A, .runs/B of this commit's RTL and bench), then S4G64 geom1 and
  sim/alg_regress `REF=HEAD JOBS=1`. It writes canlogs/REGRESSION_SUMMARY.txt and replaces the
  RESULT_* placeholders of the table in 8 (working tree, not committed). At hand-back no FAIL in
  either running log (S2G64 geom1 at ~10 ms, S4G64 geom0 at ~25 ms of ~120 ms).
