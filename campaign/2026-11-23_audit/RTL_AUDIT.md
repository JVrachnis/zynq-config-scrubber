# RTL and bench audit — 2026-11-23

Scope: `rtl/v1.8/*.vhd`, `rtl/modules/**` (working tree at 9573965 plus the two
uncommitted `mark_debug`-only edits), `sim/core_tb`. No board, no Vivado, no
edits to existing files. Simulations ran on scratch copies with GHDL 6.0.0.

Evidence classes used throughout:

* **[SIM]** reproduced in simulation on the unmodified RTL (or on a copy with a
  stated one-line change). Reproducer in `repro/`, output in `repro/results/`.
* **[CODE]** read from the code; not run.
* **[SPEC]** a mechanism I consider plausible but did not establish.
* **[SILICON]** read from an existing capture or log in `campaign/`.

Not done: no synthesis, so every statement about what the synthesised netlist
does (D9) is an inference from VHDL semantics. GHDL line coverage was attempted
(`repro/run_coverage.sh`) and produced no `.gcda` files; coverage statements in
§7 come from the debug `report` traces and from reading.

How to rerun: `repro/run_all.sh` (about 10 minutes; needs only GHDL and
Python 3). `repro/run_audit.sh <variant> <scenario> [S] [G]` runs one case.
The bench is generated from `sim/core_tb/core_tb.vhd` by `gen_audit_tb.py`;
the only additions are scenario stimulus, a faithful word-50 check-bit model,
and a per-commit audit that compares every frame write with the bench golden
image (`AUDIT COMMIT idx= before= after= new=`).

---

## 1. Ranked defects

Ranking: mis-correction > silent non-correction > livelock > hang > cosmetic;
inside a class, by how little it takes to trigger in flight.

| ID | Class | Defect | Status | Flight realism |
|----|-------|--------|--------|----------------|
| D1 | mis-correction | Compare pass that follows a pass ended by the `end_frame_addr` clause computes garbage subgroup parity; every correction in the last scanned column writes ~600–1200 wrong bits, repeatedly | [SIM], fix [SIM]; silicon applicability [CODE] | High if it applies: one upset in bottom column 55 is enough |
| D2 | mis-correction | Subgroup-parity write is unverified: it trusts the "single frame in subgroup" flag of the detecting pass. Any erroneous frame the handler did not register is XORed into the frame being corrected (root of A) | [SIM] five routes, [SILICON] one | Medium: mark-and-skip retry reaches it with no test control and no second upset |
| D3 | mis-correction | Check-bit syndromes 0x1400 / 0x1800 decode to real data bits (word 6 bit 0, word 37 bit 0); the same-syndrome pair rule then flips them in both frames | [SIM] | Low alone; D2 manufactures the precondition |
| D4 | mis-correction (test builds) | `FREEZE_CLK`: gating the core clock inside a compare pass or a write burst writes garbage frames; the frame buffer keeps the residue and the next ~60 corrections are garbage too | [SIM] | None in a production build; affects every freeze-based result |
| D5 | mis-correction (latent) | A masked (dynamic) frame is filtered from detection but still folded into parity: a content change there is imported into the next frame corrected in its subgroup | [SIM] | None on this design (no dynamic frame in range); certain on a design with one |
| D6 | silent non-correction | Golden re-init with an upset present learns the upset: the frame is then rewritten unchanged for ever | [SIM] | Low for a fresh upset; real for a group that is already beyond capacity |
| D7 | silent non-correction | Frames 0x401BA9 and 0x401BAA are probably outside every pass (the `end_frame_addr` exit cuts the last column short) | [CODE], open | 2 of 3251 frames, permanently |
| D8 | livelock | No-op write-backs (check-bit syndromes, learned upsets, D5 residue) count as "writes": mark-and-skip never fires, 11–44 write-backs per ms for ever | [SIM], [SILICON] | Follows D2, D6 |
| D9 | hang | The watchdog cannot fire: `wd_cnt` is `range 0 to 16777215`, the timeout is 268435456 (since 6304ccc, 2026-09-01) | [SIM] on the verbatim process, [CODE]; [SILICON] 0 recoveries in 16 DEAD cases (FINDINGS §17.1) | Certain; removes the recovery path for every hang below |
| D10 | hang | Watchdog hold-offs (`sh_busy`, algorithm request+busy, injector request/grant, `enable=0`) cover exactly the states in which D11 hangs occur | [CODE] | Moot until D9 is fixed |
| D11 | hang | States left by one event only; arbiter keeps two registers that must agree; `SYNC_SEQUENCE_S` retries for ever | [CODE], [SPEC] | Needs an upset in scrubber logic |
| C1–C6 | cosmetic / constraints | see §6.7 | [CODE] | — |

Details, fix sketches and discriminating checks are in §3–§6 and §8.

---

## 2. The correction algorithm as a decision table

Inputs to one episode (one column = one group):

* entry list: `(frame, 13-bit syndrome)` for every frame whose Frame-ECC flag
  the handler **saw in the detecting scan pass** (`syndrome_handler.vhd` store
  states);
* `single[sg]`: exactly one registered frame in subgroup `sg` (same pass);
* `calc[sg]`: golden XOR current parity of subgroup `sg`, 101 words, from a
  **second** read of the column (the compare pass) started after the flush;
