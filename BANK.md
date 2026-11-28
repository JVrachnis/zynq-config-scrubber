# BANK.md - golden parity memory: 8 of 12 banks per set (AREA.md section 0)

Branch `investigate/bank` (from `fix/r120` 71e70b5). Offline only: no board, Vivado batch under
`nice -n 19`, maxThreads 2. Evidence files: `sim/gpm_bank_tb/` (bench, scripts) and
`sim/gpm_bank_tb/logs/`.

## Verdict

**Real defect, introduced by Vivado synthesis, not by the RTL. Latent (benign) on the xc7z010 today.**

* The RTL is correct: it generates 12 banks per (subgroup, half) and maps column c to bank c/5,
  offset c mod 5. GHDL simulates it correctly (unit bench, every slot, S2 and S4).
* Vivado 2025.2 sizes the quotient of `conv_integer(col_wr_addr) / frames_per_mem` (a 6-bit column
  divided by 5, values 0..12) as **3 bits** instead of 4. The elaborated design (`synth_design -rtl`)
  already shows it: all 48 banks are elaborated, the target `col_mem_wr_sel` has 4 bits, and the
  quotient net `col_mem_wr_sel0` has only `[2:0]`. The fourth select bit is therefore always 0. Banks 8..11 are never
  written, so they are constant and Vivado prunes them legitimately. Their hierarchy disappears,
  and no "removed RAM" message appears. The read select is truncated the same way.
* So the hardware computes bank = (col/5) mod 8, exactly as AREA.md decoded it. Columns 40..55
  share storage with columns 0..15. This is not a legitimate optimisation, because the hardware is
  not equivalent to the RTL. It is a synthesis/simulation mismatch, which is why no RTL bench has
  ever seen it. Every build has had it: the night builds of 2026-09 already had 39 RAMB18.

## 1. RTL (`rtl/modules/golden_parity_mem/golden_parity_mem.vhd`, pre-fix)

| item | value |
|---|---|
| generics (synth log) | cols_per_row 56, cols_per_group 1, frames_per_mem 5, S 2 (prod/test) / 4 (s4g64) |
| column field | `group_*_addr(12 downto 7)` = FAR[12:7], 6 bits (log2(56) = 6) |
| bank index | `col_mem_wr_sel : natural range 0 to (56-1)/5 = 11` (4 bits), `<= conv_integer(col)/5` |
| generate | `row_mems_g: for j in 0 to 11`, so 12 banks per set: 48 RAMB18 (S2), 96 (S4) |
| upstream | parity_calculator passes `fecc_far(25 downto 6) & "000000"`, so all FAR bits reach the module |

The RTL has no truncation, no 3-bit select and no mod-8 mapping.

## 2. Synthesis and netlist

* Routed `r120_prod` dcp (`logs/r120_prod_dcp_probe.txt`): the golden_par_mem pins carry
  FAR[7..12] and FAR[22], straight from `FRAME_ECCE2_inst/FAR[*]` through par_calculator registers.
  `col_mem_wr_sel_reg` has 3 bits and `col_mem_rd_sel_reg[0..3]` have 3 bits each.
  Evaluating the three select LUTs for every column (`logs/decode_wrsel_luts.py`) gives:
  columns 0..39 exact, columns 40..55 go to banks 0..3 instead of 8..11.
* OOC synthesis of golden_parity_mem alone (`gpm_iso.tcl`, `logs/iso_synth.txt`) reproduces this:
  pre-fix 32 RAMB18 (S2) / 64 (S4), 3-bit select. The RTL elaboration shows 48 mems and the 3-bit quotient net.
* Gate-level proof: GHDL on the Vivado funcsim netlist plus Vivado's unisim sources (`run_netlist.sh`).
  Pre-fix netlist: **96 failed slot checks**. Every read of a column c in 0..15 (both halves, both
  subgroups) returns column c+40's frame. Columns 40..55 read back correctly, because they are
  written last (`logs/netlist_pre_S2.log.xz`).

## 3. Behaviour benches

`sim/gpm_bank_tb/gpm_bank_tb.vhd` does the following:
* (A) for every subgroup and c = 0..15, bottom half, it writes column c, then c+40 with different
  contents, and reads both back.
* (B) it writes a distinct frame into all 2 x S x 56 slots and reads every slot back.

| run | result |
|---|---|
| RTL pre-fix, GHDL, S2 / S4 (`run.sh 2`, `run.sh 4`) | ALL CHECKS PASSED (the RTL is right) |
| **netlist pre-fix S2** (`run_netlist.sh`) | **FAIL: 96 slots, col c reads col c+40** |
| RTL fixed, S2 / S4 | ALL CHECKS PASSED |
| **netlist fixed S2** | **ALL CHECKS PASSED, 0 failed** (`logs/netlist_fix_S2.log.xz`) |

A core-level upset/correct test for c and c+40 was not added. The core bench simulates the RTL,
which is correct, so that test would pass before and after the fix and could not tell them apart.
Only a gate-level run discriminates.

## 4. Impact on silicon (xc7z010, current builds)

The golden init sweep is one ascending pass, top half then bottom. In each aliased pair, column c
(0..15) is written first and column c+40 last. The accumulation's first frame per subgroup
overwrites the slot, so the slot always ends up holding **column c+40's correct parity**.

* **Columns 40..55 (both halves): golden parity is correct.** Wrong golden parity for columns 40..55,
  as AREA.md feared, does not happen.
