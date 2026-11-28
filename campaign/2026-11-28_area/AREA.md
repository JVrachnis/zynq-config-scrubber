# Area analysis: Rev. 1.20 configuration-memory scrubber (xc7z010)

2026-11-28. Offline only: no board access and no RTL edits. Inputs: the routed checkpoints
`fpgaMaster-r120/builds/r120_{prod,test,s4g64}_7ca2450+dirty/*_routed.dcp` (branch fix/r120, 7ca2450).

Files in this folder:

| File | Contents |
|---|---|
| `hier.tcl` | Script: `report_utilization -hierarchical -hierarchical_depth 8`, plus flat reports, for each build |
| `r120_{prod,test,s4g64}_hier_util.rpt`, `*_util.rpt` | The resulting reports |
| `cells.tcl` | Script: dumps every primitive (REF_NAME, parent, name) to `r120_{prod,test}_cells.tsv` |
| `classify.py` | Assigns each primitive to a function (rules match on hierarchy and register or net name) |
| `parse_hier.py` | Prints a hierarchical report as an indented table |
| `gpm_check.tcl` | Traces the cone of the golden-memory bank select (see section 0) |

Units. Module rows are Vivado LUT sites (the "Total LUTs" column). Vivado leaves several sub-blocks out
of the hierarchical report: the leaf logic of scrubber_ip and of the AXI slave, `calc_par_mem` and the
golden-memory banks. Those rows come from the primitive dump. The dump counts LUT cells, which is
about 15 % more than LUT sites because two LUTs can share one site (LUT6_2 packing). I scaled those
rows by 0.87, the measured ratio for this design. Read them as ±10 %.

## 0. Side finding that must be resolved first (correctness, and it affects area)

The golden parity memory should hold one parity frame per (subgroup, half, column). With
56 columns and `frames_per_mem_c` = 5, that is 12 banks per (subgroup, half), or 48 RAMB18 in S2.
**The routed r120 netlists contain only 8 banks per (subgroup, half): `row_mems_g[0..7]`, 32 RAMB18
(prod and test) and 64 (s4g64).** The read bank select `col_mem_rd_sel` is 3 bits wide. Decoding its
LUT INITs (gpm_check.tcl, then evaluated for every column) gives

    bank = (col / 5) mod 8,   offset = col mod 5

so columns 40-55 share storage with columns 0-15:

* **Top half:** columns 0-17 have no frames (PS region), so the aliasing is harmless there.
* **Bottom half:** every column exists, so the golden parity of columns 0-15 and 40-55 overwrites
  each other.

All builds since r117 show the same count (39 RAMB18 in S2 builds, 73 in S4 builds), so this is
not new in Rev. 1.20.

What it probably means: single-frame corrections, which use the FRAME_ECC syndrome, still work. Any
correction that relies on the parity difference in an affected bottom-half column (multi-frame,
even-multiplicity) gets a wrong golden value. The D2 veto should then refuse it, or it miscorrects.
Note that the two silicon anomalies explained as self-upsets, 0x401405 (column 40, bottom) and
0x40169C (column 45, bottom), both lie in the aliased range. **The root cause is not found:** the
source computes 12 banks and the synthesis log binds cols_per_row = 56 and frames_per_mem = 5.

Next step: elaborate golden_parity_mem on its own (xsim or GHDL) with the package constants, and run a
bench that writes column 3 and then column 43 (bottom half) and reads column 3 back.

**Area cost of the fix:** +16 RAMB18 in S2 (39 to 55 of 120) and +32 in S4G64 (73 to 105 of 120,
which is tight). The read multiplexer grows by roughly 60-100 LUT. The stage-4 register would grow
by 4x33 FF, which candidate B2 below avoids. Every estimate below excludes this fix.

## 1. Current breakdown

### 1.1 Whole design

| Build | LUT | FF | RAMB18 / RAMB36 | BUFG | Essential bits (.ebd) |
|---|---|---|---|---|---|
| r120_prod | 4,763 | 4,232 | 39 / 1 | 1 | 1,141,276 |
| r120_test | 4,787 | 4,288 | 39 / 1 | 2 | 1,154,382 |
| r120_s4g64 | 5,531 | 4,545 | 73 / 1 | 2 | 1,416,605 |