* the frame itself, read a **third** time just before the write
  (`algorithm_icap_if` `FETCH_FRAME_S`).

`odd := S[12] and (S[11:0] /= 0)`; `(w,b) := decode(S[11:0])`.

Phase 1, per entry in storage order (`algorithm_state_machine` `FETCH_SYNDROME_S`, lines 205–222):

| # | Condition | Written | From | Checked against |
|---|-----------|---------|------|-----------------|
| 1 | `single[sg] = 1`, **any** syndrome (single data bit, check bit, double, even, parity-only) | whole frame := readback XOR `calc[sg]` (`MERGE_S`, icap_if:354) | `calc[sg]` (compare pass), flag (detecting pass) | **nothing**; the syndrome is not consulted |
| 2 | `single = 0`, `odd`, `calc[sg][w][b] = 1` | readback with `(w,b)` flipped (`CORRECT_SBU_S`, icap_if:396); calc bit cleared | syndrome (detecting pass) | one parity bit |
| 3 | `single = 0`, `odd`, calc bit `= 0` | nothing yet; queued for phase 2 | | |
| 4 | `single = 0`, not `odd` (double / even / S = 0x1000) | nothing; subgroup marked uncorrectable | | |

Phase 2, per subgroup with queued entries (`SCAN_SUBGROUPS_S` … `CORRECT_AFTER_SCAN_S`):

| # | Condition | Written | Checked against |
|---|-----------|---------|-----------------|
| 5 | two queued entries decode to the same `(w,b)` (asm:618) | `(w,b)` flipped in **both** frames | nothing (the parity bit is 0 by construction) |
| 6 | one queued entry left, subgroup not marked uncorrectable (asm:542) | whole frame := readback XOR `calc[sg]` | nothing |
| 7 | otherwise | nothing | |

There is no read-back after a write and no test that the written frame has
syndrome zero.

What can be stale or incomplete (the root of A), marked per row:

| Information | Taken at | Rows that rely on it | Why it can be wrong |
|-------------|----------|----------------------|---------------------|
| entry list, `single[sg]` | detecting pass | 1, 5, 6 | handler entered mid-column (skip expiry, hold/freeze release); frame upset after the pass read it; frame filtered (masked list, skip); frame with ECC-invisible error |
| `calc[sg]` | compare pass, 37–75 µs later | 1, 2, 6 | contains every frame's difference, registered or not; golden error; phase-slipped accumulation (D1); core clock gated (D4) |
| syndrome | detecting pass | 2, 5 | decode wrong for all 13 check bits (§5); ≥3-bit odd errors alias |
| frame data | fetch, just before write | all | fresh; a new upset in the same frame survives the write but is not made worse |

Rows 1 and 6 are the dangerous ones: they write 3232 bits on the strength of a
flag.

---

## 3. "Never write a frame worse than it was found" — verdict

**The property does not hold.** Every path below wrote at least one bit that
was correct before the write, in simulation, on the unmodified RTL unless
stated. `new` = bits correct before and wrong after.

| # | Path | Trigger | Evidence | Realism in flight |
|---|------|---------|----------|-------------------|
| V1 | row 1/6, garbage `calc` (D1) | any upset in the last scanned column | [SIM] `base_scen2_S2`: idx 36 `new`=1187, 580, 570 … ten times; idx 60 (single bit) ten times; `base_scen3_S4`: idx 52 `new`=1118, 651, then stuck | high if D1 applies on silicon (§4.2) |
| V2 | row 1, partial view after mark-and-skip expiry | a beyond-capacity group; the 5.4 s skip ends while the scan is between its two frames | [SIM] `skipfast_scen7_S2` (timer shortened to 2^14 cycles, nothing else changed): idx 26 `new`=2 | per expiry ≈ (frames between the two)/3251, i.e. 0.5 % for an 18-frame gap; one expiry every ~5.4 s ⇒ expected within tens of minutes for a persistent group |
| V3 | row 1, upset between detecting and compare pass | second upset in a same-subgroup frame of the same column inside a ~40–75 µs window | [SIM] `base_scen6_S2`: idx 5 `new`=1, later repaired by the pair rule; `base_scen61_S2` (second upset is a double): idx 5 `new`=2, then both frames uncorrectable, skip | negligible for natural upsets; real in multi-injection campaigns (the arbiter can grant the injector between the two passes) |
| V4 | row 1, partial view after HOLD / freeze release | test controls | [SIM] `base_scen1/11/12_S2`; [SILICON] `20_hunt_noguard_events_i1.csv` | test only |
| V5 | row 1, MBU straddling the scan position | one event upsetting frames f and f+S while the scan is between them | [CODE] | ≈ (S/3251) of the events that span ≥ S+1 adjacent frames |
| V6 | row 5, check bits 10/11 (D3) | two same-subgroup frames with the same check-bit syndrome | [SIM] `base_scen12_S2`: idx 8, 9, 26, 27 each `new`=1 on top of V4 | needs V2–V5 first |
| V7 | row 1, masked dynamic frame (D5) | content change in a masked frame, then any single-frame error in its subgroup | [SIM] `base_scen5_S2`: idx 26 `new`=16 | latent |
| V8 | row 1/2, golden error not caught by byte parity | two flips in one byte of a golden word; or an address-path upset during the 15 ms init sweep | [CODE] | very low |
| V9 | any row, core clock gated (D4) | `FREEZE_CLK` while the algorithm or a compare pass is active | [SIM] `base_scen8_S2`: idx 5 `new`=844, then 35 more garbage writes after thaw; `base_scen81_S2`: idx 5 `new`=1106 | test builds only |
| V10 | any row, frame buffer not empty at episode start | residue from V9; a `test_freeze` abort during the fetch [CODE]; an upset in the FIFO pointers [SPEC] | [SIM] `frzdbg_fbuf_count.txt`: count 63 at idle, 62, 61 … one garbage write per step | test builds; [SPEC] otherwise |
| V11 | write-back into a frame holding live SRL/LUTRAM bits | any correction in such a frame (readback is GLUTMASK-masked, the write is not) | [CODE], known (comment in `dualportmem.vhd`, injector guard) | design-dependent; here columns 19–24 |
| V12 | rows 2/5, aliasing ≥3-bit odd error | syndrome lands on a data position whose parity bit is 1 for another reason | [CODE] | negligible |
| V13 | unprotected episode state: `single_frame`, `err_corr_group_addr`, `err_frame_address`, calc BRAM, frame buffer | upset during the ~100 µs of an episode | [SPEC] | negligible (window × rate) |

