# Rev. 1.20c - golden parity bank fix merged, golden read path slimmed, build-time bank guard (2026-11-28)

Worktree `/home/jvra/Unipi/fpgaMaster-r120c`, branch `fix/r120c`, made from `fix/r120b` @ 08864ac. It merges
`investigate/bank` (6e420c0, 33032b0, 4ab54dd) and `fix/r120b` again at becb0fb (the r120b first-light results,
`campaign/2026-11-28_r120b_fl/`). Everything here was done offline: no board, no xsdb or hw_server, and no other
worktree was touched. Vivado 2025.2 ran under nice 19 with maxThreads 2, one run at a time. GHDL is 6.0.0. Logs are
in `logs/`.

## 1. Changes

| item | file | what |
|---|---|---|
| bank fix (merged) | `rtl/modules/golden_parity_mem/golden_parity_mem.vhd` | column -> bank/offset come from elaboration-time constant tables (BANK.md): 12 banks per set, 48 RAMB18 (S2) / 96 (S4) |
| B2: read-pipeline reorder | same | Stage 4 now resolves the whole selection (set = subgroup/half/row, **and** the bank inside the set) and registers only the selected 36-bit stored word. Before, it registered all 12 banks of the set (12 x 33 FF) and stage 5 picked the bank. The selects, the cycle and the word are unchanged, so latency stays at 5 (`word_rd_valid` = `word_read` + 5). |
| single parity check | same + `pchk_dualportmem.vhd` | The byte-parity check runs **once**, in stage 5, on the selected word. Before, one check ran in each of the 48/96 banks (the 2026 hardening carried a per-bank perr bit). `pchk_dualportmem` gained a `par_out` port (raw stored parity) and an `ext_par` generic with a `par_in` port. In golden_parity_mem the write parity is computed once (`mem_wr_par`, stage 2) for all banks instead of per bank. `perr` and `word_rd_perr` behave exactly as before: same word, same cycle, gated by valid, 0 when `parity_check_en = false`. |
| mux form | golden_parity_mem stage 4 | Up to 4 sets (S2): set first, then bank. More than 4 sets (S4): one flat index {set, bank}, with the bank padded to 16. Vivado maps that onto LUT6 + MUXF7/F8; for the nested form at S4 it used **no** MUXF. The choice is made at elaboration on `nsets_c`. |
| DONT_TOUCH | golden_parity_mem | On `mem_wr_data` / `mem_wr_par`. In one trial Vivado replicated the shared write-data register once per bank (48 x 36 FF, `_rep__N`) without any message. |
| bank guard | `vivado/gpm_guard.tcl`, `r120c_build.tcl`, `r120c_build.sh` | Post-synthesis check, run as the TCL.POST of the wrapper's OOC synthesis run: see section 3 |
| build scripts | `vivado/r120c_builds.sh`, `r120c_build.sh`, `r120c_build.tcl` | The r120b scripts with r120c names, plus the guard. The guard verdict goes into the log dir and into each archive (`gpm_guard.log`). |
| benches | `sim/gpm_bank_tb/` | `gpm_equiv_tb.vhd` + `run_equiv.sh` (lockstep equivalence), `build_unisim.sh` (GHDL unisim lib for the gate-level run), `run_netlist.sh` (`SUBG=4`), `repro/` (minimal Vivado reproduction) |

### Area of golden_parity_mem alone (OOC synthesis, `logs/explore_builds.txt`)
| RTL | S2 LUT / FF | S4 LUT / FF |
|---|---|---|
| pre-fix (8 banks, wrong) | 699 / 449 | 2110 / 552 |
| bank fix only (92b1c85) | 1083 / 675 | 3196 / 801 |
| **Rev. 1.20c (16bbf22)** | **605 / 269** | **1410 / 362** |

The bank fix's LUT cost is recovered completely, and more: S2 -478 LUT / -406 FF and S4 -1786 / -439 against the
bank fix alone. That puts it below even the defective 8-bank store. Most of the saving comes from removing 48/96
per-bank parity checkers. B2 removes 396 -> 36 FF in stage 4.

## 2. Bench and gate-level evidence