`TEST_MODE_G = false` saves only 24 LUT, 56 FF and one BUFGCE. The test-freeze hand-off, the
hit-storm test select and the gated clock are already pruned in prod. The prod and test builds are
otherwise the same netlist.

### 1.2 Per module (prod; test in brackets where it differs)

| Module (hierarchy) | LUT | FF | B18 | Notes |
|---|---|---|---|---|
| scrubber_ip (total) | 3,385 (3,409) | 2,650 (2,705) | 39 | r119d reference: 3,327 / 2,552 |
| - own leaf logic `(scrubber)` | 688 (747) | 685 (706) | - | Split in 1.3 |
| - algorithm (EDC FSM + ICAP i/f + 3 FIFOs + frame buffer) | 794 | 716 | 4 | |
| - golden_par_mem | 722 | 452 | 32 | 8 banks, see section 0 |
| - icap_ctrl | 361 | 164 | - | |
| - syndr_handler (+ FIFO) | 369 (367) | 348 | 2 | |
| - par_calculator | 217 (216) | 230 | - | |
| - icap_arb (3 channels) | 212 (184) | 14 | - | |
| - calc_par_mem | ~22 | 41 | 1 | Not in the report; derived from the remainder and the dump |
| AXI slave `injector` (total) | 1,006 (1,007) | 1,123 (1,124) | 1 x B36 | |
| - canary_inst | 485 | 322 | - | |
| - fault_Injection_inst (RMW engine) | 390 | 132 | 1 x B36 | |
| - own leaf logic (register file, instrumentation, capture) | 132 | 669 | - | Split in 1.3 |
| ps7_0_axi_periph (AXI3 to AXI-Lite protocol converter) | 354 | 426 | - | 59 SRL; SI_REG register slices: 131 LUT / 240 FF |
| PS7 + reset + top-level | 17 | 33 | - | |

### 1.3 Per function (prod)

| Function | Members | LUT | FF | B18/B36 | Share of LUT |
|---|---|---|---|---|---|
| **Core correction** | ICAP ctrl 361, arbiter 212, parity calc 217, syndrome handler 369, algorithm 794, golden memory (addressing, read mux, BRAM) ~580, calc memory 22, mark-and-skip + no-op CRC-32 ~220, masked-frame filter + attribution ~80, scan driver + glue ~125 | **~2,980** | ~2,150 | 39 | 63 % |
| **Self-protection** | Watchdog TMR (3 replicas x 4 timers of 28 bits) ~227 LUT / 432 FF / 84 CARRY4; golden byte-parity check ~140; canary FSM 485 + its target/page registers ~46; attr_c copy 26 FF; hit-storm ~10; heartbeat / sweep count ~8; µs prescaler 8 | **~925** | ~875 | - | 19 % |
| **Test / observability** | AXI instrumentation counters (us_timer, frames_ctr, dcnt[0..4], det_cnt, cor_cnt, scan_counter; 61 CARRY4) ~40 LUT / 269 FF; FRAME_ECC capture latch 43 FF; core diag / ec counters / pulses ~13 / 18; watchdog observation 3 / 5; guard status 2 / 2 | **~60** | ~337 | - | 1 % (8 % of FF) |
| **Injector + guard** | RMW engine 390 / 132 / 1 B36; AXI staging registers + FAR guard ~28 / 70 | **~420** | ~202 | 1 B36 | 9 % |
| **AXI register file** | slv_reg0..3, rdata, handshake (the read mux is spread over the rows above) | ~10 | ~206 | - | <1 % |
| **PS glue / AXI interconnect** | Protocol converter 354, PS7 / reset 17 | **~371** | ~459 | - | 8 % |
| **Total** | | **4,763** | 4,232 | 39 / 1 | |

Two things follow from this table:

* Observability logic is cheap in LUTs and expensive in flip-flops: about 340 FF, 8 % of the design.
* The injector cannot go in prod, because the canary plants its bit through the injector's RMW
  engine (`canary_inst` drives `fi_start/fi_far/...` into `fault_Injection_inst`).