What does hold: a second upset in the *same* frame between detection and write
is preserved, not amplified; rows 2 and 5 on data-bit syndromes write only the
decoded bit.

---

## 4. Reproductions

### 4.1 A — partial view, CERN_0 pattern

[SILICON] `campaign/2026-11-23_ila/20_hunt_noguard_events_i1.csv`, decoded with
`vivado/ila14_events.py`. Pattern (`cern0_rate.tcl`): `0x400988 w50 0x4`,
`0x400989 w50 0x2`, `0x40099A w92 b27`, `0x40099B w92 b27`.

* t=29–30 µs: entries `f=26 syn=1efb`, `f=27 syn=1efb`; flush `cnt=2 sfs=3`.
  Frames 8 and 9 raised no filtered flag in that pass.
* t=76 µs: both entries take row 1 (`err_corr_single_frame`,
  `correct_using_parity`).
* t=104–123 µs: next pass stores `f=08 syn=1004`, `f=09 syn=1002`,
  `f=26 syn=1004`, `f=27 syn=1002`: frames 26/27 now carry frame 8/9's errors.
* t=169 µs: all four decode to `w=103`; pair rule queues frames 26 and 8.

Note on the brief: 0x1004 / 0x1002 are genuine check-bit syndromes here
(word 50 bits 2 and 1 were injected), not 3-bit aliases.

Why frames 8/9 were not seen in the first pass is not visible in the capture
(no HOLD/TFREEZE event is printed). The log line says `fz=1`; a gated core
clock would make the handler miss SYNDROMEVALID pulses (D4). [SPEC]

[SIM] `repro/run_audit.sh base 1` (column 0 of the bench, flags withheld with
`hold_correction`, released when the FAR output shows 16):

```
AUDIT VIOLATION never-write-worse: frame idx 26 written with 1 bits that were correct before
AUDIT VIOLATION never-write-worse: frame idx 27 written with 1 bits that were correct before
AUDIT RESULT scen=1 S=2 [A after 3.5 ms] commits=146 good=0 WORSE=2 noop=144 frames_dirty=4 skip_seen='0'
AUDIT RATE scen=1 write-backs in the last 1 ms: 44
```

Mis-correction, then a livelock of write-backs that change nothing, and
mark-and-skip silent — the silicon sequence. Variants:

* `base 11` (frames 8/9 carry data-bit upsets): the same two bad writes, then
  the pair rule repairs all four (`commits=6 good=4 WORSE=2`, clean). The
  mis-correction does not depend on check bits; the livelock does.
* `base 12` (check bits 10 and 11): six bad writes, every frame ends with two
  wrong bits instead of one, write-less, skip engaged.
* `base 1` at S=4: no violation (8, 9, 26, 27 fall in four different
  subgroups). S=4 shrinks the exposure; it does not remove the mechanism.
* `fixB 1`: unchanged — D1's fix does not touch D2.

### 4.2 B — root cause

**Real RTL defect, not a bench artefact; the bench geometry only makes it
frequent.**

`parity_calculator.vhd`: `start_calc` enables a free-running word counter
`calc_word_rd_addr_i` (line 401) that addresses the running parity during
accumulation. It is set in `read_mem` (line 458) and cleared at pass end by
the group-change clause (line 521) and by the bounded-pass clause (line 530) —
but **not** by the third exit, `next_far = end_frame_addr` (lines 524–526).
After a pass that ends that way the counter keeps running through idle, the
next pass finds `start_calc` already set, and its read address is out of phase
with the data (first case seen: 45 instead of 1 at word 0). Every non-first
frame of each subgroup is XORed with the wrong parity word; `calc[sg]` is
garbage for that pass.

Exact condition: *the compare pass is the pass immediately after one that
terminated on the `end_frame_addr` clause*. That is the case for every error in
the column that contains `end_frame_addr` (detecting pass and compare pass are
both on that column). The phase advances by a constant per episode, so the
write-backs stop being garbage only when the phase happens to be right:
10 bad writes in the bench, up to 100 in general (101 is prime).

