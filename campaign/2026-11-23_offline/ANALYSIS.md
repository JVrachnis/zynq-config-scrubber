# Offline analysis of the night-run self-upset bits (2026-11-23)

Read-only, no board. Answers the six questions left open by `campaign/2026-09-01_validation/FINDINGS.md`
§16.1 / §18.6 / §19. Every statement is tagged **[proved]** (follows from files, reproducible with the
scripts here), **[inferred]** (reasoned from proved facts, alternatives stated) or **[unverified]**.

## 0. Headline results

1. **The `.ebd` reading in `vivado/selfupset_ebd.py` is off by exactly one frame.** The `.ebd` carries one
   leading pad frame (101 words) that the `.ll` offsets do not; the script indexes it without that pad, so
   "essential(F)" in the script is really essential(F-1). Corrected, `0x401405 w66 b3` **is essential** in
   prod; there is no EBD mystery. [proved, three independent ways, §2]
2. Consequence: all three `selfupset_targets*.tcl.out` lists are shifted by one frame (≈81 % of their
   "essential" entries are truly essential, ≈5-9 % of the "control" entries are), and **the test list was
   built from the 3-Sep matrix `S2G64.bit`, not from `night_test.bit`** - against the bitstream that was on
   the board it is close to a random sample. [proved, §6]
3. Every directed bit of §19.2 is a **select bit of an interconnect (INT) routing mux that is in use in
   exactly the build where it is fatal**, and unused in the builds where it is harmless. [proved, §3]
4. FAR column 42 is **not** near the ICAP. It is `INT_L_X18`, the interconnect column of the middle BRAM
   column (`RAMB18_X1Y*`). ICAPE2 (`ICAP_X0Y1`) and FRAME_ECCE2 sit in `CFG_CENTER_MID_X67Y32`, FAR column
   34, bottom half. The column-42 hot spot is the scrubber's parity-memory read/write data, not the ICAP
   bus. [proved, §4]
5. The two universal non-landers are positions Vivado's own readback mask (`.msk`) excludes and that are 0
   in all 14 bitstreams in the repo: not configuration memory cells. [proved for mask/values, §5]
6. `0x401405 w66 b3` (prod) shorts a second, live net onto a routed adder-operand net that sits one
   carry + one LUT level in front of the ICAP write-data register (`ICAP I7`): the FINDINGS hypothesis
   "ICAP data bus" is right in substance, one logic level upstream. [proved physically; function inferred, §3.1]

## 1. What exists, what does not, and method

**Inputs actually available** (the brief assumed more):

| item | test | prod | s4g64 |
|---|---|---|---|
| bitstream | `bitstream/night_test.bit` | `bitstream/night_prod.bit` | `bitstream/night_s4g64.bit` |
| routed `.dcp` | **none** | **none** | `vivado/scrubber2025/scrubber2025.runs/impl_1/*_routed.dcp` (4 Sep 07:48; its bitstream body is byte-identical to `night_s4g64.bit`) |
| `.ll` / `.ebd` | gone (`/tmp/selfupset`, `/tmp/map_*` did not survive) | gone | regenerated here from the dcp copy |
| target list | `vivado/selfupset_targets.tcl.out` | `..._prod.tcl.out` | `..._s4g64.tcl.out` |

`map_build.sh` wrote its outputs to `/tmp` and each build overwrote `impl_1`; only the last one (s4g64)
survives. A scratch rebuild of prod/test (copy of the project + `git archive HEAD` RTL, accepted only on a
byte-identical bitstream) was prepared as `scratch_rebuild.sh` but **was not run: the permission system
refused it**, consistent with "builds belong to another agent". The copy it would have used is still at
`/tmp/offline_1123/repo` (scratch, harmless). The impl_1 checkpoint was copied to
`/tmp/offline_1123/s4g64_routed.dcp` before the concurrent ILA builds could overwrite it
(md5 `cd2fdf25c2e7cc9884478a2703bce7c8`).

**Method.** Because two of three builds have no checkpoint, the bitstreams themselves were decoded:

* `bitdec.py` - parses a `.bit`, walks the FDRI stream with the part's column table and returns
  `{FAR: 101 words}`; maps (FAR, word, bit) to tile + tile-relative bit with the prjxray database
  (`github.com/f4pga/prjxray-db`, `zynq7/`, cloned to `/tmp/offline_1123/prjxray-db`; public data, nothing
  about the project was sent anywhere) and decodes tile features (pips).
* `trace.py` - builds routing nodes from prjxray `tileconn.json`, adds every enabled INT pip of a build and
  the bit-less pass-through pips, and follows any wire to its driving site pin and its sink site pins.