| bench | result | 1.20b reference |
|---|---|---|
| **gate-level bank bench, step 1** (OOC netlist of the merged RTL 92b1c85, S2) | 48 RAMB18, 4-bit write select, **ALL CHECKS PASSED, 0 failed slots** (`logs/step1_iso_merge.txt`) | pre-fix netlist: 96 failed (BANK.md) |
| **gate-level bank bench, final RTL 16bbf22** | S2 (nested mux) and **S4 (flat mux)**: PAIR 0 failed, SWEEP ALL CHECKS PASSED, banks per set = 12 (`logs/gate_level_final.txt`, `gate_level_S{2,4}.log.xz`) | |
| RTL bank bench `run.sh 2/4` | ALL CHECKS PASSED | same |
| **lockstep equivalence** `run_equiv.sh` (reference = the 92b1c85 golden_parity_mem, renamed, vs the working tree; random writes/reads/frame starts, any FAR including column codes 56-63, random resets, storage upsets in data and parity bits through `sim_corrupt`; `valid`, `data` and `perr` compared on **every** cycle, including invalid cycles) | S2: 400k cycles, 199,633 valid reads, 21,994 perr reads, 759 upsets, **0 mismatching cycles**; S4: 400k, 197,914 / 31,303 / 771, **0** | - |
| equivalence bench is not vacuous | Mutant with perr one stage early: 220 mismatches, FAILED. Mutant with the column select one stage early: 2,875 mismatches, FAILED. A first flat variant without a reset of `set_rd_sel` was caught too (13 mismatching invalid-data cycles after resets), and that is fixed. | |
| core_tb S2G64 geom 0 / 1 | **ALL CHECKS PASSED**, `AUDIT: 460` / `465 write-backs; 0 made a frame worse` | 460 / 465 |
| core_tb S4G64 geom 0 / 1 | **ALL CHECKS PASSED**, 466 / 473 write-backs, 0 worse | 466 / 473 |
| benches 16 / 17 / 18 (core_tb sections, all four configurations) | 136 PASS lines, 0 FAIL (`logs/sections_16_17_18.txt`) | identical |
| alg_regress | `SUMMARY: 48 passed, 0 failed, 4 known limitation (XFAIL), 1 skipped` | identical |
| sim/axi_tb | `SUMMARY canary_axi_tb: 65438 checks, 0 failed`, ALL CHECKS PASSED | identical |
| guard self-test (`vivado/gpm_guard_selftest.tcl`) | pre-fix RTL: **FAIL 32 (S2) / 64 (S4) vs expected 48 / 96**; fixed RTL: PASS 48 / 96 (`logs/gpm_guard_selftest.txt`) | - |

The core regression ran on scratch copies of 16bbf22 (`git archive`), in parallel (full logs in
`logs/core_tb_*.log.xz`, `matrix.txt`). The core bench simulates the RTL, so it cannot see the Vivado defect;
only the gate-level bench can.

## 3. Build-time guard (`vivado/gpm_guard.tcl`)
After `synth_design` of the scrubber wrapper OOC run, the guard does the following:
1. It reads the generics golden_parity_mem was **elaborated** with from that run's `.vds`
   (`Parameter <g> bound to:` after `[Synth 8-638] synthesizing module 'golden_parity_mem'`).
2. It computes the expected bank count: S x (top_rows + bot_rows) x ((cols_per_row/cols_per_group - 1)/frames_per_mem + 1).
3. It counts RAMB18E1 under `*golden_par_mem/*`; there must be no RAMB36E1.
4. It writes one line to `gpm_guard.log` and raises a Tcl error on any difference, or when a generic is missing,
   because an unverifiable store is not accepted. The run fails, and `r120c_build.sh` reports BUILD FAILED, skips
   the bitstream copy and the archive, and copies the verdict to `$LOGD/gpm_guard_<name>.log` and into the
   archive.

Example (`x120c_v2_prod`): `GPM_GUARD: PASS golden parity RAMB18 = 48 (RAMB36 = 0), expected 48 = S 2 x halves 2 x
12 banks (cols_per_row 56, cols_per_group 1, frames_per_mem 5) [... generics from
scrubber_injection_scrubber_wrapper_0_0.vds ...]`.

## 4. The Vivado mis-synthesis (for the thesis, and a report to AMD)