In the bench column 1 is that column (half of the device). On silicon
`end_frame_addr = 0x401BA9` (`scrubber_wrapper.vhd:255`) lies inside bottom
column 55 (0x401B80…0x401BAA), so every pass over that column must take the
clause. [CODE] Not demonstrated on silicon: no campaign vector with a
correction verdict lies in that column except #141 at 0x401BA9 itself
(`detected=0`), which is one of the two frames D7 says are never read.

[SIM] unmodified RTL, `base 2`:

```
frame idx 36 written with 1187 / 580 / 570 / 703 / 568 / 611 / 652 / 590 / 650 / 561 bits that were correct before
[B idx36 adjacent double (last column)]  commits=11 good=1 WORSE=10
[B idx60 single bit (last column)]       commits=22 good=2 WORSE=20
[control idx10 single bit (column 0)]    commits=23 good=3 WORSE=20
```

The stock `core_tb` shows the same thing and passes: its cross-column and
post-re-init checks each take 11 commits (`wait_clean` only waits for the
frame to come clean).

[SIM] one added line (`start_calc <= '0';` in the `end_frame_addr` clause),
`fixB`:

```
scen=2 S=2          commits=3  good=3  WORSE=0
scen=3 S=4 G=64     commits=16 good=16 WORSE=0   (16-frame burst clean in 0.63 ms)
scen=3 S=4 G=128    commits=16 good=16 WORSE=0
scen=3 S=2 G=64     commits=16 good=16 WORSE=0
```

Without it the S=4 burst ends as in HITSTORM_NOTES: `idx 52` written with
1118 then 651 wrong bits, `frames_dirty=2`, skip engaged, no further writes
(`base_scen3_S4`). The same eight upsets confined to column 0 at S=4 are clean
(`base_scen31_S4`), so nothing S=4-specific is left once D1 is fixed.

---

## 5. Syndrome decode

`repro/syndrome_check.py` + `repro/synmap_tb.vhd` (the three decode
expressions of `syndrome_handler.vhd:211–226`, copied verbatim, dumped by GHDL
for all 8192 syndromes).

Reference encoder: the published prjxray 7-series algorithm. Validated on
`bitstream/night_prod.bit`: ECC(frame) equals word 50 bits [12:0] in all 1212
non-zero frames. Cross-check with silicon: w92 b27 → 0x1EFB, w50 b2 → 0x1004,
w50 b1 → 0x1002, all as captured by the ILA.

Exhaustive single-bit result (3232 positions):

* 3219 data bits, including word 50 bits 13–31 and the positions next to the
  two skips (words 6/7 at 0x400, words 37/38 at 0x800): decoded correctly.
* All 13 check bits: decoded wrongly.

| word 50 bit | syndrome | RTL decode | effect |
|---|---|---|---|
| 0–4 | 0x1001 … 0x1010 | word 103, bit = syndrome[4:0] | no flip possible; row 2 reads `calc` at word 103 |
| 5–9 | 0x1020 … 0x1200 | words 104, 105, 107, 111, 119, bit 0 | no flip possible |
| **10** | 0x1400 | **word 6, bit 0** | a correct data bit |
| **11** | 0x1800 | **word 37, bit 0** | a correct data bit |
| 12 | 0x1000 | `odd` = 0 | treated as even |

Over all 8192 syndromes: 77 odd syndromes that are not data-bit positions
decode into the frame (words 6, 37 and word 50 bits 0–12); 799 decode out of
range; none of the 3219 valid ones is wrong.

Consequences. A lone check-bit error is still corrected, by row 1 or row 6
(parity write) — the decode is not used there. It goes wrong when two frames
of a subgroup carry the same check-bit syndrome: row 5 then issues writes that
change nothing (bits 0–9, the A livelock) or that flip word 6 / word 37 bit 0
in both frames (bits 10, 11; [SIM] `base_scen12_S2`).

The proposed "(word 50, bit n)" mapping is right for bits 0–11 (n = position
of the single set bit in S[11:0]); S = 0x1000 is bit 12. The decode should
also reject S[11:5] < 25, = 32, = 64 and word 50 bits 0–12 as "not a
single-bit location" instead of producing a word index.


---

## 6. Robustness review

### 6.1 Watchdog (D9, D10)

D9. `scrubber_ip.vhd:240` declares `wd_cnt : integer range 0 to 16777215`;
the generic default at line 40 is 268435456 and `scrubber_wrapper` does not
override it. The compare at line 1129 (`wd_cnt = wd_timeout_cycles`) can never
be true. History: 2e3d134 introduced the counter with a timeout of 8388608
(fits); 6304ccc raised the timeout and left the range.

[SIM] `repro/wd_repro.vhd` (declarations and process body verbatim, hold-off
inputs tied to "hung, nothing holding off"):

```
default generics            : bound check failure at wd_cnt <= wd_cnt + 1   (2^24 reached)
-gHW_WRAP=true (24-bit wrap): after 3000 ms of a hung scrubber: wd_fires=0
-gwd_timeout_cycles=8388608 : WATCHDOG fired at 83.9 ms and 167.8 ms
```