* **Top columns 0..15:** they have no frames and are not scanned, so they never use the slot.
* **Bottom columns 0..15:** their slot holds P(c+40) instead of P(c) = 0. These frames are
  all-zero, 100 % masked and hold **no memory cells**: a write does not take (harness README
  section 3.6, C11 and B2_05: 41 frames, 0 writes took). No Frame-ECC event can arise there, so the
  syndrome handler never corrects a group there, and the golden value is never consulted. The
  compare pass does compute a nonzero calc[sg] for these columns on every pass, but that value is
  only used for groups with stored entries, so it has no effect.
* **If it were ever consulted, the failure would be silent.** P(c+40) has Frame-ECC syndrome 0
  (it is a XOR of golden frames), so the D2 veto would pass. The single-frame parity correction
  would then XOR P(c+40) into the frame, which keeps a zero syndrome. Today the write does not take.
* **0x401405 / 0x40169C are not explained by this.** Both lie in columns 40/45, whose golden parity
  is correct. FINDINGS and WD_NOTES explain them physically: a routing-mux bit into the ICAP
  controller's command path, and a scan hang (watchdog blind spot). Neither is a parity
  miscorrection.
* **Why silicon never showed it.** The lists that cover columns 40..55 (for example 0x401405 col 40,
  0x40150E col 42) exercise slots whose content is correct. The only wrong slots belong to columns
  that cannot be upset. List A/B 172/172, last column 70/70 and replay 295/300 are therefore
  consistent with the defect.

**Latent risk:** the defect becomes harmful under any of these changes: a different part or
`cols_per_row` (any column at or above 40 whose alias partner holds real cells), a different
`frames_per_mem`, a changed scan or init order, or a partial golden re-init. It also makes the
documented golden-store size wrong: 8 banks per set are built, not 12.

## 5. Fix (`golden_parity_mem.vhd`, Rev. 1.20b)

The run-time `/` and `mod` are replaced by two elaboration-time constant tables, `col_bank_c` and
`col_offset_c`, indexed by the column code. They hold c/5 and c mod 5. Codes 60..63, which are
outside the device and refused by the scan filter, are clamped into the last bank. No divider is
left to size. Ports, latency and generics are unchanged.

Cost, measured by OOC synthesis of golden_parity_mem (`logs/iso_synth.txt`):

| | RAMB18 | LUT cells | FF |
|---|---|---|---|
| S2 pre-fix to fix | 32 to **48 (+16)**: design 39 to 55 of 120 | 699 to 1087 (+388) | 449 to 670 (+221) |
| S4 pre-fix to fix | 64 to **96 (+32)**: design 73 to 105 of 120 | 2110 to 3196 (+1086) | 552 to 801 (+249) |

The LUT growth is larger than AREA.md's estimate of 60-100. The stage-4 multiplexer
`mem_rd_data <= sub_*_mem_rd_data(sub)(half)` now selects 12 x 33 bits instead of 8 x 33.
AREA.md candidate B2 (select the column first, register 33 bits) would recover most of it.
Packed LUT sites in the full design are about 0.87 x cells. These are OOC numbers. Timing was not
checked (no build).

## 6. Regression (fixed RTL)

| bench | result (fixed RTL, 6e420c0) | Rev. 1.20 reference (7ca2450) |
|---|---|---|
| core_tb S2G64 geom 0 | ALL CHECKS PASSED, `AUDIT: 454 write-backs; 0 made a frame worse` | 454 / 0 |
| core_tb S2G64 geom 1 | ALL CHECKS PASSED, 459 write-backs, 0 worse | 459 / 0 |
| core_tb S4G64 geom 0 | ALL CHECKS PASSED, 460 write-backs, 0 worse | 460 / 0 |
| core_tb S4G64 geom 1 | ALL CHECKS PASSED, 467 write-backs, 0 worse | 467 / 0 |
| alg_regress | `SUMMARY: 48 passed, 0 failed, 4 known limitation (XFAIL), 1 skipped` | identical |
| sim/axi_tb | `SUMMARY canary_axi_tb: 65331 checks, 0 failed` / ALL CHECKS PASSED | identical (no golden memory in it) |

The results are identical, as expected: in RTL simulation the fix changes nothing. The core bench
models bottom columns 54/55 (geom 0) and top column 55 + bottom column 0 (geom 1), so it never
exercised the alias in any case. Logs: `sim/gpm_bank_tb/logs/regression/`.

## Files

* `rtl/modules/golden_parity_mem/golden_parity_mem.vhd`: the fix
* `sim/gpm_bank_tb/gpm_bank_tb.vhd`, `run.sh` (RTL), `run_netlist.sh` (gate level), `gpm_iso.tcl`
  (OOC synthesis and netlist), `dcp_probe*.tcl` (routed-dcp inspection)
* `sim/gpm_bank_tb/logs/`: dcp probe, LUT decode, iso synthesis, gate-level logs

Gate-level rerun: build the unisim library once in GHDL (Vivado `data/vhdl/src/unisims`:
unisim_VPKG, unisim_VCOMP, primitive/{RAMB18E1,FD*,LUT1-6,MUXF7,MUXF8,CARRY4,SRL16E,VCC,GND}),
then `vivado -mode batch -source gpm_iso.tcl -tclargs <rtl> 2` and
`./run_netlist.sh netlist_S2.vhd <unisim dir>`.