**Tool.** Vivado v2025.2 (64-bit), SW Build 6299465 (Fri Nov 14 2025), part xc7z010clg400-1, VHDL-93 synthesis
with default settings (`flatten_hierarchy rebuilt`), project and non-project, in context and out of context.

**Construct.** An integer division whose divisor is **not a literal**: a generic (`frames_per_mem = 5`) or a
constant. The dividend is a 6-bit `std_logic_vector` converted with `conv_integer` (std_logic_unsigned), or with
`to_integer(unsigned())` (numeric_std). The quotient is assigned in a clocked process to a register of subtype
`natural range 0 to 11`:

    col_mem_wr_sel <= conv_integer(col_wr_addr) / frames_per_mem;   -- golden_parity_mem.vhd, Rev. <= 1.20

**Symptom.** The elaborated quotient net already has 3 bits (`col_mem_wr_sel0[2:0]`, `synth_design -rtl`). The
target register has 4. The hardware therefore computes (c/5) mod 8: codes 40..59 give 0..3 instead of 8..11. In
golden_parity_mem the 4th select bit was constant 0, so banks 8..11 of every set were never written. Vivado then
removed them legitimately as constant logic, with no "RAM removed" message (8 of 12 banks: 32 instead of 48 RAMB18,
in every build since the golden store existed). Bottom columns 40..55 shared storage with columns 0..15.
Simulation (GHDL; any RTL simulator) is correct, so it is a **synthesis/simulation mismatch**, invisible to every
RTL bench.

**How it was detected.** AREA.md counted RAMB18 per module in the routed checkpoints (32 golden banks where the
RTL generates 48). BANK.md then decoded the select LUT INITs, ran an OOC elaboration of the module, and ran a
gate-level GHDL simulation of the Vivado funcsim netlist, which gave 96 failed slot reads. Silicon could not show
it on the xc7z010: the partner columns 0..15 hold no configuration content (r120b first light, step 5).

**Minimal reproduction** (`sim/gpm_bank_tb/repro/div_repro.vhd`, 72 lines, one entity; `div_repro.tcl`
synthesises each variant; `div_repro_check.sh` runs an exhaustive GHDL gate-level check of codes 0..59; results in
`logs/div_repro.txt`):

| variant | form | quotient FFs | wrong codes (of 60) |
|---|---|---|---|
| V0 | `conv_integer(a)/5` (literal), target 0..11 | 4 | 0 |
| V1 | literal, target 0..15 | 4 | 0 |
| V2 | `to_integer(unsigned(a))/5` (literal) | 4 | 0 |
| V3 | constant table (the 1.20b fix) | 4 | 0 |
| V4 | literal `/5` and `mod 5` (remainder 0..4) in the same process | 4 | 0 |
| **V5** | `/DIV` and `mod DIV`, DIV a **generic** = 5 | **3** | **20 (codes 40..59)** |
| V6 | literal, remainder register 0..15 | 4 | 0 |
| **V7** | **`conv_integer(a)/DIV`, generic, quotient only** | **3** | **20** |
| V8 | literal, remainder in a separate process | 4 | 0 |
| **V9** | generic divisor, target **0..15** | **3** | **20** |
| **V10** | generic divisor, **numeric_std** `to_integer(unsigned(a))/DIV` | **3** | **20** |
| **V11** | divisor a **constant** declared in the architecture (= 5) | **3** | **20** |

So the trigger is a **named (non-literal) divisor**: generic or constant, with either conversion package and
with either target width. The `mod` is not involved. A literal `/5` is sized correctly. In the 3-bit cases the
only message is the generic `[Synth 8-3917] port q[3] driven by constant 0`, and only because q is a top-level
port. Inside a hierarchy, as in golden_parity_mem, there is no message at all. A plausible mechanism (not
confirmed): the quotient width is derived from the dividend width minus a bit count estimated for the divisor
expression before its value is propagated (6 - 3 = 3 bits for a divisor of up to 3 bits). The real requirement is
ceil(log2(63/5 + 1)) = 4. **Report to AMD** with `div_repro.vhd` + `div_repro.tcl`: V7 vs V0 is a one-line
difference. Workarounds: elaboration-time tables (used here), a literal divisor, or an explicit
`unsigned` division with a sized result. Defence in depth: the build guard of section 3.