What synthesis makes of an out-of-range comparison I did not check; the two
possible outcomes (comparator removed, or a 24-bit counter that wraps) both
give a watchdog that never fires. [SILICON] agrees: FINDINGS (2026-09-01
validation) §17.1, watchdog on vs off over the same 300 self-upset targets on
Rev. 1.13: 16 DEAD (scan stopped) with the watchdog on, "recovered by the
watchdog: 0"; §14.3 `wd_fires +0` over 8 s of livelock; every hunt line in
`campaign/2026-11-23_ila/*.log` reads `wd=0`. I found no record of a watchdog
fire on silicon after 6304ccc. `core_tb` cannot see this: it sets
`wd_timeout_cycles => 20000`.

Until this is fixed, every hang in 6.2–6.3 is permanent and the only recovery
is the external supervisor.

D10. With the counter fixed, the hold-off list (lines 1101–1107) still resets
it whenever `sh_busy = '1'`, the algorithm holds request or grant with
`err_corr_busy`, the injector requests or is granted, or `enable = '0'`. A hang
that begins inside an episode keeps `sh_busy` high and is therefore invisible
by construction; so is a stuck injector request and a flipped `scan_pause`
bit. The comment "a genuine scrubber hang asserts none of these" is true only
for hangs of the scan loop.

### 6.2 States left by one event only

| Where | Waits for | Stuck if | Seen by watchdog (once D9 is fixed) |
|-------|-----------|----------|------|
| `algorithm_icap_if` `FETCH_FRAME_S` (line 176) | grant, `synced`, falling edge of `data_out_valid` | controller never syncs or never streams | no (`sh_busy`) |
| `algorithm_icap_if` `CORRECT_*_S` | falling edge of `data_in_fetch` | FSM enters the state without a granted write (single upset to a legal state) | no |
| `algorithm_state_machine` `WAIT_FOR_COMPLETION_S` | `err_corr_busy = 0`, FIFO empty | either of the above | no |
| `syndrome_handler` `parity_calc` | rising edge of `pcalc_req`, then done | arbiter never grants; fifo non-empty so the bailout does not apply | no |
| `parity_calculator` `read_mem` | `word_index = 100` with busy and grant | grant withdrawn mid-pass | yes if handler idle |
| `parity_calculator` `stop_read_mem` | `synced = 0` | desync not honoured, see below | yes if handler idle |
| `icap_controller` `SYNC_SEQUENCE_S` | `data_aligned` | `sync_retries_c = 0`: `FAILED_SYNC_S` is unreachable, retries for ever with `busy = 1` | only outside an episode |
| `icap_arbiter` `GRANT_S` | requester drops request | requester hung | depends on the requester |
| injector FSM (`fault_Injection.vhd`) | `icap_busy` edges, four in a row, no timeout, no reset | any missed edge | no (injector request holds off) |

`stop_read_mem` drops the request in the same cycle in which it raises `stop`
and `desync`. After an early stop the arbiter has already moved on by the time
the controller is back in `SYNCED_S`; the desync that completes the sequence is
then the *algorithm* channel's idle `icap_desync <= '1'`, which happens to be
the next channel in the rotation. It works; it works by ordering. [CODE]

### 6.3 Arbiter

* Round-robin, one grant at a time, held until the requester lets go. No
  starvation among well-behaved clients. The injector is not one: its request
  is an AXI register bit (`slv_reg3(1)`) held by software.
* `arbiter_register` (one-hot) and `selected_channel` (binary) must point at
  the same channel; nothing re-aligns them in `IDLE_S`. An upset in either one
  makes every later grant go to a channel that is not requesting
  (`GRANT_S → END_S → IDLE_S` for ever): total starvation. `arbiter_register`
  all-zero never matches at all. [SPEC — not simulated]
* `selected_channel` is 2 bits for 3 channels; value 3 indexes outside the
  port arrays.

### 6.4 Gated clock (test builds, D4)

`scrubber_ip` runs on `BUFGCE(S_AXI_ACLK)`; arbiter and controller on
`S_AXI_ACLK`. While running the two are the same clock. With the gate off the
controller keeps executing whatever level-start it was given:

* gate inside a compare pass: the calculator misses words, its private word
  counter slips, `calc` is garbage → [SIM] `base_scen81_S2`, 3 µs gate,
  `idx 5 new=1106`;
* gate inside the write burst: `icap_start` and `write_command` stay high and
  `icap_data_in` is frozen, so the controller writes the frame again and again
  from a constant word → [SIM] `base_scen8_S2`: 28 commits to frame 5 during a
  60 µs gate, the first with 844 wrong bits;
* after the thaw the frame buffer holds a residue (63 words) because it is
  never flushed between episodes (`sreset => reset` only, icap_if:449); every
  following correction of any frame is offset by it until the count has walked
  back to zero, one word per episode → 35 further garbage writes in 3 ms,
  frame still wrong when the run ends;
* the handler misses SYNDROMEVALID pulses → partial view → D2.

`icap_idle` is exported so that software freezes only at a safe point; over
JTAG the check and the freeze are milliseconds apart. Reset: a synchronous
reset pulse that falls entirely inside a gate-off period resets arbiter and
controller but not the core. The watchdog runs on the gated clock.

Production builds (`TEST_MODE_G = false`) have one clock and none of this.
The frame-buffer residue (V10) is the part that also matters there: a
`test_freeze`-style abort does not exist, but nothing else guarantees the
buffer is empty at `IDLE_S` either.

### 6.5 Golden store parity — what it actually does