The comparison with SEM is not like for like. SEM IP has 539 LUT (enhanced repair) and 349 LUT
(repair), with syndrome-only 1-bit or adjacent-2-bit correction and a PicoBlaze. This scrubber's
core correction alone is ~2,980 LUT, mainly multi-frame parity correction, the golden store and the
three-client ICAP path.

## 2. Reduction candidates

Savings are LUT sites / FF for the prod build, estimated from the primitive dump. None of these
changes is built. "Needs" says what still depends on the logic.

### Tier A: removable in a lean prod build with no loss of correction or self-protection

| # | Candidate | LUT | FF | Risk | What depends on it / what prod still needs |
|---|---|---|---|---|---|
| A1 | AXI instrumentation counters: us_timer, frames_ctr, dcnt[0..4] (the five diag_pulses), det_cnt / det_run, cor_cnt / cor_run, and the dbg_word selects 001-111 | 60-80 (incl. ~60 CARRY4 and part of the dbg_word mux) | ~260 | Low | Read only by the harness: latency scripts (us_timer, det_cnt, STATUS[31:24] = cor_cnt) and `live`. Prod needs none of them. **Keep `us_pre/us_tick`: the canary's timers run on it.** |
| A1' | `scan_counter`, STATUS[15:8] | ~5 | 8 | Low | Used by the legacy AXI supervisor (`sc`, `scan_rate`) as its liveness signal. Move it to CAPFLAGS[18:15] (sweep count) or the HEARTBEAT pin first, then remove. |
| A2 | Core diagnostics: diag[7:0], ec_counters, diag_pulses, init_drops, wd_fires, the pcalc_dbg bits, and STATUS[23:16] / CAPFLAGS[31:19] | ~15 | ~25 | Low | Harness only (`wdpar`, `initdrops`, `livestr`). **CORE_LIVE bits 3, 4 and 10 must stay: the canary reads skip_active, sh_busy and parity_initialized through them.** The other CORE_LIVE bits are wires, so dropping them only shrinks the mux. |
| A3 | Canary statistics: pass_cnt 16, raw_cnt 16, miss_tot 8, inc_tot / pre_tot 8, lat 17, plus pages 1-3 and the can_page_r mux | ~40-50 | ~90 | Low | The harness reads pages 0 and 3 (`canary_brief`, `canary_status`, `canary_rest`). The supervisor needs only CANARY_FAIL (on SELF_FAULT) and page 0 (state, verdict toggle). Keep page 0. |
| A4 | Readback buffer select (CTRL bit 13) | 0 | 0 | - | Not removable: the canary verifies its plant through `rb_data`. |
| A5 | AXI injection path: Start staging, FAR / word / mask staging registers, the FAR guard and the inj_reject bits | ~30 | ~70 | Medium | Without it, **no campaign can run on the lean build**, so it cannot be re-qualified on silicon. slv_reg0/1 stay anyway because the canary target is loaded from them (CTRL bit 16). Recommendation: **keep it.** Removing it is a security argument, not an area one. |
| A6 | FRAME_ECC capture latch (CAP_FAR, CAP_SYN, flags) | ~2 | 43 | Low | Optional. Keep it if the PS supervisor logs which frames are corrected; it is the only per-event record available in the field. |
| A7 | Test-mode logic (BUFGCE, hold / freeze, test-freeze hand-off, hit-storm test select) | 24 | 56 | - | **Already pruned in prod** (`TEST_MODE_G = false`). |
| A8 | Unused S4 resources in S2 prod | 0 | 0 | - | **None.** S2 prod uses 39 RAMB18 (32 golden + 7) against 73 in s4g64; G = 64 is the smallest power of two at or above 42 frames per column. |
| - | Injector RMW engine | (390) | (132) | - | **Not tier A.** It is the canary's actuator. Removing the canary as well would save ~880 LUT but gives up a self-protection layer. |