## 5. Builds (12:00-12:10; `vivado/r120c_builds.sh`, maxThreads 2, nice 19, one at a time; archives from `archive_build.sh`)
Archives: `builds/r120c_{prod,test,s4g64}_6d986fe+dirty/` (bit, routed dcp, .ll.xz, .ebd.xz, .msk, reports,
MANIFEST with `maps: ok`, rtl.diff = the per-build wrapper/package sed, plus `gpm_guard.log`). Bitstreams are in
`bitstream/r120c_*.bit`. The RTL is that of 16bbf22; 6d986fe only adds this README. The Vivado project files
were restored to HEAD afterwards. Modes were verified from the OOC log (prod TEST_MODE_G 0, S 2; test 1, S 2;
s4g64 1, S 4).

| build | payload sha256 (16) | LUT | FF | RAMB18 / RAMB36 (tiles of 60) | WNS | vs r120b (LUT / FF / WNS) | guard |
|---|---|---|---|---|---|---|---|
| r120c_prod | 14db2ebda4d073ff | **4,758** | **4,049** | 55 / 1 (28.5 = 47.5 %) | **+0.284** | 4,840 / 4,232 / +0.561 -> **-82 / -183** | PASS 48 = 48 |
| r120c_test | d06509ccb237ac2a | **4,803** | **4,121** | 55 / 1 (28.5 = 47.5 %) | **+0.357** | 4,870 / 4,288 / +0.188 -> **-67 / -167** | PASS 48 = 48 |
| r120c_s4g64 | 3ea6066d5b183c98 | **5,742** | **4,384** | 105 / 1 (53.5 = 89.2 %) | **+0.429** | 5,638 / 4,545 / +0.181 -> **+104 / -161** | PASS 96 = 96 |

* The bank fix adds 16 golden RAMB18 (S2) and 32 (S4), which the RTL always intended (r120b: 39 / 73 RAMB18).
  The fix alone would have cost about +340 LUT (S2) and +950 LUT (S4) in the full design (OOC +388 / +1086 x 0.87).
  With the 1.20c read path, prod and test still end **below** r120b in both LUT and FF; s4g64 ends at +104 LUT
  for +32 BRAMs.
* prod WNS +0.284 >= +0.2, so ExtraTimingOpt was not needed. The worst paths in prod and test are in syndr_handler
  (attr_r -> entry_group/sm_last), as in r120b. In s4g64 the worst path is now `golden_par_mem/mem_wr_data_reg ->
  a bank's DIBDI`: that is the single DONT_TOUCH write-data register fanning out to 96 BRAMs, still at +0.429.
* BRAM: S4G64 uses 105 of 120 RAMB18 (89 % of the tiles). That leaves 15 RAMB18 of headroom, so any larger S or G
  needs C3 (golden store in RAMB36) or LUTRAM FIFOs (AREA.md C3 / C4).
* Variance note: an exploratory prod build of an intermediate variant gave WNS +0.492 at 4,774 LUT
  (`logs/explore_builds.txt`), so timing differences of a few hundred ps between these builds are placement noise.

### First-light lists
Lists must be regenerated from these archives (new placement). The canary bit and the stall bit of r120b do not
carry over.

## 6. Board first-light plan for 1.20c (not run; criteria fixed here)
The base is `campaign/2026-11-28_r120b_fl/README.md`: same harness (`fl.sh`, `canoff.tcl`, `ctrl18.tcl`,
`wd_test_live.tcl`, `pins_sup`), PLAIN planting, the guard refuses columns 19-24, CTRL b18 = 0, board lock per the
board agent, a block with > 5 % VOID is invalid. **Everything placement-specific is regenerated from the r120c
archives** (`mklists.sh`): list A, the self-upset targets, `canary_pick` (r120b: 0x401B01 w12 b15, which will not
carry over), the `wd_targets` screen (r120b stall bit 0x40141E w64 b5, which will not carry over either).
1. **Sanity, r120c_test, canary OFF.** S0: bit = archive, `gpm_guard.log` PASS in the archive, list headers name
   bit + msk, maps ok. vl_validate 0 BAD; JTAG baseline 0 bits; pins_idle 120 s (0 pin alarms, wd_fires 0, unrec 0);
   idle 30 IDLE_QUIET; boot 3 x 30 s (fires 0, unrec 0); ctrl18 reads back. One more check, new for the golden
   store: **golden init completes (parity_initialized via CORE_LIVE bit 10) and 0 golden perr at idle**
   (STATUS/initdrops = 0 over 120 s). The read check is new logic.