* A byte-parity error on a golden word read during a pass sets
  `pass_poisoned` (only while `initialized`). The handler discards the result
  of that pass — the correction **is** vetoed — and the calculator drops
  `initialized`, which starts a full re-init from the live configuration.
* The re-init is unconditional. [SIM] `base_scen4_S2`: single-bit upset in
  frame 13 plus a golden upset in the same column → `commits=58 good=0
  noop=58 frames_dirty=1`, 11 write-backs per ms, never corrected, no skip,
  no alarm. The frame keeps raising its Frame-ECC flag; nothing uses that.
* `core_tb` check (c) ("golden-store upset while a correction is in flight")
  corrupts column 1 while the frame error is in column 0, and the correction
  commits before the poisoned pass; it does not exercise this.
* Not covered: two flips in one byte; address-pipeline upsets; golden words
  read back during the init sweep itself are not checked (`and initialized`).
* The watchdog path is handled (`preserve_init`). An external `reset` is not:
  it re-learns whatever is present.

### 6.6 TMR coverage

Triplicated: `initialized`, the handler's two syndrome-memory indices.

Not triplicated, long-lived, and able to stop or misdirect the scrubber alone:

* the arbiter pair of 6.3;
* FSM state registers: `fsm_safe_state` recovers illegal encodings only; a
  flip to another legal state is not detected (e.g. `algorithm_icap_if`
  `IDLE_S → CORRECT_SBU_S`, which then waits for ever, see 6.2);
* AXI control bits in `slv_reg3`: `scan_pause` (→ `enable = 0`, which also
  zeroes the watchdog), injector request, `icap_ready` (the controller's
  ready input is a software register bit, `fault_Injection_axi_interface.vhd`
  line ~817), and in test builds hold / test_freeze / freeze_clk;
* `scan_group_addr` (self-heals at the next wrap), the skip registers (worst
  case one column masked for 5.4 s);
* the frame-buffer and correction FIFOs' pointers (V10).

Not triplicated but live only for the ~100 µs of an episode (`single_frame`,
`frames_counter`, `err_corr_group_addr`, `err_frame_address`,
`single_frame_subgroup_flag`, `syndromes_in_group`, `entry_group`, calc BRAM):
an upset there can redirect a write to another frame or column, but the
exposure is episodes × 100 µs.

### 6.7 Counters, generics, injector guard, small things

* C1 `error_timeout_counter` is `log2(128) = 7` bits and is loaded with 128,
  i.e. with 0 (`syndrome_handler.vhd:154`, 413). The "wait up to 128 clean
  groups before flushing" feature has never been active; with bounded passes
  it is unreachable anyway.
* C2 `skip_timer` is 29 bits loaded with all ones: 5.4 s. The comment says
  2^28 cycles, 2.7 s. No wrap problem.
* C3 `fault_injection` is a generic, but the channel count
  `icap_arb_channels_c` comes from the package constant
  (`scrubber_ip_pkg.vhd:121`). `fault_injection => false` leaves channel 2
  undriven instead of removing it.
* C4 S must be a power of two (the handler takes `frame mod S` of the low
  bits, the calculator `FAR mod S`, the algorithm the low `log2(S)` bits);
  S = 1 gives null ranges. G must be ≥ the largest minor count and is in
  practice 64 or 128 (group = FAR above `log2(G)`). `syndromes_mem_entries`
  must be 2·G. None of this is asserted.
* C5 Geometry: one row per half only (scan step, `attributed_frame`, the
  validity filter and the golden memory selection all assume row 0);
  `col_minors_arr_t` is fixed at 56 columns; `pchk_depth_c = 512` fixes
  `words_per_frame × frames_per_mem ≤ 512`; the handler's synword/synbit ports
  are literal 7/5 bits. xc7z010/7z007s only.
* C6 `scan_counter` (AXI STATUS[15:8]) is 8 bits of SYNDROMEVALID edges from
  any ICAP client; it wraps every 256 frames (2.6 ms) and is not a progress
  measure, as the code comment already says.
* Injector FAR guard (`far_validity_p`): checks block, row, column < 56, minor
  within the measured count, refuses columns 19–24. Holes: (1) word 50 bits
  0–12 are injectable — useful, but it is the pattern that turns D2 into a
  livelock; (2) it does not look at the scrubber's state: an injection granted
  between a detecting pass and its compare pass is V3; (3) the guard is on the
  AXI side only, `inject_frame_addr` into the core is unchecked; (4) `Start`
  is a level: with `slv_reg3(2)` left high the read-modify-write repeats at
  whatever `slv_reg0` then holds (each address is checked); (5) the FSM has no
  reset and no timeout.

---

## 7. Bench coverage

### 7.1 What `core_tb` checks

Init completes; no write during 300 µs of clean scan; single bit, adjacent
double, two frames in one subgroup, column-last frame, first frame of
column 1, four adjacent frames (S ≥ 4); golden upset on a clean device; TMR
flips (five points in a two-entry episode); watchdog with a 200 µs timeout;
three errors in one frame in sequence; three "mid-correction" interleavings;
no skip in a clean run. Pass criterion for almost all of them: the device is
eventually clean.

### 7.2 What it cannot see

1. **Bad writes that are later repaired.** `wait_clean` polls `frames_dirty`.
   The stock run commits frame 36 ten times with all 101 words wrong, and
   frame 37 ten times, and reports PASS. This is how B stayed hidden.