**Tier A total, lean prod (A1, A1', A2, A3):** about 120-150 LUT and 380-400 FF, i.e. -3 % LUT and
-9 % FF of the whole design. Keeping A5 and A6 is recommended.

### Tier B: narrower implementation, same behaviour

| # | Candidate | LUT | FF | Risk / coverage |
|---|---|---|---|---|
| B1 | **Watchdog timers.** Today each replica has 4 x 28-bit counters (scan, ep, abs, inj) plus 2 nibbles: 432 FF, ~227 LUT and 84 CARRY4 for the three replicas. Proposal: give **each replica its own** free-running 2^20 prescaler (10.5 ms), and count ticks in 8 bits (scan, inj), 10 bits (ep = 4 x 256) and 12 bits (abs up to 15 x 256). That is ~64 FF per replica instead of ~125. | ~120-140 | ~180 | The tick phase does not reset with each timer, so every limit gains a deterministic uncertainty of -1/+0 tick: 10.5 ms out of 2.68 s, 0.4 %. **Single-upset coverage is unchanged, as long as the prescaler is per replica:** a flip, or a persistent configuration upset, in one prescaler takes out one replica, and the vote masks it. **A prescaler shared by the three replicas would be a single point and must not be used.** Long timers do not need more than this, because the counters are not voted bit by bit anyway (each replica's terminal-count request is). The DONT_TOUCH attributes and the bench (`sim_wd_near` / `sim_wd_inj_near` preloads) must follow the new widths. |
| B1-obs | Coverage gap found while checking B1 (not a saving): **the canary dead-man has one shared prescaler (`dpre` / `dtick`, scrubber_canary.vhd:618) feeding all three `dcnt` replicas.** A persistent upset in `dpre` stops all three. | +10-15 | +~30 | Fix: one prescaler per replica, as in B1. This is the dead-man of the canary, which is itself a backstop, so the severity is moderate. |
| B2 | **Golden-memory read pipeline.** Stage 4 now registers every bank output after the subgroup/half selection (`mem_rd_data`, 8 x 33 = 264 FF; 12 x 33 = 396 FF once section 0 is fixed). Reorder: select the column inside each (subgroup, half) set first, register 4 x 33, then select the set in stage 5. | ~0 | ~130 now, ~260 after the fix | Same latency and data. Only the multiplexer order changes. Timing should be re-checked (the 12:1 multiplexer moves before the register). |
| B3 | `skip_timer`: a 29-bit down-counter with a zero test, 67 LUT cells | ~45 | ~20 | Replace it with a tick count driven by a core-side prescaler (5.4 s ± 10 ms), or an up-counter with a carry-chain terminal count. Mark-and-skip is a core function: its timeout only has to be "seconds". |
| B4 | Geometry-validity ROM exists **4 times**: `mask_cmp`, `static_cmp` (canary, Rev. 1.19c timing duplicate), injector `far_validity_p` and canary `canary_tgt_p`. Share the last two, since both check an AXI-programmed FAR. | ~25-30 | 0 | Low. Keep `mask_cmp` and `static_cmp` separate (r119_test failed timing with WNS -0.213 when they were shared). |
| B5 | `storm_cnt`, `pass_cnt`, fail counts, wd_fires, the 4-bit nibbles | 0 | 0 | Already minimal (hit-storm ~10 LUT). Nothing to gain. |

**Tier B total (B1 to B4):** about 190-215 LUT and 330 FF (590 FF after the section 0 fix), with
B1-obs adding ~15 LUT back.

### Tier C: architectural

| # | Candidate | LUT | FF | Risk |
|---|---|---|---|---|
| C1 | **AXI interconnect.** The design spends 354 LUT, 426 FF and 59 SRL on an AXI3 to AXI4-Lite protocol converter with register slices, for an 8-register slave. (a) Turn the SI register slices off: about -130 LUT / -240 FF. (b) Give the slave a minimal AXI3 front end (single beats, ID echo) on M_AXI_GP0 and drop the converter: about -350 LUT / -420 FF. **Side benefit:** the converter's SRLs are the dynamic content of columns 19-24, which the injector guard refuses and the scrubber cannot scrub cleanly. Removing them gives the scrubber **more static, scrubbable configuration memory.** | 130-350 | 240-420 | Medium. AXI3 IDs and bursts must be handled correctly, and every xsdb / PS access path must be re-verified. It also changes the placement, so the canary target must be re-picked (canary_pick.py). |
| C2 | **No-op detection (D8).** The two CRC-32s (`fx_rd` / `fx_wr`) cost ~148 LUT cells and 64 FF. Alternative: the algorithm's own "correction mask is non-zero" flag. | ~120-130 | ~60 | **Not recommended.** The CRC was chosen as independent, end-to-end evidence taken at the arbiter. A flag from the algorithm would repeat the algorithm's own mistake. One acceptable cheaper variant: a 16-bit CRC, which still catches any difference of up to 3 bits and any burst of 16 bits or less, saving roughly half. |
| C3 | **Golden memory in RAMB36.** Set `frames_per_mem` to 10 (1,010 of 1,024 words). The banks per set halve (6 RAMB36 instead of 12 RAMB18, the same number of BRAM tiles), so the bank multiplexer and the stage-4 register halve. | 100-150 (after the section 0 fix) | ~130 | Medium. Requires the bank fix anyway; the address and offset logic changes. The built-in RAMB36 ECC (64-bit SECDED) cannot replace byte parity without read-modify-write of 32-bit words. Not recommended. |
| C4 | BRAM vs LUTRAM for the small FIFOs (frames_subgr x2, err_corr, syndrome FIFO / memory, calc memory, frame buffer: 7 RAMB18) | Negative (LUTRAM costs LUTs) | - | For LUT area, keep them in BRAM. Move them to LUTRAM only if BRAM runs out (the section 0 fix brings S4G64 to 105 of 120). |
| C5 | Canary / injector sharing | ~30-50 | - | Already done: the canary is a requester of the injector core. What remains are duplicated guard and readback-compare details, and B4 already covers the guard. |
| C6 | DMR with OR-ed fire instead of watchdog TMR | ~75 | ~150 | **Rejected.** One stuck-at-fire replica would escalate to wd_unrecoverable and **inhibit every correction**. That is fail-safe as an alarm but costs availability. TMR plus B1 is cheaper and keeps the vote. |

## 3. Ranked list (savings per unit of risk)

| Rank | Candidate | LUT | FF | Tier |
|---|---|---|---|---|
| 1 | A1 + A1' + A2 + A3: lean-prod observability cut | 120-150 | 380-400 | A |
| 2 | B2: golden read-pipeline reorder | ~0 | 130 (260 after the fix) | B |
| 3 | B1: per-replica prescaled watchdog timers | 120-140 | ~180 | B |
| 4 | C1(a): interconnect register slices off | ~130 | ~240 | C |
| 5 | B3 + B4: skip_timer, shared FAR guard | 70-75 | ~20 | B |
| 6 | C1(b): converter removed (more scrubbable columns) | ~350 | ~420 | C |
| 7 | C2 with CRC-16 (only if the evidence argument is accepted) | ~60 | ~30 | C |

**A + B together: about 310-365 LUT (-7 %) and 710-730 FF (-17 %)**, giving prod ≈ 4,400-4,450 LUT
and ≈ 3,500 FF. Adding C1(b) gives ≈ 4,050-4,100 LUT and ≈ 3,100 FF. The core-correction block
(~2,980 LUT) is not touched by any of these, so the gap to SEM (539 / 349 LUT) remains structural:
it comes from multi-frame correction.

## 4. Essential bits and self-upset exposure

Measured essential bits: prod 1,141,276; test 1,154,382 (+24 LUT and +56 FF give +13.1 k);
s4g64 1,416,605 (+768 LUT, +313 FF and +34 RAMB18 give +275 k).

That works out to 240 bits per LUT site on average (prod) and at most ~360 bits per LUT at the
margin (the s4g64 difference, which also includes the BRAM routing). Scaling with removed LUTs:

| Variant | LUT removed | Essential bits removed | Exposure |
|---|---|---|---|
| Lean prod (tier A) | ~135 | 32-49 k | -3 to -4 % |
| A + B | ~340 | 80-120 k | -7 to -11 % |
| A + B + C1(b) | ~690 | 165-250 k | -15 to -22 % |

What this means for self-upsets:

* Upsets in the removed observability logic are already benign for correction: they corrupt
  counters, not decisions. Tier A therefore lowers the essential-bit count, and the scrubber's
  critical self-upset cross-section much less.
* Tier B1 removes bits inside TMR-protected logic, whose single upsets are already masked.
* The real exposure gain is C1(b), with fewer non-scrubber essential bits and fewer dynamic frames,
  and the golden read pipeline (B2/C3), which sits on the correction path.
* So for *critical* self-upsets, expect roughly the lower bound of each range, or less.

## 5. Lean-prod variant: not possible with existing generics, so no build was run

The existing generics and what each one does here:

| Generic | Effect |
|---|---|
| `TEST_MODE_G` | Already false in prod (saves 24 LUT / 56 FF). |
| `GOLDEN_PARITY_G`, `tmr_enable` | Protection. Must stay true. |
| `CANARY_PERIOD_G = 0` | Removes the canary, which is protection. |
| `fault_injection_c = false` | Removes the injector's arbiter channel, which the canary needs. |
| `HIT_STORM_TEST_LIMIT_G` | Already pruned in prod. |

None of them gates the instrumentation, so a tier-A build would be identical to r120_prod plus or
minus noise. **That is why I did not run a build.** The change needed is one new wrapper generic,
for example `OBS_LEVEL_G : natural := 2` (2 = today, 1 = lean prod), passed to the AXI slave and to
scrubber_ip. With `OBS_LEVEL_G = 1`:

* **Fault_Injection_v1_0_S00_AXI**
  * `lat_proc`: tie us_timer, frames_ctr, dcnt, det_cnt and cor_cnt to zero. Keep `us_pre/us_tick`.
  * dbg_word: keep `can_page_r` (page 0 only), `rb_data` and `CORE_LIVE`; return zero for selects 001-111.
  * STATUS[31:24]: drive `cor_cnt` as zero.
  * STATUS[15:8]: keep `scan_counter` until the AXI supervisor reads CAPFLAGS[18:15].
* **scrubber_canary**: add a generic `stats_en`. When false, tie off pass_cnt, raw_cnt, miss_tot,
  inc_tot, pre_tot and lat. Status pages 1-3 read zero.
* **scrubber_ip**: drive diag, ec_counters, diag_pulses, init_drops and wd_fires to zero. Keep
  core_live bits 3, 4 and 10.
* **Harness**: `lib.tcl` needs a build-mode guard, so that a lean build does not report zero
  latencies as measurements.

Estimated result (from section 2, not built): prod 4,763 to about 4,620-4,640 LUT, 4,232 to about
3,840 FF, BRAM unchanged, WNS no worse.

Once `OBS_LEVEL_G` exists, a single run of `r120_build.sh` gives the real number: in a private copy
of the tree, `nice 19`, 2 threads, after the Rev. 1.20b build has finished.

## 6. Recommendation

1. **Resolve section 0 (golden-memory bank aliasing) before any area work.** It is a correctness
   question that costs area: +16 RAMB18 in S2 and +32 in S4G64, plus multiplexer growth. Every
   other figure here should be re-based on the fixed build. Do B2 together with the fix, so the
   fix does not also add ~130 FF.
2. Introduce **`OBS_LEVEL_G`** and build a *lean prod* (tier A). Re-qualify it with a short campaign
   on the lean build. A5 (AXI injection) and A6 (capture latch) stay in, precisely so that a
   campaign remains possible. First move the legacy supervisor from `scan_counter` to the sweep count
   or HEARTBEAT.
3. Implement **B1 (per-replica prescaled watchdog timers)** and, at the same time, **fix the
   canary dead-man's shared prescaler (B1-obs)**. Re-run the watchdog benches (core_tb sections 1,
   9, 11 and 17, and the sim_wd preloads).
4. Treat **C1** as the largest remaining lever, both for area and because it removes dynamic SRL
   frames. It is a separate, larger change, and it needs the canary target to be re-picked.
5. Do not trade away the CRC-32 no-op evidence (C2), TMR (C6) or the golden byte parity. Together
   they cost about 510 LUT, and they are what the self-protection claims rest on.

Overall: tiers A and B together save about 7 % LUT and 17 % FF (prod ≈ 4,420 LUT), with correction
quality and single-upset self-protection unchanged. Adding C1(b) brings prod to about 4,070 LUT.
The whole design stays about 8 times SEM enhanced-repair (539 LUT), and the core alone about 5.5 times. That is because of what it corrects, not because of
removable overhead.