* `dump_checkpoint.tcl`, `dump_pins.tcl` - Vivado batch on the **copy** of the s4g64 checkpoint, in
  `/tmp/offline_1123/s4`: `.ll/.ebd/.msk`, nets→pips, cells→sites, site pins, leaf pins.

**Validation of the decoder** (`validate.py`, `validate.out`) [proved]: of the 76,099 INT pips decoded from
`night_s4g64.bit`, 76,098 are pips Vivado reports for routed nets of that design; **zero** decoded pips are
absent from Vivado's list. Vivado lists 84,951; the 8,852 not decoded are bit-less pips (BYP_ALT→BYP_BOUNCE,
FAN_ALT→FAN_BOUNCE, VCC ties) and global-clock pips, which have no select bits in INT frames. Net names
returned by the tracer for s4g64 match Vivado's (§3). The project's FAR convention (injected FAR) is the
physical FAR: every directed bit decodes to a mux that is used in precisely the failing build.

**FAR geometry of this part** [proved, prjxray tilegrid, consistent with FINDINGS §12.2]: tiles exist only in
FAR columns 18-27 and 34-55 (the "never injectable" 0-17 and 28-33 have no PL tiles). Words 0-49 = tile rows
Y0-Y24 of the half (2 words per INT/CLB tile), **word 50 = HCLK row**, words 51-100 = Y25-Y49. Columns of
interest: 22 = BRAM_L_X4 + INT_L_X4; 25 = DSP; 26 = CLBLM_L_X8; **34 = INT_L_X10 + CFG_CENTER_MID (bottom) /
XADC (top)**; 38 = CLBLM_L_X14; 39 = clock spine; 40 = CLBLL_L_X16 (SLICE_X22/23); **42 = BRAM_L_X18 +
INT_L_X18 (RAMB18_X1)**; 43 = CLBLL_R_X19 (SLICE_X26/27); 49 = BRAM_R_X25. In every column minors 0-25 are
interconnect (INT) frames; minors 26+ are the CLB/BRAM/DSP/CFG block's own bits.

## 2. Q1b - why the essential-bits file "missed" `0x401405 w66 b3`: it did not

Three independent proofs that the `.ebd` must be read one frame later than `selfupset_ebd.py` does:

1. `ebd_align.py` (s4g64 `.ebd` regenerated from the checkpoint, vs `night_s4g64.bit`): share of the
   bitstream's 1-bits that fall on essential bits, as a function of the word shift between `.ebd` index and
   bitstream word index: **+101 words → 95.6 %**, 0 → 80.9 %, +202 → 77.0 %, -101 → 71.8 %. The `.ll` frame
   offsets equal `far_sequence_index × 3232` exactly (843 anchors, no exception), i.e. the `.ll` has no
   leading pad and the `.ebd` has one.
2. `ebd_check.py` with the +101 shift: **all 714,647 select bits of used INT muxes are essential (193,298
   set + 521,349 unset, 100.0 %, no exception)** and 98.5 % of all 1-bits are essential. With the script's
   shift 0 the same figures are 83.2 % / 75.4 % / 83.4 %.
3. `list_vs_bit.py`: each target list, re-read as "entry (F+1, w, b) means bit (w, b) of frame F is
   essential", covers **100.0 %** of the 1-bits of its own bitstream in the listed columns (prod list vs
   `night_prod.bit`, s4g64 list vs `night_s4g64.bit`); as written only 85 %.

So, on INT frames, **Vivado's essential bits = every select bit (set or not) of every routing mux that
carries a net** [proved on s4g64]. That definition covers exactly the failure mode found here (an unset
select bit of a used mux turning on and shorting a second wire in).

Corrected flags (`list_analysis.py`, last block; prod/test rebuilt from the lists themselves, s4g64 from the
regenerated `.ebd`):

| bit | build | script said | corrected | mux used in that build? |
|---|---|---|---|---|
| `0x401405 w66 b3` | prod | non-essential | **essential** | yes |
| `0x401405 w66 b3` | s4g64 | essential | non-essential | no |
| `0x400D16 w34 b11` | s4g64 | essential | essential | yes |
| `0x001508 w24 b13` | s4g64 | (column not listed) | essential | yes |
| `0x40150E w41 b5`, `0x40150F w41 b5`, `0x40158E w41 b5`, `0x40150E w44 b11` | s4g64 | - | essential | yes (other nets) |
| `0x40150E w65 b3`, `w20 b3` | s4g64 | - | non-essential | no |