2. **Check bits.** The Frame-ECC model treats word 50 bits 0–12 as data
   (`enc_word(50)`), so a check-bit upset produces a syndrome that decodes to
   word 50 and is "corrected". D3 and the A livelock cannot occur in it.
3. **Partial views.** No stimulus is placed relative to the scan position;
   `hold_correction`, `test_freeze`, `enable`, the injector channel and the
   gated clock are tied off.
4. **"Mid-correction" is not mid-correction.** The three checks wait on
   `scrub_diag(4)`, described as the live calculator request. It is bit 0 of
   the `error_correction_done` counter (`scrub_diag(6 downto 4)`). In the
   stock log the second upset of check (a) lands 30 ns *after* the first
   frame's commit. The comment "other subgroup" is also wrong at S=2 (5 and
   21 are both odd).
5. **Default generics.** Watchdog timeout (D9), skip timer (5.4 s, never
   expires in a 60 ms run), `syndromes_mem_entries`.
6. **Geometry.** Two equal columns in one half; the last column is half the
   device and `end_frame_addr` is the address after its last frame (on silicon
   it is two frames before the end of the last column). No bottom half, no
   28/30/43-minor columns, no start address in mid-range, no row pad frames,
   no `end_frame_addr` inside a column (D7).
7. **The ICAP itself.** Status bits are constants; sync never fails; a write
   commits at word 101 (silicon commits on the following pad frame); abort is
   not modelled; `icap_ready` is tied high.
8. **Dynamic content.** The "dynamic frame" has constant content and only a
   constant flag.
9. **The DUT's own configuration.** Self-upset loops (S1/S2) have no
   counterpart; there is no fault injection into DUT registers other than the
   three TMR hooks.

Faithful as far as I could tell [CODE]: FAR leads the streamed frame by one
and steps a few cycles after the pulse; ECCERROR is a level updated with the
SYNDROMEVALID pulse; a double error gives S[12] = 0 and no ECCERRORSINGLE;
the three-stage read latency. The "+2" seen in the AXI capture is the FAR one
frame later, not a different pipeline.

### 7.3 Branches never exercised by the stock run (S=2)

From the `SMDBG` / `IFDBG` / `SHDBG` traces of a full run
(`base_s2.log`, 47 corrections):

* `algorithm_state_machine`: `SCAN_SUBGROUPS_S`, `SCAN_SYNDROMES_S`,
  `CORRECT_AFTER_SCAN_S` — **never entered**. The whole second phase (rows
  5–7: pair rule, last-single rule, uncorrectable bookkeeping, the
  per-subgroup FIFOs) is unexecuted. `CHECK_PARITY_S` is entered 12 times and
  the parity bit matches every time; the mismatch branch is never taken; row 4
  (even, not single) never occurs.
* `syndrome_handler`: only three flush shapes occur (1 entry sg0, 1 entry
  sg1, 2 entries); multi-group episodes, the memory-nearly-full exits, the
  `end_frame_addr` exit, the empty-fifo bailout and the poisoned-handler-pass
  branch do not.