2. **List A on r120c_test and r120c_prod**: 172/172 PASS, sham 16/16, ctrl 8/8, neg_refuse 4/4, neg_masked >= 3/4,
   0 VOID / 0 FAIL, wd = 0 drops = 0 skip = 0 in every row; JTAG attach 0 bits; prod injector readback exact = 1
   per row.
3. **Last column + bank probe (r120c_test)**: the last-column list 70/70 exact. Then the r120b step-5 singles,
   regenerated with `bank_pick.py`: 3 content frames per bottom column 40..55, 48/48 CORRECTED, nexact = nframes,
   JTAG 0 bits. On 1.20c these columns use banks 8..11 for the first time on silicon, so this is the hardware
   check of the merged fix. Any wrong write = STOP.
4. **Canary idle (r120c_test)**: candidates 20/20 -> CAN. Canary ON 600 s: passes 600 +-10 %, misses 0,
   canary_fail 0, SELF_FAULT 0, **wd_fires 0**, unrec 0, raw_d = can_raw_d; canoff + JTAG 0 bits.
5. **Watchdog key test (r120c_test)**: r118_hold A = exactly one fire <= 3.5 s, then HOLD_OK / PAUSE_OK /
   FREEZE_OK. Screen the r120c_test `wd_targets` (wd_screen 8 s, canary OFF) for the blind type (arbiter stuck or
   par-calc granted, request pending, frames flat). The protocol bit is the first such row; the rule is fixed
   now. Then `wd_test_live.tcl 3 100000 <bit>` with **canary ON and canary OFF**. **PASS = every inj row first fire
   <= 3.5 s after the stall in BOTH, and WD_UNRECOVERABLE with the SELF_FAULT pin within 20 s (ON) / 40 s (OFF);
   sham/ctrl WD_QUIET.** r120b reference: ON 2.51-2.55 s / unrec 10.6 s; OFF 2.54-2.61 s / 12.1 s.
6. **Short self-upset block (r120c_test, canary ON)**: pins_sup PINS_ARMS 6211, N 100 (60 essential / 20 control /
   10 sham / 10 ctrl), 6 s window. PASS = 0 pin/AXI/canary alarms in control/sham/ctrl, every fatal caught by a
   pin, no row with >= 4 WD fires without unrec, VOID <= 5 %, JTAG 0 bits after every fatal and at the end.

STOP: false alarm at idle or in sham/ctrl, any WD fire during list A / canary idle, JTAG residue, MISCORRECTED,
any golden perr at idle.

## 7. Files
RTL: `rtl/modules/golden_parity_mem/golden_parity_mem.vhd`, `rtl/modules/mem_blocks/pchk_dualportmem.vhd`.
Benches: `sim/gpm_bank_tb/{gpm_equiv_tb.vhd, run_equiv.sh, run_netlist.sh, build_unisim.sh, repro/}`.
Build: `vivado/{gpm_guard.tcl, gpm_guard_selftest.tcl, r120c_builds.sh, r120c_build.sh, r120c_build.tcl}`.
Logs: `logs/` (step1_iso_merge, gate_level_final + S2/S4 logs, explore_builds, gpm_guard_selftest, div_repro,
matrix, core_tb_*.log.xz, sections_16_17_18, alg_regress, axi_tb). BANK.md, AREA.md and the thesis were not edited.
Rerun: `cd sim/gpm_bank_tb; ./build_unisim.sh; ./run_equiv.sh 2; ./run_equiv.sh 4`; gate level: OOC netlist
(`gpm_iso.tcl` or `/tmp/r120c_iso/v2/iso2.tcl`-style) then `SUBG=4 ./run_netlist.sh netlist_S4.vhd unisim_lib`.