For prod, columns 42/43 are not in the list (see §6), so the flags of the `0x40150E/0F/8E` bits cannot be
rebuilt; by the rule above they are essential, since all are select bits of used muxes [inferred from the
s4g64 rule]. FINDINGS' "`.ebd` marks `0x40158E w41 b5` essential" was read from the neighbouring frame and
is right only by coincidence.

The two explanations offered in FINDINGS §19.1 ("the mask misses config-interface routing" / "offset
arithmetic for that column is off") resolve to the second, but for **every** column, not just column 40.
None of the other candidate explanations (HCLK bits, word 50, contention pips outside the mask) is needed.

## 3. Q1a / Q3 - what each directed bit is

`flip.py` → `flip.out` (bit value and mux state per build), `report.py` → `report.out` (nets). All decoded
facts below are [proved]; "function" is [inferred] unless a Vivado net name is given (s4g64 only).
Two mechanisms occur:

* **short** (bit 0→1): a used two-level routing mux gets a second select bit, so a second source wire is
  connected to the mux node in parallel with the intended one;
* **open** (bit 1→0): one of the two select bits of the only selected source is cleared; the mux output is
  no longer driven by the net.

| build | bit | tile, mux | before → after | victim net (driver → sinks below the mux) | added wire | observed |
|---|---|---|---|---|---|---|
| prod | `0x401405 w66 b3` | INT_L_X16Y32 `WW4BEG2` | `LOGIC_OUTS_L20` → + `NN6END2` (short) | SLICE_X22Y32/AMUX → SLICE_X15Y32/C4, /CX, SLICE_X15Y33/B3 | live 65-sink net from SLICE_X24Y21/AMUX to `DIBDI13` of the RAMB18s (parity-memory write data, bit 13) | BLIND 23/23 |
| prod | `0x40150E w41 b5` | INT_L_X18Y20 `EL1BEG1` | `LOGIC_OUTS_L2` → none (open) | RAMB18_X1Y8/DO10 → 3 sinks (SLICE_X28Y20/B3 ...) | - | BLIND 42/63 |
| prod | `0x40150F w41 b5` | same mux | + `SE2END2` (short) | same BRAM output net | live 65-sink net from SLICE_X24Y22/BQ to `DIADI14` of the RAMB18s (write data, bit 14) | loops (§19.1) |
| prod | `0x40158E w41 b5` | INT_R_X19Y20 `EL1BEG1` | `LOGIC_OUTS14` → + `LOGIC_OUTS10` (short) | SLICE_X26Y20/C → SLICE_X31Y19/B1 | output of LUT SLICE_X27Y20/C (not otherwise routed) | BLIND 45/63 |
| prod | `0x40150E w65 b3` | INT_L_X18Y32 `WR1BEG1` | `NE6END0` → + `LOGIC_OUTS_L4` (short) | SLICE_X23Y28/CMUX → SLICE_X24Y31/B4 | RAMB18_X1Y12/DO23 (live BRAM read-data bit) | loops |
| prod | `0x40150E w20 b3` | INT_L_X18Y10 `WR1BEG1` | `LOGIC_OUTS_L8` → none (open) | RAMB18_X1Y4/DO0 → SLICE_X27Y11/D1, X27Y12/A5 | - | loops |
| test | `0x40150E w44 b11` (v93) | INT_L_X18Y22 `ER1BEG1` | `LOGIC_OUTS_L8` → none (open) | RAMB18_X1Y8/DO7 → SLICE_X27Y22/C6, /D6 | - | BLIND 36/68 |
| s4g64 | `0x400D16 w34 b11` | INT_L_X8Y17 `IMUX_L17` | `LOGIC_OUTS_L4` → + `LOGIC_OUTS_L8`, `L18`, `GFAN0` (short, 3 extra) | `scrubber/algorithm/icap_if/frame_buffer/dpram_data_count_reg[1]` (SLICE_X10Y17/AQ → own slice B3) | two unrouted slice outputs of SLICE_X11Y17 and an idle GFAN | DEAD 23/23 |
| s4g64 | `0x001508 w24 b13` | INT_L_X18Y62 `WL1BEG_N3` | `LOGIC_OUTS_L0` → + `LOGIC_OUTS_L22` (short) | `scrubber/golden_par_mem/subgroup_mems_g[1].top_mems_g[0].row_mems_g[4].col_mems/...rd_data...[15]` (RAMB18_X1Y24/DO15 → 2 LUT inputs) | bit `[31]` of the same memory's read data | fatal 11/63 |

In the other two builds each of these bits sits in an unused mux, or in a mux carrying a different net with
a different select pattern (`flip.out`) - which is why each bit is fatal in one placement only.

### 3.1 `0x401405 w66 b3` in prod, in detail

* [proved] The victim branch ends at
  SLICE_X15Y32 (carry-chain slice: `C4` LUT input and `CX` carry input) and SLICE_X15Y33/B3. In that slice
  the carry output `CMUX` (the sum bit at the victim's position) feeds LUT A (`A5`), whose flip-flop `AQ`
  drives **`ICAP_X0Y1/I7`**, and the carry continues into SLICE_X15Y33. The neighbouring LUT D of the slice
  (not downstream of the victim, but showing what the slice belongs to) fans out to the slices holding the
  registers of ICAP `I6, I12, I21, I25, I29` (`explore2.py prod SLICE_X15Y32 SLICE_X14Y31`). The source,
  SLICE_X22Y32/AMUX, is itself a carry-chain output (CIN/COUT chained to Y31/Y33).
* [inferred, medium-high confidence] The victim is therefore an operand bit of an adder in the ICAP
  controller's command/write-data path (in s4g64 the registers on the ICAP I pins are
  `scrubber/icap_ctrl/icap_wrdata_reg[*]`, `icap_csn_reg`, `icap_rd_wrn_i_reg`; same RTL). A corrupted
  command word (FAR or read length) explains everything `11_loop401405.log` shows: whole-frame readback of
  `0xFFFFFFDB`-like garbage, nonsense FAR, 36 re-captures per 800 ms, soft reset ineffective (the
  configuration bit is still flipped), only re-programming cures it. Which RTL signal it is cannot be named
  without a prod checkpoint.
* [inferred] The second wire is a high-fan-out, constantly toggling data bit, so the short is active
  whenever the two nets disagree - consistent with the deterministic 23/23. It may also disturb the
  aggressor's local branch (`RAMB18_X1Y12/DIBDI13`) [unverified: electrical].
* Neighbour check: `11_loop401405.log` phase D found bits 2 and 4 of the same word, words 65/67 and frames
  `0x401404/06` clean; they are other select bits that do not complete a second source for this mux, or
  belong to other muxes [consistent, not individually decoded].

### 3.2 Why some bits are stochastic [inferred]

The deterministic ones (`0x401405`, `0x400D16`) corrupt control/arithmetic that is exercised every scan.
The ≈50-70 % ones are single read-data bits of a parity memory, opened or shorted: the fault is visible
only when the affected word's true value differs from what the broken net presents, so the outcome depends
on memory contents and on the 2.5 s observation window. What an opened mux output reads as (held high by
the mux's keeper is the usual 7-series behaviour) is [unverified] here.


## 4. Q2 - frame `0x40150E` / FAR column 42

* [proved] Column 42 = `BRAM_L_X18` + `INT_L_X18`: the interconnect column through which every pin of
  `RAMB18_X1Y0..Y39` / `RAMB36_X1Y*` enters and leaves the fabric. It has no flip-flops, hence no `.ll`
  anchors, hence "no FF bits" in the notes. Minor 14 (and 15) holds the column-select bits shared by the
  first-hop muxes fed from `LOGIC_OUTS` - in this column those are the **BRAM data outputs** - which is why
  the hot bits cluster in `0x40150E/0F`: `14_37`→`EL1BEG1`, `14_03`→`WR1BEG1`, `14_11`→`ER1BEG1`.
* [proved] ICAPE2 = `ICAP_X0Y1`, FRAME_ECCE2 = `FRAME_ECC_X0Y0`, both in `CFG_CENTER_MID_X67Y32`: FAR
  column 34, bottom half, fixed on the part (also BSCAN, STARTUP, USR_ACCESS, CAPTURE). All ICAP/FRAME_ECC
  pins connect through `INT_L_X10` (column 34 minors 0-25). Column 42 is 8 FAR columns east of it, with CLB
  columns 35-38, the clock spine 39 and CLB columns 40-41 in between.
* [proved] Where the ICAP nets run (`icap_{test,prod,s4g64}.out`, bitstream trace; s4g64 names from the
  checkpoint: `scrubber/icap_ctrl/icap_wrdata_reg[*]`, `icap_csn_reg`, `icap_rd_wrn_i_reg`):
  * s4g64: drivers at SLICE_X7-X14 (INT X5-X11), nothing near column 42;
  * prod: drivers at SLICE_X13-X17, Y31-35 (INT X9-X12), except `RDWRB` from SLICE_X23Y33, routed through
    INT_L_X14/X16 (FAR columns 38/40); nothing in column 42;
  * test: the I-bus registers are placed far from the ICAP, at SLICE_X21-X35 (FAR columns 40-51), `CSIB`
    from SLICE_X22Y37, `RDWRB` from SLICE_X31Y41; the routes run through INT X11-X24 and **one bit, `I27`
    (from SLICE_X34Y37), has a pip in INT_L_X18**. So in the test build one ICAP data bit does cross column
    42, but the test hot bit (v93) is not on it: it is a BRAM read-data bit (§3).
* What crosses column 42:
  * s4g64 [proved, Vivado names, `s4_struct.out`]: bottom half 1,219 signal nets - 839 `golden_par_mem`,
    104 `syndr_handler`, 86 `algorithm`, 42 `calc_par_mem`, 13 `par_calculator`, the rest single bits of
    `alg_word_rd_data` / `inject_data_out`; top half 393 nets - 377 `golden_par_mem`, 13 `syndr_handler`.
    of the 28 RAMB18_X1 sites in use 25 are golden-parity memories, plus `calc_par_mem`, `algorithm/icap_if/frame_buffer`
    (X1Y8/X1Y9) and `syndr_handler/fifo` (X1Y18).
  * prod / test [proved, bitstream]: 2,773 / 2,749 of the 8,600 INT muxes of the bottom half of the column
    are in use (32 %, the densest scrubber column; base rate of the scrubber columns 26-30 %), about 60 % of
    them BRAM-pin muxes; top half unused. The failing nets are read-data bits of `RAMB18_X1Y4`, `X1Y8`,
    `X1Y12` and the two 65-sink write-data nets feeding `DIADI14` / `DIBDI13` of the whole column.
    Which memory instance sits at those sites cannot be read from the bitstream: all scrubber RAMB18s share
    two configuration signatures (tried, discarded). In s4g64 64 of the 73 RAMB18s are golden-parity
    memories and `X1Y8/9` are `calc_par_mem` / `frame_buffer` [not transferable to prod/test].
* [inferred, high confidence] The column-42 "loop" is therefore the parity path, not the ICAP: a read-data
  (or write-data) bit of a golden / calculated parity memory is opened or shorted, the parity comparison
  fails for every frame whose word disagrees with the broken bit, and the scrubber re-captures forever
  (§19.1: after a soft reset in that state "frames read back massively rewritten" - the corrector acts on
  false syndromes, so this class is the dangerous one).
* Correction to §19.1: frame `0x40150E` is hot in **prod and test**; the s4g64 hot bit is `0x001508`, the
  same INT column in the **top** half (s4g64 is the only build using the top half). What is common to the
  three placements is the column, i.e. the RAMB18_X1 interface.

## 5. Q4 - the two vectors that fail 11/11

`nonlanders.py` → `nonlanders.out`.

| vector | tile | value in 14 bitstreams of the repo | Vivado readback mask (`.msk`, s4g64) | known feature (prjxray) |
|---|---|---|---|---|
| `0x40111B w33 b27` | CFG_CENTER_MID_X67Y32, frame 27 of column 34 | 0 in all | **masked** | none |
| `0x001308 w50 b18` | HCLK_L_X79Y78 (word 50 of top column 38, minor 8) | 0 in all | **masked** | none |

* [proved] Column 34 minors 26-29 are the CFG_CENTER block's own frames: 2,962 of 3,232 bits are masked in
  minors 26/27 and all 3,232 in minors 28/29; only 12 bits per frame are ever 1. The other landcheck
  non-landers (`0x40111B w47 b13`, `0x40111A w47 b12`, `0x40111B w33 b3`) are masked too, while the control
  that landed (`0x40110E w48 b3`) is an unmasked INT bit of the same column.
* [proved] Word 50: bits [12:0] are set in ≈1,900 of the block-0 frames (the frame ECC; bit 13 is never
  set), confirming "ECC in word 50 [12:0]" on this part. Bits [31:14] are HCLK-row configuration. In column
  38 they are used only in minors 0-5 (clock-buffer enables/leaf muxes); for minors ≥ 6 the mask is
  `0xFFFFC000` and no bitstream ever sets them. `w50 b18` of minor 8 is one of those.
* `word50.log` (3 Sep) already showed that word-50 bits which exist (the ECC bits, and bits 13/20/31 of the
  frame tested there) land and are corrected, so the scrubber has no word-50 blind spot as such.
* **Label.** "Undetectable by construction" is misleading. The evidence says these positions are not
  writable configuration cells (injection does not stick, readback constant 0, Vivado masks them): they are
  **non-injectable / not upset sites**, so nothing is missed. Proposed wording: "2 of the 150 vectors
  address unimplemented (readback-masked) positions; valid vectors 148". [mask and values proved; "no
  physical cell" inferred - the mask also covers dynamic bits, but dynamic bits would accept a write.]
* Practical: filter campaign vectors with the `.msk` (or: minor ≥ 26 in columns 34/39/54, and
  word 50 bits ≥ 14 in minors ≥ 6) when generating lists.

## 6. Q5 - prod 11.9 % vs test 4 % fatal: placement or list purity?

`list_analysis.py`, `list_vs_bit.py`, `q5.py` (+ `.out`).

Facts [proved]:

1. **Composition is the same.** Test and prod lists cover the identical 13 bottom columns (19, 20, 21, 23,
   24, 26, 27, 35-38, 40, 41), ≈61 % INT frames / ≈39 % CLB frames; s4g64 adds 17 top columns. The
   FINDINGS explanation "prod's scrubber columns are purer" is not what differs.
2. **All lists are one frame off** (§2): 81.4 % / 82.2 % / 80.7 % of the "essential" entries are truly
   essential in the list's source build - the same dilution for all three.
3. **The test list is from another build.** It matches `campaign/2026-09-03_matrix/S2G64/S2G64.bit` at
   100.0 % and `night_test.bit` at 57 % (chance level; prod list vs night_prod 100 %, s4g64 list vs
   night_s4g64 100 %). `night_test.bit` and the matrix `S2G64.bit` differ in placement.
4. **No list contains the BRAM/DSP/clock/CFG interconnect columns** (22, 25, 34, 39, 42, 46, 49): the
   script only takes columns with flip-flop anchors. The column-42 class of §4 is absent from every
   supervised run; all three fatal rates under-count it.
5. `05` and `05b` are the **same 200 targets in the same order** (fixed seed): "402 trials" is 200 targets
   twice. Reproducible fatals: 4 targets (2 DEAD at 65 ms, 2 BLIND) = 2.0 %; another 8 DEADs occurred in
   one run only (7 in `05`, 1 in `05b`), all with late alarms (0.45-2.4 s) and four of them on bits of
   unused muxes of `night_test` - not attributable to the injected bit.

Build-independent yardstick (INT-frame trials classified by decoding the bitstream that was on the board):

| build | trials | bit in a USED mux: n, fatal | bit in an UNUSED mux: n, fatal | CLB-frame bits: n, fatal |
|---|---|---|---|---|
| test (05+05b) | 400 (200 unique) | 98, 4 (4.1 %; 2 unique bits) | 140, 4 (2.9 %, none reproducible) | 156, 8 (5.1 %) |
| prod (05c) | 200 | 88, **16 (18.2 %)** | 21, 0 | 90, 8 (8.9 %) |
| s4g64 (05d) | 200 | 88, 9 (10.2 %) | 34, 0 | 76, 5 (6.6 %) |

Only 40 % of the test run's INT trials hit a used mux, against 81 % (prod) and 72 % (s4g64); the base rate
for a random INT select bit in these columns is 26-30 %.

Answer:

* **List purity explains a large part, but not in the way FINDINGS assumed**: the test number is diluted
  about two-fold because its list belongs to a different placement [proved]; §18.6's 3.8 % has the same
  defect (acknowledged there for the ILA build).
* **A build difference remains** [inferred, weak statistics]: per used-mux hit prod is 16/88 against test
  2/49 unique (Fisher two-sided p = 0.02) and s4g64 9/88 (p = 0.19); overall prod 24/200 vs s4g64 14/200
  has p = 0.12. Prod being worse than test is likely real; prod vs s4g64 is not established. Whether the
  cause is placement or the `TEST_MODE_G` logic itself cannot be separated offline.
* The comparable numbers today are: **prod 12 %, s4g64 7 %, test not measured** (2 % reproducible on a
  mismatched list is a lower bound). A fair measurement needs lists rebuilt with the corrected offset from
  each build's own `.ebd`, including the anchor-less columns.


## 7. Q6 - mitigation proposals (nothing applied)

What the evidence says about the problem: the fatal bits are single select bits of routing muxes on nets
that are **single points of the scrubber's two data paths** - (A) the ICAP command/write-data path and (B)
the parity-memory read/write data path. Flip-flop TMR does not cover them (the net between the voter and
the sink is still one wire). In a real beam the hit is uniform over all used muxes, so moving logic between
columns only moves the hot spot; what helps is fewer/shorter single-point nets, and detecting the two
failure signatures fast.

Tooling / measurement (cheap, should precede any RTL change):

1. `selfupset_ebd.py`: index the `.ebd` at `off//32 + 101` (one leading pad frame). Assert it: ≥ 98 % of
   the bitstream's 1-bits must be essential (`ebd_align.py` does this check).
2. Derive frame offsets from the FAR sequence (`bitdec.far_sequence()`), not from `.ll` anchors, so that the
   anchor-less interconnect columns 22, 25, 34, 39, 42 (and 46, 49 in the top half) are in the lists. These
   are exactly the BRAM-interface and ICAP-interface columns.
3. Build each list from the `.ebd` of the bitstream that will be on the board; `list_vs_bit.py` verifies the
   pairing (100 % when right, ≈55 % when wrong). Regenerate the test list from `night_test`.
4. `map_build.sh` / `build_night.sh`: keep `*_routed.dcp`, `.ll`, `.ebd`, `.msk` per build next to the
   `.bit` (not in `/tmp`, not only in `impl_1`). Without them prod/test nets cannot be named.
5. Filter campaign vectors with the `.msk` (drops the two non-landers and their class).
6. Re-run the supervised self-upset on all three builds with corrected lists and different seeds per run;
   report fatal rate per resource class (used INT mux / CLB) so builds can be compared.

Detection (RTL, turns BLIND into a millisecond alarm):

7. **Capture-storm self-check** (already open item 1 of §19.6) - now with a physical justification: both
   loop mechanisms (broken ICAP command word; broken parity-memory data bit) produce tens of captures per
   scan (36 per 800 ms observed). "More than N captures in one scan, or the same FAR captured twice in a
   row after a correction" ⇒ self-fault flag and stop correcting. Stopping matters: §19.1 saw frames
   "massively rewritten" in this state.
8. **Readback plausibility on path A**: after issuing a readback, check something the device returns
   independently of frame data - e.g. the FRAME_ECCE2 `FAR` output against the FAR just commanded (those
   nets exist and are routed to scrubber logic: `FRAME_ECC_X0Y0/FAR*`, checked in the prod bitstream), or read the FAR/STAT
   register back once per scan. A mismatch is an ICAP-path fault, not an upset: flag, do not correct.
9. **Use the parity that already protects the golden store on path B** (§17.2 byte parity): a broken
   read-data bit produces parity errors on the memory word. Make a golden-store parity error veto the
   capture/correction and count towards the self-fault flag, rather than being handled as an upset in the
   scanned frame. [needs an RTL check of what `pchk_dualportmem` currently does with its error flag]

Exposure reduction (constraints; reduce the number of essential routing bits, do not eliminate them):

10. **Pblock/LOC the ICAP interface next to the ICAP**: `scrubber/icap_ctrl/icap_wrdata_reg[*]`,
    `icap_csn_reg`, `icap_rd_wrn_i_reg` and the registers capturing ICAP `O[*]`, into the CLB columns
    adjacent to `INT_L_X10` (SLICE_X12-X17, Y16-Y36 - where prod already puts most of them). Test puts
    them at SLICE_X21-X35 (up to 14 INT columns of single-point routing per bit) and prod routes `RDWRB`
    from SLICE_X23. A companion pblock for the adder/mux cone feeding `icap_wrdata` (the §3.1 victim) keeps
    that cone short as well.
11. **Do not try to keep nets out of column 42 with a pblock** - it is the BRAM's own interface column;
    excluding it means not using RAMB18_X1, and the same exposure reappears at RAMB18_X0 (column 22) or X2
    (column 49). What does reduce path-B exposure is using fewer memory bits un-checked: any read-data bit
    that is consumed without passing a parity/duplicate check is a single point.
12. **Split the high-fan-out parity write-data bus**: in prod two of the six loop bits are shorts onto the
    65-sink nets that feed `DIADI14` / `DIBDI13` of every parity memory (SLICE_X24Y22/BQ, SLICE_X24Y21/AMUX
    as sources). Such nets pass hundreds of muxes next to other scrubber nets. `MAX_FANOUT` ≈ 16 on the
    write-data register (or one register copy per BRAM column) shortens each copy and confines a short to
    one group of memories. [benefit is geometric, not measured]
13. **Duplicate-and-compare the ICAP command word** (FAR / word count adder of §3.1): two copies of the
    adder with separate routing, compare before the write strobe; a mismatch raises the self-fault flag.
    This covers the deterministic `0x401405` class at the cost of one adder.
14. s4g64 `0x400D16` (`frame_buffer/dpram_data_count_reg[1]`, DEAD): a stalled handshake counter is already
    alarmed in 66 ms by the heartbeat; no further action proposed beyond the supervisor.

## 8. Where this contradicts or corrects FINDINGS

| FINDINGS | this analysis |
|---|---|
| §19.1 "`.ebd` marks ... `0x401405 w66 b3` *non-essential*" (open item 2) | It is essential. `selfupset_ebd.py` reads the `.ebd` one frame early. |
| §16.1 / §17 / §18.6 / §19.2 "essential bits of the scrubber's fabric", control arm "non-essential" | Lists are shifted one frame: ≈81 % of "essential" targets are essential, 5-9 % of "controls" are. Percentages quoted per essential-bit hit are diluted by ≈0.8; §18.6's "control arm's one BLIND" needs no special explanation. |
| §19.2 "Test 402 trials: fatal 4.0 %" | 200 distinct targets run twice; list built from the 3-Sep matrix S2G64 build, not `night_test`; 2.0 % reproducible, the rest not attributable. Not comparable with prod/s4g64. |
| §19.2 "prod's ... 'scrubber columns' are purer" | Same 13 columns and same class mix as the test list; the difference is the list/bitstream mismatch on the test side plus a residual build effect (p ≈ 0.02). |
| §19.1 "`0x40150E` ... a self-upset hot spot in all three placements"; item 3 "(ICAP data bus?)" | Column 42 is the RAMB18_X1 interconnect; the hot nets are parity-memory data bits. s4g64's bit is in the top-half frame `0x001508`, not `0x40150E`. ICAP is in column 34. |
| §19.1 "`0x401405` ... routing upsets in the scrubber's own readback/parity path" | Routing upset, yes; path is the ICAP write-data/command adder (feeds `ICAP I7` register), not parity. |
| §19.1 the two 11/11 vectors are "injector-side non-landers" | Agreed that they never land; cause is the target (readback-masked, never-set positions), not the injector. |
| §16.1 "two DEADs ... word 45 - the clock-row region" | Word 45 is tile row Y22; the HCLK row is word 50 only. [geometry proved; those two trials not re-analysed] |
| §19.1 column attributions (40 = SLICE_X22/23, 42 interconnect-only, 43 = SLICE_X26/27, 26) | Confirmed. |

## 9. Reproduction, files, limits

```
cd campaign/2026-11-23_offline
git clone --depth 1 --filter=blob:none --sparse https://github.com/f4pga/prjxray-db /tmp/offline_1123/prjxray-db \
   && (cd /tmp/offline_1123/prjxray-db && git sparse-checkout set zynq7)        # or XRAYDB=<path>/zynq7
python3 flip.py            > flip.out          # bit -> tile/mux, before/after, all builds
python3 report.py          > report.out        # nets through each directed bit
python3 icap_pins.py prod  > icap_prod.out     # (test, s4g64 likewise)
python3 explore2.py prod SLICE_X15Y32 SLICE_X14Y31
python3 nonlanders.py      > nonlanders.out
python3 list_analysis.py   > list_analysis.out ; python3 list_vs_bit.py > list_vs_bit.out ; python3 q5.py > q5.out
# needs the s4g64 checkpoint dump in /tmp/offline_1123/s4 (vivado -mode batch -source dump_checkpoint.tcl ; dump_pins.tcl):
python3 ebd_align.py ; python3 ebd_check.py > ebd_check.out ; python3 validate.py > validate.out ; python3 s4_struct.py > s4_struct.out
```

Vivado was run twice, batch, on the checkpoint copy only (`dump_checkpoint.tcl`, `dump_pins.tcl`; logs in
`/tmp/offline_1123/s4`). No file outside this directory and `/tmp/offline_1123` was written; no git
operation other than `git archive`/`git show` (read-only) was issued; the board was not touched.
`scratch_rebuild.sh` is included as a proposal only and was **not executed**.

Limits:

* prod and test have no checkpoint: their nets are identified physically (site pins), not by name. Function
  statements for them are inferences from structure and from the s4g64 netlist of the same RTL.
* The prjxray database is third-party; it was validated here only for INT pips (§1) and tile addressing.
  CFG_CENTER / HCLK statements rest on the `.msk`, the 14 bitstreams and the landcheck log, not on prjxray.
* Electrical behaviour of a mux with two enabled sources or none (who wins, keeper level, disturbance of
  the aggressor net) is not derivable from files: [unverified] wherever it is used above.
* `/tmp/offline_1123` (database, checkpoint copy, dumps, the unused project copy) is scratch and will not
  survive a reboot; the `.out` files here hold the results.