* `icap_controller`: `FAILED_SYNC_S`, any re-sync after `data_aligned` drops
  (the model's status bits are constants).
* `icap_arbiter`: channel 2.
* `scrubber_ip`: skip engage and expiry, `test_freeze` hand-off, the
  half-jump and wrap arithmetic of the scan driver beyond one wrap value.
* `fault_Injection*`, `scrubber_wrapper`: not compiled into `core_tb`.

By line count roughly 40 % of the algorithm FSM and all of the injector path
are outside the stock bench. (An estimate from reading; no tool figure.)

### 7.4 Silicon bugs of this project the bench would not have caught

| Silicon finding | Why the bench is blind | Model change that catches the class |
|---|---|---|
| A (partial view → mis-correction) | no scan-relative stimulus, pass = eventually clean | per-commit audit + injections placed by FAR position (as in `audit_tb`) |
| check-bit livelock | word 50 modelled as data | real ECC: check bit n → syndrome 2^n, bit 12 → parity only (or store real ECC in word 50 and recompute) |
| watchdog re-learning upsets (2026-09-01), watchdog dead (D9) | timeout overridden; no hang stimulus at default | run the hang check with default generics, or assert the range statically |
| scan walking 2.1 M non-existent addresses (Rev ≤ 1.9) | two adjacent columns, one half | sparse geometry: two halves, a gap in the column index, unequal minor counts |
| injector starvation, `test_freeze` hand-off, frozen-RMW | injector channel and test controls tied off | drive channel 2 with the real `fault_Injection` FSM |
| AXI SRL FIFO corruption by write-back | static "dynamic" frame | frames whose content changes under readback masking |
| S1/S2 self-upset loops | DUT configuration not modelled | register-level fault injection into the DUT (force/release) with the audit as the oracle |
| bounded-pass / pad-frame attribution errors | FAR model is ideal | replay a captured FAR/SYNDROMEVALID trace per column type |

B is the mirror case: the bench geometry provokes it on every column-1
correction and the pass criterion discards it.

---

## 8. Fix sketches and the check that discriminates each

| ID | Minimal fix | Check (fails before, passes after) |
|----|-------------|-------------------------------------|
| D1 | `start_calc <= '0';` in the `end_frame_addr` exit (`parity_calculator.vhd` after line 525). Better: clear `start_calc` and the counter in `idle`, so no exit can leave them running | `run_audit.sh <v> 2`: `WORSE=0` and `commits=3`; `<v> 3 4 64`: 16 good commits. [SIM] done for the one-line form |
| D2 | Verify before every parity write. The Frame-ECC code is linear: if the frame is the only wrong one in its subgroup, the syndrome of `calc[sg]` equals the frame's stored syndrome (all 13 bits). Accumulate that syndrome while `MERGE_S` walks the 101 words (12-bit XOR of positions + parity; the 4-cycle rhythm leaves time); on mismatch do not write, mark the subgroup uncorrectable for this episode. This is proposal D extended from single-bit to any multiplicity, and it also rejects garbage parity from D1, D4, D5, V8 with probability 1 − 2^-13. Complement: the handler keeps registering flags during its own compare pass and the algorithm aborts if the count changed | `run_audit.sh <v> 1`, `6`, `61`, `5 … -gDYN_FRAME=30`, `skipfast 7`: zero `AUDIT VIOLATION` lines. Scenario 11 must end clean with 4 commits, not 6 |
| D3 | Decode: S[11:0] one-hot → (word 50, bit n); S[11:5] < 25, = 32, = 64, and word 50 bits 0–12 → "no location" (never row 2 or 5). | `syndrome_check.py` with the new dump: 3232/3232, zero in-range aliases; `run_audit.sh <v> 12`: no write to idx 8/9 that adds a bit |
| D4 | Flush the frame buffer in `IDLE_S` every episode and refuse to start a write unless it holds exactly 101 words. For the test feature: gate the freeze request in hardware on `icap_idle and not sh_busy` instead of leaving it to software | `run_audit.sh base_frz 8`: no violation after the thaw; `81`: no violation |
| D5 | Exclude masked frames from both golden and calc accumulation (same comparator as the event filter) | scenario 5: `WORSE=0`, frame corrected in one commit |
| D6 | Do not learn from a dirty device: during an init sweep any unfiltered ECCERROR keeps `initialized` low for that column (or for the sweep) and raises a status bit; alternatively repair single-bit frames from their syndrome before folding them in. Cheaper partial step: on a poisoned pass rebuild only that column | scenario 4: frame 13 corrected, or `init` stays low with a flag; in no case `noop` growing |
| D7 | Set `end_frame_addr` to the address after the last frame and make the calculator's end test "frame just streamed = last frame", or rely on the bounded pass alone and drop the clause | bench geometry with `end_frame_addr` inside the last column; upset in the last frame must be detected |
| D8 | Mark-and-skip on no progress: an episode whose frames raise the same syndromes again on the next pass counts as failed, whether or not it wrote | scenario 1 (before D2 is fixed) and scenario 4: `skip_seen='1'` within a few episodes, write-backs stop |
| D9 | `wd_cnt : unsigned(28 downto 0)` or `integer range 0 to wd_timeout_cycles`; add `assert` on the generic | `wd_repro` default generics: fires at 2.68 s; add the same hang check to `core_tb` without the override (or with a static assertion) |
| D10 | Second, long timer that no hold-off resets except a completed pass; or bound each hold-off | hang injected while `sh_busy = '1'` (force `icap_grant` low in `FETCH_FRAME_S`): recovery |
| D11 | Timeouts on the single-event waits; derive `selected_channel` from `arbiter_register` (one register) | force/release upsets on those registers with the audit bench as oracle |

Bench changes worth keeping regardless of the RTL: the per-commit audit as a
hard failure, the real check-bit model, generics for S/G/scenario, stimulus
placed by FAR position.

---

## 9. Open points

* D1 and D7 on silicon: one injection each settles them (single bit at
  0x401B84, frame readback every millisecond; single bit at 0x401BAA with a
  readback verdict). Until then D1's silicon status is "the code path is
  taken", not "the frame is mis-written".
* Why the handler missed frames 8/9 in the ILA capture (§4.1).
* What Vivado builds for the D9 comparison; the netlist would show it.
* D2's fix was not implemented; the 2^-13 figure assumes the stored syndrome
  is exact, which the check-bit decode does not affect (the comparison is on
  the raw 13 bits).
* The phase step per episode in D1 is a constant of the build; if it is a
  multiple of 101 on silicon the bad writes never stop. Not evaluated.
* `repro/run_coverage.sh` is left in place but does not work with this GHDL
  build.

## 10. Files

```
campaign/2026-11-23_audit/
  RTL_AUDIT.md
  repro/gen_audit_tb.py      bench generator (reads sim/core_tb/core_tb.vhd)
  repro/audit_stim.vhd       scenarios 1, 11, 12, 2, 3, 31, 4, 5, 6, 61, 7, 8, 81
  repro/run_audit.sh         one scenario on a scratch copy (variants base, fixB, skipfast, base_frz)
  repro/run_all.sh           everything
  repro/syndrome_check.py    reference encoder, bitstream validation, exhaustive decode test
  repro/synmap_tb.vhd        verbatim decode expressions, 8192-syndrome dump
  repro/wd_repro.vhd         verbatim watchdog process
  repro/run_coverage.sh      gcov attempt (no result)
  repro/results/*.txt        AUDIT lines of every run quoted above
```
