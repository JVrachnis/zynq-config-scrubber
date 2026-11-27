# Documentation and technical-specification audit — 2026-11-23

Scope: the working tree of `feature/param-2d-hardening` as it stands today (HEAD 9573965 plus
uncommitted edits to `docs/*.tex`, two RTL files (`mark_debug` attributes only) and Vivado outputs).
Read-only: no board, no Vivado, no builds, no git writes, no edits to existing files. This file is
the only thing written.

Abbreviations: TRM = `docs/scrubber_technical_doc.tex`, TH = `docs/scrubber_thesis.tex`,
GR = `docs/scrubber_thesis_gr.tex`, GA = `docs/gr_abstract.tex`, DEF = `docs/scrubber_defense.tex`,
DN = `docs/defense_notes.md`, REP = `docs/scrubber_report.tex`, RD = `README.md`,
VR = `vivado/README.md`, FN = `campaign/2026-09-01_validation/FINDINGS.md`,
MX = `campaign/2026-09-03_matrix/MATRIX.md`, AN = `campaign/2026-11-23_offline/ANALYSIS.md`,
AXI = `rtl/modules/fault_injection/fault_Injection_axi_interface.vhd`,
IP = `rtl/v1.8/scrubber_ip.vhd`, WR = `rtl/v1.8/scrubber_wrapper.vhd`,
PKG = `rtl/v1.8/scrubber_ip_pkg.vhd`, GEO = `rtl/v1.8/device_geometry_pkg.vhd`, LIB = `vivado/lib.tcl`.

Legend: **[V]** verified today, both sides read (document line and RTL/log line).
**[V-d]** verified by a delegated read-only pass (cross-document and repo-hygiene sweeps); I
spot-checked the items I quote from the TRM but did not re-read every thesis/Greek line.
**[S]** suspicion: one side seen, or the consequence is inferred.
Line numbers in the `.tex` files are those of the current working tree, ±2.

How the work was split: sections 1, 2, 4, 6 and 7 are from my own reading of the RTL
(WR, AXI, PKG, GEO in full; IP entity, watchdog, mark-and-skip, live word, hand-off, scan driver;
`fault_Injection.vhd`; LIB in full), the TRM in full except the TikZ bodies, AN in full, and
the synthesized netlist / archived reports. Sections 3 and 5 are condensed from the two delegated passes.
Module-internal FSM prose (TRM 542–760) was checked only for state names and package constants, not
cycle numbers.

---

## 0. Summary

| | count |
|---|---|
| Spec-vs-RTL mismatches, verified | 30 (8 high, 17 medium, 5 low; M11 is an omission, not a mismatch) |
| Undocumented behaviours a driver writer will hit | 11 |
| Statements made wrong by today's findings (distinct claims, each repeated in 2–5 documents) | 11 |
| Cross-document disagreements on a number | 16 |
| MUST-fix items before submission | 12 |

The five worst:

1. **The progress watchdog does not exist in the synthesized design.** `wd_cnt` is declared
   `integer range 0 to 16777215` (IP:240) and compared with `wd_timeout_cycles = 268435456` (IP:40,
   IP:1129). A 24-bit counter cannot reach 2^28; Vivado removes it. Every document describes a
   working 2.7 s watchdog. Details in H1.
2. **The TRM register table gives the Rev 1.11 layout of the live core word**; every field moved in
   Rev 1.12/1.13 (H2). The same table and the Diagnostics section give two different definitions of
   CAPFLAGS[23:19], one of which is a "stale-build tell" that now always reports stale (H3).
3. **The TRM Programming Model listings do not work on the documented RTL**: the acknowledge and
   resume writes clear `icap_ready` and stop the scan, the example FAR is refused by the Rev 1.15 guard,
   and request+start are written in one word against the TRM's own rule (H5).
4. **The debug-select table documents four words that are not readable** and omits the five that are
   (H4).
5. **The Implementation table and per-module breakdown describe the 28 August build** (2133 LUT,
   WNS +1.97 ns, "calc-parity in LUTRAM"); the Rev 1.15 S2G64 build is 3289 LUT / 3114 FF /
   40 RAMB18 / WNS +0.97 ns with no distributed RAM (H6).

A reader cannot write a driver from the TRM alone today. They can from LIB, whose code is right
although two of its header comments are not (M13).

---

## 1. Spec versus RTL

### 1.1 Ground truth extracted from the RTL (use this to rewrite the TRM register section)

AXI4-Lite slave, 5-bit address, eight 32-bit registers, base `0x43C0_0000` in the reference design.
All register logic runs on `S_AXI_ACLK` (never gated). Reset is `S_AXI_ARESETN` (synchronous).
Write strobes are honoured per byte. BRESP/RRESP are always OKAY.

| Off | Name | Acc | Reset | Fields (RTL line) |
|---|---|---|---|---|
| 0x00 | FAR | RW | 0 | [25:0] injection target; [22] half, [21:17] row, [16:7] column, [6:0] minor. Also the input of the guard (AXI:883–898), evaluated combinationally on this register. [31:26] stored, unused |
| 0x04 | WORD | RW | 0 | [6:0] word index 0–100 for injection (AXI:832) **and** the read index of the frame buffer for readback (AXI:867). Values 101–127: injection is a no-op rewrite; readback index is out of range |
| 0x08 | MASK | RW | 0 | [31:0] XOR mask applied to the selected word during the read-modify-write (`fault_Injection.vhd`:151–152). Mask 0 still rewrites the frame |
| 0x0C | CTRL | RW | 0 | b0 `icap_ready` — gates every `start` of the ICAP controller (`icap_controller.vhd`:180,182,315): **0 stops the scrubber as well as the injector**. b1 injector `icap_request` (level, held by software). b2 `start`: forwarded only if the guard passes (AXI:824); **self-clears when `busy` rises** (AXI:435–436); stays set if refused. b3 `desync`. b4 capture acknowledge: **self-clears one cycle later** (AXI:437–438); clears the capture latch and flags (AXI:675–679). b5 `SCAN_PAUSE` (= core `enable` low; also holds off the watchdog). b6 `HOLD_CORRECTION`. b7 `TEST_FREEZE`. [10:8] debug select. b11 `FREEZE_CLK`. b12 live-word select. b13 readback select. b6, b7, b11 have no effect when `TEST_MODE_G` is false (WR:210–214). [31:14] stored, unused |
| 0x10 | STATUS | R | — | b0 `synced` (controller, registered). b1 `busy` (injector FSM in states 1–4). b2 `fifo_full`: **constant 0** (never driven, AXI:297, 870). b3 `fifo_empty` = no capture held. b4 `ICAP_FREE` = `tf_release and not icap_busy` (IP:1083). b5 `ICAP_IDLE` = `not icap_busy`. b6 `inj_reject_invalid`, b7 `inj_reject_dynamic`: latched on the rising edge of CTRL b2, not cleared by reset or by the acknowledge. [15:8] SYNDROMEVALID rising edges, any ICAP client, wraps. [23:16] `scrub_diag`: b16 `parity_initialized` (registered; cleared during `core_reset`), [19:17] `start_error_correction` count mod 8, [22:20] `error_correction_done` count mod 8, b23 toggles on `err_corr_busy` falling. [31:24] correction latency = `cor_cnt[9:2]`, 4 µs per LSB, saturates at 0xFF (1.02 ms); runs from the capture latch to the next change of the done counter (AXI:730–742) |
| 0x14 | CAPFLAGS | R | — | b2 ECCERRORSINGLE, b1 ECCERROR, b0 CRCERROR of the held capture. [18:3] zero. [23:19] recovery word (`test_dbg`, WR:173; IP:1051, 1070–1072): b19 watchdog-fire parity, [21:20] `init_drops` mod 4, b22 `handoff_timeout` (TEST_FREEZE held > 655 µs without the controller parking; clears when TEST_FREEZE drops), b23 `tf_release` (live; 0 in normal operation). [31:24] `pcalc_dbg`: [4:0] parity-calculator diagnostics, b29 `start_error_correction`, b30 `error_correction_done`, b31 `sh_busy` (IP:904–907) |
| 0x18 | CAP_FAR | R | — | [25:0] FAR output of FRAME_ECCE2 sampled in the SYNDROMEVALID cycle of the captured event (AXI:684). It is **not** the address of the erroneous frame: the campaign scripts expect injected FAR + 2 (`campaign_honest.tcl`:27, `campaign_v2.tcl`:25) |
| 0x1C | CAP_SYN / debug | R | — | CTRL[10:8] = 0: [12:0] captured syndrome, [31:13] detection timer in µs from the rising edge of CTRL b2 to the capture latch, 19 bits, saturating at 524 ms (AXI:663–665, 728–735). CTRL[10:8] ≠ 0 (AXI:590, 653–662), in priority order: b13 set → frame-buffer word `WORD`; else b12 set → live core word; else select 1 `us_timer` (µs, free-running), 2 `frames_ctr` (SYNDROMEVALID edges, 32-bit), 3–7 `dcnt(0..4)` |

`dcnt(0..4)` (IP:959–969): 0 raw ECCERROR at the SYNDROMEVALID rising edge; 1 raw ECCERROR one cycle
later; 2 filtered error at the edge; 3 filtered error one cycle later (the handler's own sampling
point, same condition as `detect_pulse`); 4 rising edges of `error_correction_done`.
`det_ctr`, `cor_ctr`, `t_det`, `t_cor` are still computed (AXI:714–719) but nothing reads them.

Live core word (IP:1053–1069; LIB `livestr` 160–165 decodes it correctly):
[2:0] `wd_fires` mod 8 · b3 `skip_active` · b4 `sh_busy` · b5/b6 algorithm request/grant ·
b7/b8 parity-calculator request/grant · b9 `icap_busy` · b10 `parity_initialized` · b11 `parity_poisoned` ·
[13:12] scan state (0 WAIT_INIT, 1 ISSUE, 2 RUN, 3 ADVANCE) · [24:14] arbiter (state, selected channel,
one-hot register, grant register, granted) · b25/b26 injector request/grant · [31:27] `alg_dbg[4:0]`.

Capture condition (AXI:680–681): latch empty **and** SYNDROMEVALID **and** (ECCERROR or CRCERROR or
syndrome ≠ 0). It is taken from the raw FRAME_ECCE2 outputs: not filtered by the geometry filter, the
masked-frames list, the skip mask, HOLD_CORRECTION or TEST_FREEZE.

Wrapper (WR:27–39, 206–214, 253–255): generics `TEST_MODE_G` (**default true**), `GOLDEN_PARITY_G`
(default true), AXI widths. No other generic of `scrubber_ip` is reachable from the wrapper.
`golden_pmem_init` tied to 1; window `start_frame_addr = 0x000900` (top half, column 18),
`end_frame_addr = 0x401BA9` (bottom half, column 55); ICAPE2 `DEVICE_ID` literal `0x13722093` (WR:218).

Core generics (IP:26–55) that matter to a user: `wd_timeout_cycles` (268435456; 0 disables),
`golden_parity_check`, `tmr_enable`, `max_frames_per_group` (64), `subgroups_per_group` (2, power of two
only, PKG:44–46), `syndromes_mem_entries` (2·G, PKG:55), `scanned_groups_without_error` (128),
`masked_frames` (two entries, PKG:50–53), `top_col_minors`/`bot_col_minors` (GEO).

Geometry (GEO): 56-entry tables; top half columns 0–17 have 0 frames, 18–55 populated (38 columns,
1317 frames); bottom half 56 columns, 1934 frames; **94 columns, 3251 frames**, largest column 43.
Columns 19–24 (both halves) hold 416 of those frames.

Timing constants: skip timer 29 bits loaded with all ones (IP:281, 868) = 2^29 − 1 cycles = 5.37 s
at 100 MHz, counted on the gated core clock. Watchdog soft reset held 16 cycles (IP:1130). Hand-off
timeout 2^16 free-clock cycles = 655 µs (IP:1019). Microsecond prescaler hard-coded to 100 cycles
(AXI:708): every latency field is wrong by the clock ratio if the AXI clock is not 100 MHz.


### 1.2 Verified mismatches

#### High

**H1. The watchdog cannot fire in hardware. [V]**
* RTL: `signal wd_cnt : integer range 0 to 16777215` (IP:240); `wd_timeout_cycles : integer := 268435456`
  (IP:40); the only place `wd_hold` is loaded and `wd_fires` incremented is `elsif wd_cnt = wd_timeout_cycles`
  (IP:1129–1131). The range dates from the 84 ms timeout (2^23, commit 2e3d134); the timeout was raised to
  2^28 in 6304ccc (2026-09-01) without widening the counter.
* Synthesis: `vivado/scrubber2025/scrubber2025.runs/scrubber_injection_scrubber_wrapper_0_0_synth_1/runme.log`:282
  `WARNING: [Synth 8-6014] Unused sequential element wd_cnt_reg was removed. [.../scrubber_ip.vhd:1090]`.
* Netlist (`...scrubber_wrapper_0_0_sim_netlist.vhdl`, both the working-tree file and the one at HEAD):
  zero occurrences of `wd_cnt` and of `wd_fires`; the `CORE_LIVE` port of the AXI block is 29 bits wide
  (line 2465), i.e. three bits were constant-propagated away; `wd_hold_reg[4:0]` and `wd_rst_reg` remain
  as a down-counter that nothing loads.
* Reports: S2G64 vs S2G64_wdoff differ by 6 flip-flops (3114 vs 3108,
  `campaign/2026-09-03_matrix/*/util.rpt`:40) — exactly `wd_hold` (5) + `wd_rst` (1). A 28-bit counter
  plus an 8-bit fire counter would be 36 more.
* Logs: 1084 of 1087 printed live words in `campaign/2026-09-03_matrix`, `2026-09-04_night` and
  `2026-11-23_ila` read `wd=0`. The three exceptions are corrupted AXI reads: `06_replay_S2.log`:384
  (word with nearly every bit set: `1hot=111 grant=111 alg_dbg=1f`) and
  `09_rate_rev113bit_c19_d0.log`:20, 29 (`axibad=3`).
* The bench passes because it overrides the generic: `sim/core_tb/core_tb.vhd`:106 `wd_timeout_cycles => 20000`.
* Documents that describe a working 2.7 s watchdog on silicon: TRM:100 ("$2^{28}$ timeout"), TRM:981,
  TRM:1001–1012, TRM:1052 ("**silicon**, hangs only — caught the algorithm-channel hang once its hold-off
  was qualified"), TRM:283/285 (fire parity, fire count), TRM:408–409 (verdict term "no watchdog fire",
  which cannot fail); TH:1832, TH:2042, TH:2148; GR:418; DEF:385, DEF:442, DEF:476; RD:29; FN:1273, FN:1355;
  DN:177 ("strictly better than having no watchdog").
* FN §15.4 (FN:1036–1056), the only source for "caught the hang", records no watchdog fire: the hang was
  removed by the 4096-cycle request release on the algorithm side.
* Consequences for existing results: the "watchdog on vs off" A/B (FN §17.1, TRM:1154, "0 of 19") compared
  two builds that are functionally the same; `preserve_init` (golden kept across the soft reset) has never
  run on silicon; "no watchdog fire" in every campaign verdict is vacuous.
* This is an RTL defect, outside the scope of a documentation fix. The documents must either say so or be
  updated after a fix and a silicon demonstration. Proposed interim wording for TRM §Watchdog:
  "In all bitstreams built from Rev 1.8 to Rev 1.15 the watchdog counter is 24 bits wide and the default
  timeout is 2^28 cycles, so the watchdog never expires and is removed by synthesis (Synth 8-6014). The
  behaviour described here is that of the closed-loop bench, which sets a 20 000-cycle timeout. No silicon
  result in this document involves a watchdog action."

**H2. Live core word: the TRM documents the Rev 1.11 layout. [V]**
TRM:285 "[7:0] watchdog fires, [8] handler busy, [9]/[10] algorithm ICAP request/grant, [11]/[12]
parity-calculator request/grant, [13] ICAP busy, [14] golden initialised, [15] parity poisoned, [17:16]
scan state, [23:18] watchdog counter (coarse), [31:24] algorithm diagnostics". RTL IP:1053–1069 (layout in
§1.1). No field is at the documented position. The TRM contradicts itself: TRM:105 "`beyond_capacity`
(live word bit 3)", TRM:104 "arbiter fields in the live word". Same stale text in LIB:154–156 (comment
only; the decoder below it is right) and FN:893.

**H3. CAPFLAGS[23:19]: two definitions, the wrong one in the Diagnostics section. [V]**
TRM:283 gives the recovery word (matches WR:163–173). TRM:905–907 says "[23:19] = `rst_dbg` (aresetn,
reset, enable, golden-init tie, and a constant-1 sentinel — if bit 23 reads 0 the bitstream predates the
diagnostic layer: the stale-build tell)"; TRM:882 "identify the build via the CAPFLAGS bit-23 sentinel";
TRM:1275 "verify via the sentinel bit (CAPFLAGS[23])". In the RTL bit 23 is `tf_release`, which is 0
whenever TEST_FREEZE is not asserted: following the TRM, every current bitstream is diagnosed as stale.
TH:1431 still labels the field "reset diag". There is no build-identification register at all (no
version/ID word in `rtl/`), so the troubleshooting row has no working replacement.

**H4. Debug-select table. [V]**
TRM:1085–1092: 3 `det_ctr`, 4 `cor_ctr`, 5 `t_det`, 6 `t_cor`; select 7 absent. RTL AXI:653–662:
3–7 are `dcnt(0)`–`dcnt(4)`. The caveat at TRM:1125–1131 ("should be driven from dedicated single-cycle
pulses … until then … treat selects 3–6 as unvalidated") describes work that was done (IP:942–977) and
then replaced by the five-way probe. Bits 12 and 13 override the select, in that order (AXI:653–654);
the TRM does not state the priority and its CTRL row (TRM:281) stops at bit 11. The readback path
(bit 13) appears only in the revision history (TRM:106).

**H5. Programming Model listings (TRM:921–946). [V]**
* TRM:939 `mwr 0x43C0000C 0x10; mwr 0x43C0000C 0x0 ;# ack: re-arm capture` and TRM:945
  `mwr 0x43C0000C 0x00 ;# resume`: both leave CTRL bit 0 (`icap_ready`) at 0. The ICAP controller accepts a
  `start` only with `icap_ready = 1` (`icap_controller.vhd`:180, 182, 315), so the scan stops. LIB:91
  (`cc`) writes `base | 0x10` then `base`, with the comment that a bare write "silently released
  HOLD_CORRECTION". TRM:943 `0x20` has the same defect (should be `0x21`). DEF:232–234 draws
  "ack capture → CTRL=0 → scan paused", i.e. the deck documents the side effect as a feature.
* TRM:931 `mwr 0x43C00000 0x00002000 ;# FAR (canonical frame address)`: column field = 64. AXI:889 requires
  column < 56, so the start is refused and STATUS bit 6 is set. It is also the address of the historical
  background artefact (TH:1561–1563).
* TRM:934 `0x1; 0x7; 0x1 ;# pulse Start` writes request and start in one word. TRM:281 says "raise bit 1
  (request) first and bit 2 (start) only after the grant … both in one write lands only the first
  injection after a hand-off"; LIB:119–124 does request, 20 ms, start, 30 ms, base, 20 ms.
* TRM:925–927 bring-up ends at `0x7`. LIB:38 continues `after 60; mwr 0x43C0000C 0x1`. Left at `0x7`, bit 1
  (injector request) stays asserted. [S] for the consequence: the arbiter holds the grant for a requesting
  channel and the watchdog is held off by an injector request (IP:1103), so the scan would starve.
* TRM:936 "flags: expect 0x2 (ECCERROR)": the register also carries [23:19] and [31:24], which are non-zero
  in normal operation, so the word never reads 0x2; mask with 0x7. [S] a single-bit upset also sets
  ECCERRORSINGLE (bit 2).
* Missing altogether: the freeze / hand-off / thaw sequence (LIB:99–109: `0x81`, poll STATUS bit 4 up to
  500 ms, on failure print the recovery word and release, then `0x881`, 20 ms; thaw = write base, 100 ms),
  injection under a held base, the frame readback loop (LIB:171–180), the live-word read (LIB:157–159,
  bit 12 **and** a non-zero select), the capture drain loop, and the need to mask the upper CTRL bits back
  to the base after each of them.

**H6. Implementation and build figures are from the 28 August design. [V]**
TRM:321 "WNS +1.971 ns … 8090 endpoints", TRM:322 "2133 LUT, 2597 FF, 18.5 BRAM tiles (37×RAMB18)",
table TRM:340–350, TRM:355–359. Sources: `docs/scrubber_bd_timing.rpt` (27 Aug), `docs/utilization_hierarchical_2026.rpt`
(28 Aug 18:49) — before the correction-path fixes, the hardening layers and the instrumentation. Archived
Rev 1.12 reports: S2G64 3289 LUT, 3114 FF, 20 tiles = 40 RAMB18, WNS +0.969 ns, 8868 endpoints
(`campaign/2026-09-03_matrix/S2G64/util.rpt`:35, 40, 106–108; `timing.rpt`:141; `wns.txt`). TRM:1153 quotes
those correctly, so the TRM carries two builds as "the" build. TRM:341 "+22 LUTRAM", TRM:346 "calc-parity in
LUTRAM", TRM:359 "small enough to live in distributed LUTRAM" contradict TRM:99 "no LUTRAM/SRL in the core"
and `util.rpt`:38 (LUT as Distributed RAM = 0); the block diagram at TRM:194 draws the calculated-parity
memory as BRAM. TRM:979 "total cost 1 RAMB18 (36→37)" is in units of the old build. No report is archived
for the three night-run bitstreams (test, prod, s4g64), which are the ones the headline results come from.
The same "final" figures are in TH:1446, GR:231, REP, RD:17 (+1.12 ns there). [V-d]

**H7. Clocking. [V]**
TRM:320 "100 MHz single domain", TRM:362–365 "The entire design is a single synchronous clock domain …
There are no clock-domain crossings". With the wrapper default `TEST_MODE_G = true` (WR:36) the core runs on
a BUFGCE-gated clock (WR:206–208) while the arbiter, the controller, the hand-off FSM and the AXI block run
on the free clock (IP:76, 667, 1002). The two clocks are the same net through a buffer, so the crossings
are synchronous but not delay-matched; nothing in the TRM says how they are constrained or that the
watchdog, the skip timer and the scan driver stop with the gated clock. The TRM also does not say that
`true` is the default, so an integrator who instantiates the wrapper as-is ships the test build.

**H8. Core interface table (TRM:243–267). [V]**
* `state[2:0]` — the port is `status_state` (IP:117) and carries `diag(2:0)` = {`parity_calc_done` seen,
  `start_parity_calc` seen, `parity_initialized`} (IP:908), not the codes 0x0–0x5 listed at TRM:261–267.
* `heartbeat` "Watchdog pulse; alarms malfunction…" — it is `diag(4)`, the registered parity-calculator ICAP
  request (IP:909). Both outputs are left open in the AXI wrapper (WR:257–258). TRM:306–307 admits "never
  implemented as such" two pages later; the table and TRM:234 still present them as the interface.
* `golden_pmem_init` "otherwise they must be preloaded during FPGA configuration" — tied to 1 in the wrapper
  (WR:253); the preload path is not validated anywhere in 2026.
* Not in the table: `clk_free`, `icap_idle`, `icap_free`, `hold_correction`, `test_freeze`, `test_dbg`,
  `core_live`, `scrub_diag`, `pcalc_dbg`, `detect_pulse`, `correct_pulse`, `diag_pulses`,
  `parity_frame_*`, the three `sim_*` hooks, the ICAPE2, FRAME_ECCE2 and injector buses (IP:59–200).
* There is no generics table for `scrubber_ip` or for `scrubber_wrapper` anywhere in the TRM; the
  generics are named in passing at TRM:969 and TRM:1134–1139.

#### Medium

| # | Document | RTL / evidence | Note |
|---|---|---|---|
| M1 | TRM:1068 "nothing is detected", TRM:1074 "Verified: zero captures while held" | AXI:680–681 capture uses raw ECCERROR; IP:836 only the handler's flag is gated | Contradicts TRM:281 "the AXI capture stays live" and TH:1901–1903 [V] |
| M2 | TRM:105, TRM:1167 "raise `beyond_capacity` (live word bit 3)"; TH:2117 "raise a beyond-capacity flag" | IP:1054 bit 3 = `skip_active` (clears on expiry); `beyond_capacity` (IP:282, 843, 869) has no reader | No sticky indication; software polling slower than 5.4 s can miss a skip [V] |
| M3 | TRM:515 "`syndromes_mem_entries_c` 128", TRM:560 "128-entry syndrome FIFO"; TH:2529 | PKG:55 `2*max_frames_per_group_c` | TRM:104 and TRM:1139 say 2G; three wordings [V] |
| M4 | TRM:384 "Full scan pass (112 column-groups) ~7.4 ms", TRM:392 "7.4 ms worst-case (3.7 ms mean)" | GEO: 94 populated columns; TRM:1117 "94 columns × 64 frames × 1.01 µs ≈ 6 ms" | Also TRM:383 assumes 64 frames per group; columns hold 28–43 [V] |
| M5 | TRM:1326 "94 columns, 3250 frames"; TH:1680, GR:340, DEF:318 | GEO sums to 3251 (comment at column 18: "true count is 36"); TRM:1104 says 3251 | Both values inside the TRM [V] |
| M6 | TRM:454 "The CAP_SYN[31:13] detect counter is deprecated (edge-source races)" | AXI:723–735 fixed ("gate directly on the register bit"); `campaign_v2.tcl` reports it as `hw_det_us` | Register table (TRM:285) does not mention the field at all [V] |
| M7 | TRM:282, TRM:869 `fifo_full` as a capture-path flag | AXI:297, 870: constant 0 | Left over from the removed FIFO [V] |
| M8 | TRM:950–957 porting: "All device dependence funnels through `scrubber_ip_pkg` and two wrapper constants" | GEO tables (56 entries, type fixed at `0 to 55`); guard literals `col < 56`, `19..24` (AXI:889, 895); ICAPE2 `DEVICE_ID` (WR:218); `us_pre = 99` (AXI:708) | `device_geometry_pkg` is not mentioned anywhere in the TRM [V] |
| M9 | TRM:955 "`max_frames_per_group` (G) and `subgroups_per_group` (S) are now generics" | Not reachable from `scrubber_wrapper` (WR:27–39); `vivado/matrix.sh`:36–37 rewrites PKG constants with `sed`; `tmr_enable` and `wd_timeout_cycles` likewise unreachable | True of `scrubber_ip` only [V] |
| M10 | Scrub window never stated | WR:254–255 `0x000900` … `0x401BA9` | TRM:251–252 describe the ports, no values [V] |
| M11 | TRM:1009–1012 hold-off list | IP:1102–1107 | **Consistent**, but the list makes a handler stuck busy (`sh_busy = 1`) or a paused scan invisible to the watchdog; not stated [V] |
| M12 | TRM:1328 "requires the PS to … issue one sync kick" | CTRL resets to 0 (AXI:411) so `icap_ready = 0`: the core does nothing until software writes bit 0 | Reset values are not given for any register [V] |
| M13 | LIB:6 "CTRL: b0 enable b1 start b2 reset"; LIB:10 "CAPFLAGS: b1 = capture held" | AXI:817–830: b0 `icap_ready`, b1 request, b2 start. CAPFLAGS b1 is ECCERROR; "held" is STATUS b3 | A capture with CRCERROR only, or syndrome ≠ 0 without ECCERROR, is invisible to `[capf]&2` (LIB:92, 129) and blocks the latch [V] |
| M14 | TRM:876 "capture → correction done, 4 µs units" | AXI:730–742 | Saturation (1.02 ms), start condition (new capture latch, so the capture must have been acknowledged) and stop condition (any change of the done counter) not stated [V] |
| M15 | TRM:227 ICAP controller "…de-sync, and register access" | PKG:66 `config_reg_access_c = false` | TH:1211 says "(never implemented)" [V] |
| M16 | `rtl/v1.8/scrubber_ip_wrapper.vhd` (AXI-less top, `icap_ready => '1'`, window `0x0000000`–`0x2000000`, lines 121–131) | In the project (`scrubber2025.xpr`:93), mentioned in no document | Its window is the pre-Rev 1.10 linear range [V] |
| M17 | `masked_frames` values not given (TRM:1327 names the generic) | PKG:50–53 `0x001C02`, `0x01EB9A` decode to columns 56 and 983: already rejected by the geometry filter | The list is redundant as shipped; columns 19–24 are not in it [V] |
| M18 | IP:272 comment "masked for 2^28 cycles (~2.7 s)"; IP:32–34 "Default ~84 ms" | IP:281, 868: 29 bits; IP:40: 2^28 | RTL comments disagree with RTL; TRM:105 (2^29) is right [V] |

#### Low

| # | Item |
|---|---|
| L1 | TH:1431 lists CAPFLAGS[2:0] as "crc/ecc/eccsingle", TRM:283 as "eccsingle/ecc/crc"; neither gives bit numbers (RTL: b2/b1/b0 = single/ecc/crc) [V] |
| L2 | TH:1419–1434 register table stops at CTRL bit 5 and STATUS[23:16]; TH:2207–2208 then cites status bits 6 and 7 [V-d] |
| L3 | TRM:91 "v1.0–v1.8 trees" and `rtl/v1.8/` vs "Rev 1.8 (Sep 2026)" at TRM:100: two unrelated "1.8"s; the directory holds Rev 1.15 [V] |
| L4 | TRM:556 "FAR bits above the 6-bit minor field" vs TRM:538 "clears FAR[6:0]" (7 bits) [V for the inconsistency inside the TRM, not traced in RTL] |
| L5 | TRM:857–859 register figure draws CTRL "reserved [31:6]" and CAPFLAGS "rst_dbg"; the caption lists what is missing instead of the figure being redrawn [V-d] |

### 1.3 Undocumented behaviours (not in any document)

1. **AXI writes are silently discarded while `busy = 1`** (AXI:435: the `elsif Busy='1'` branch precedes the
   write decode, and the response is still OKAY). This applies to 0x00–0x0C. The injector FSM has no reset
   and no timeout (`fault_Injection.vhd`:84–117): if it waits in state 1 for a controller that never
   reports busy and synced, `busy` stays 1 and CTRL can no longer be written at all.
2. **CTRL bits 2 and 4 self-clear**; a read-back of CTRL never shows bit 4.
3. **A refused start leaves CTRL bit 2 set** (busy never rises). The guard is combinational on 0x00
   (AXI:883), so writing a valid FAR afterwards starts an injection immediately with the current
   word and mask. LIB avoids it by always ending `inject` with the base value.
4. **The reject flags are not cleared by reset or acknowledge**, only by the next rising edge of bit 2.
5. **CAP_FAR is not the erroneous frame's address**; scripts compare against injected FAR + 2. Neither the
   TRM nor the thesis states the offset.
6. **"Readback" is a read-modify-write with a zero mask**: the frame is rewritten. It therefore cannot be
   used in columns 19–24 (refused) and is not a passive observation anywhere.
7. **Mark-and-skip masks a whole column of one half** (`skip_group` = half & column, IP:833) for 5.37 s
   of core-clock time. TRM:1167 and TH:2114 say "group", which is right; TH:2046 states the intent as
   marking "such a subgroup". What no document states is the consequence: every other frame of that
   column is unprotected for the duration, and the skip repeats for as long as the pattern stays.
8. **Mark-and-skip fires only on write-less episodes** (IP:850–871). An episode that writes resets the
   streak, which is why the livelock captured today is not caught (§4a).
9. **HOLD_CORRECTION and TEST_FREEZE reset the skip streak** (IP:853–854).
10. **The request bit is not guarded**: a refused FAR with bit 1 set still takes the ICAP grant.
11. **Latency fields assume 100 MHz** (AXI:708).

### 1.4 Checked and consistent

Register offsets and access types; CTRL bits 0–7 and 11 meanings (TRM:281); STATUS bits 0, 1, 3–7 and
[15:8] (TRM:282, 867–874); `scrub_diag` layout (TRM:890–893 vs IP:881–901); `pcalc_dbg[7:5]` (TRM:909–911 vs
IP:905–907); CAPFLAGS recovery word as given at TRM:283; capture stickiness (TRM:911–914); guard conditions
(TRM:107, 872–873 vs AXI:883–898); mark-and-skip threshold and 2^29 duration (TRM:105 vs IP:865–868);
watchdog hold-off list and 16-cycle reset (TRM:1009, 981 vs IP:1102–1107, 1130); package constants at
TRM:505–516 except M3; FSM state names of the handler, parity calculator, EDC, ICAP controller and arbiter
(TRM:549, 559, 616–628 vs the `state_t` declarations); matrix table TRM:1153–1156 against every archived
`util.rpt` / `wns.txt`; "S8G64 does not fit: 8832 LUT-RAM of 6000" against `S8G64/NOTE`; power-of-two
constraint on S (TRM:1137 vs PKG:44–46); G ≥ 43 (TRM:1139 vs GEO).

### 1.5 Suspicions

* [S] Columns 19–24 are refused to the injector but are scanned and, on an event, corrected by the
  scrubber with the same read-modify-write. No document says what happens when the scrubber itself writes
  a frame holding live SRL FIFO contents, or whether Frame-ECC flags those frames during AXI traffic.
* [S] The 19–24 list is a property of where this build's AXI interconnect was placed. It is hard-coded in
  RTL (AXI:895) and no constraint pins the interconnect there; test, prod and s4g64 are different placements.
* [S] TRM:763 "Sync (8 steps)" lists seven words.
* [S] TRM:665 "12 banks per row-half" does not obviously give "32 RAMB18".
* [S] `wd_fires` (`integer range 0 to 255`) and `init_drops` are narrow; moot while H1 stands.

### 1.6 Can someone write a driver from the TRM?

No. Minimum the TRM needs, all of it available in LIB: a bit-accurate table as in §1.1 with reset values;
the bring-up sequence including the final `0x1`; injection as request → wait → start → base with the
reject and busy checks; capture poll on STATUS bit 3, read 0x14/0x18/0x1C, acknowledge with `base | 0x10`;
the CAP_FAR offset; freeze, thaw and their failure path; readback; live-word read; and a statement that
every CTRL write must carry bit 0.


---

## 2. Completeness as a technical specification

What an integrator needs and where the TRM stands. "Absent" means no occurrence found by search of the
TRM (and, where noted, of RD and VR).

| Need | State | Evidence |
|---|---|---|
| **Integration guide**: block design, address assignment, clock and reset connections | One paragraph (TRM:328–331). The block-design export exists (`vivado/scrubber_injection_bd.tcl`, 639 lines) and is not referenced from the TRM; VR:20 gives the wrong path for it [V-d] | |
| **Constraints** | Absent. The only "constraint" hit in the TRM is the word at TRM:1137. The tracked XDC is 98 of 116 lines ILA debug-core constraints; a non-ILA build fails with `Chipscope 16-213` unless a build driver strips them (VR:58–59, 81) [V-d] | |
| **PCAP → ICAP ownership** | Present: TRM:293–298, TRM:923, TRM:1274 (`0xF8007000 = 0x4600E07F`, after every PL configuration). Missing: what the value changes (which devcfg bits), that the PS can no longer reconfigure or read back the PL through PCAP while it is set, how to hand back, and that no PS-less start exists (M12, TRM:1328) | |
| **Clock requirements** | "≤ ICAP Fmax (100 MHz)" (TRM:247). Missing: the hard-coded microsecond prescaler (AXI:708), the gated clock in the default build (H7), minimum frequency / watchdog and skip durations as functions of the clock | |
| **Reset requirements** | TRM:366–370. Missing: register reset values (M12), the injector FSM having no reset (§1.3 item 1), what a PS soft reset of the PL does to an injection in flight | |
| **Build instructions per configuration** | Absent from the TRM. Configurations are produced by `sed` on RTL defaults (`vivado/matrix.sh`:36–37 for S, G and the watchdog; `vivado/build_night.sh`:17–20 for `TEST_MODE_G`); `GOLDEN_PARITY_G` and `tmr_enable` variants have no script; `build_night.sh` is mentioned in no document [V-d] | |
| **Supported devices and porting** | TRM:950–963 names four package constants and the window. It omits the geometry package, which is the part that actually has to be re-measured (M8), and tells the reader to update `total_frames_c`, which no synthesizable file uses. No procedure for producing the per-column minor table on a new part (it was measured with an ILA: `devicefiles/Zynq7010_column_map.txt`) | |
| **Limits and failure-modes table** | A prose list (TRM:1308–1328). See below for what it lacks | |
| **Error handling and escalation** | Absent as guidance. There is no interrupt, no fault output pin, and no sticky "needs attention" flag in this revision; the TRM says a supervisor is required (TRM:1310–1312) but not what it must poll, how often, or what to do. The polling rules exist only inside `vivado/selfupset_sup.tcl` (heartbeat 60 ms, canary 300 ms; TRM:1217–1221 describes them as an experiment) | |
| **Verification summary with traceability** | Absent as a table. "Verified behaviours" (TRM:480–490) is a bullet list without test names or log paths; the ledger (TRM:1047–1058) gives the kind of evidence but no path. 320 campaign logs are ignored by `.gitignore` and exist only on this disk [V-d], so most evidence paths would not resolve in a clone | |
| **Revision history** | Present, with defects (§5.8) | |
| **Glossary** | Absent. Terms used without definition: group, subgroup, episode, pass, sweep, capture, hand-off, canary, DEAD, BLIND, even-multiplicity frame, minor, essential bit | |
| **Licence** | Absent from the TRM and from the repository (no LICENSE file; inherited headers say "Copyright University of Piraeus 2020" with no grant; one memory block carries a TELETEL copyright) [V-d] | |
| **Document identity** | The committed TRM is Rev 1.14 with a different title line; "Revision 1.15" exists only in today's uncommitted edit [V-d]. No RTL revision register (H3) | |

### 2.1 What the limits table should contain and does not

| Limit | In the TRM? |
|---|---|
| Capacity S per column, 2G entries across groups | Yes (TRM:1162–1167, 1314–1315) |
| Beyond capacity: write-less livelock, then mark-and-skip of the **whole column** for 5.4 s, repeated | Partly; the unprotected-column consequence and the absence of a sticky flag are missing (M2, §1.3 item 7) |
| Beyond capacity can also be a **writing** livelock with imported errors | No — found today (§4a) |
| Which frames are scanned, as a share of the device | No. PKG gives 5153 device frames, the scan covers 3251 (block type 0, 94 columns). The difference is not broken down |
| **BRAM content (block type 1) is not scrubbed** | Not stated as a scrubber limit. TRM:1319 and TRM:1053 mention block type 1 only as something the injector cannot write |
| Columns 19–24: injector refuses them; scrubber behaviour on them not specified | Injector half only (TRM:1320, 1327); see §1.5 |
| Non-injectable regions 0–17, 28–33, and that correction there has never been exercised | First half only (TRM:1319) |
| Positions that are not configuration cells (readback-masked) | No — found today (§4d); the TRM calls them injector failures |
| Self-upset fatal fraction | Yes, with numbers that today's analysis shows are contaminated (§4c) |
| Need for an external supervisor, and that none is implemented | Yes (TRM:1310–1312, 1057) |
| Watchdog not functional on silicon | No (H1) |
| Golden re-initialisation absorbs a pending upset | Yes (TRM:994–997, 1316–1318) |
| Detection latency bound, and that the 5 ms figure is the host poll floor | Bound yes; the measurement caveat no (`campaign/2026-11-23_audit/METHODS_AUDIT.md` N2) |
| Dependence on the PS for start-up | Yes (TRM:1328) |
| Test build is the default | No (H7) |

### 2.2 Proposed traceability table (skeleton, to be filled from FN)

Requirement → test → evidence path → verdict that can fail? The fourth column is the one the project's own
rule demands and the current documents never give. Rows that today's audits would mark "cannot fail" or
"not on silicon": watchdog recovery; safe-state FSMs; golden parity; TMR; beam replay (§4b); "exact" restore
(the injector reads itself).

---

## 3. Cross-document consistency [V-d unless marked]

### 3.1 Key numbers

| Quantity | Values and locations | Status |
|---|---|---|
| Scan pass | ≈6 ms by construction, <17 ms measured: TH:1998–1999, TRM:102, TRM:1117–1118, GR:515, DEF:446, FN:797. Stale and unmarked: "~7.4 ms (112 column-groups)" TRM:384, 392; "sweep 10–20 ms" TRM:447, REP:132–133, DEF:284 | Disagree inside TRM and DEF |
| Old pass / withdrawn figure | 2.127 s: TH:1984, TRM:1112, GR:507, DEF:444. "3.30 ms" withdrawn: TH:1988, TRM:101, 1104, FN:60 | Agree |
| Non-existent addresses per old pass | "2.1 million addresses … each a 64-frame readback" TH:1992–1993, TRM:1109 vs "~32,800 groups × 64 frames ≈ 2.1 M readbacks" FN:793 | TH and TRM overstate by 64× |
| Per-frame time | 1.01 µs: TRM:380, 1100, TH:1988, GR:509, FN:214 | Agree |
| Detection latency | 5 / 8 ms TH:1966, TRM:1119–1120, FN:768; 4–6 ms TH:2068–2071, GR:545; TRM:415 "4–6 ms median" (it is a median / max pair) | Loose; and it is the JTAG poll floor |
| **Correction latency** | 36 / 40 µs: RD:41, TRM:98, TRM:452, DEF:298, VR:89, `REVIEW_GAPS_2026.md`:11. "80 µs typical, 11/20 saturated" FN:67. 60 / 88 µs (64 / 80 on S4): TH:2222–2225, 2402, TRM:414, 1189–1193, GR:616–619, 717, DEF:503, FN:1411–1417. Cycle-derived "~66 µs", "<10 µs", "~4.5 µs": TRM:385, 395–397 | **Unreconciled.** DEF quotes 36–40 and 60 in one deck. Nothing explains that the two measurements are different builds and that the field starts at the capture latch |
| Latency field unit | 4 µs: TRM:453, 876, FN:67; absent from TH register table | Agree |
| Watchdog | 2^28 ≈ 2.7 s at 100 MHz, was 84 ms: TRM:100, 1010, TH:1832, GR:418, DEF:385; "2.68 s" `REVIEW_2026-09-03.md`:74 | Agree with each other; not with the hardware (H1) |
| **Skip duration** | 2^29 cycles TRM:105, 1167; "~5.4 s" FN:1115; "about five seconds" TH:2117; "~5 s" GR:559; "expires at ~3.5 s" FN:1124; RTL comment "2^28 (~2.7 s)" IP:272 | 5.4 vs 3.5 unreconciled inside FN. RTL: 5.37 s of core-clock time [V] |
| Clock | 100 MHz everywhere; "single domain" TRM:320, 362 vs gated clock TRM:281, TH:1903–1906 | H7 |
| **Frames in range** | 3250: TH:1680, GR:340, DEF:318, TRM:1326. 3251: TH:1988, GR:509, TRM:1104, FN:793 | Both in the same documents; RTL table sums to 3251 [V] |
| Device frames | 5153: TRM:505, TH:2527, DEF:68; "10,009 frame addresses" TH:314 | Unexplained second figure |
| Columns | 94: TH:1680, 1998, GR:340, DEF:318, TRM:1117; "112 column-groups" TRM:384 | TRM:384 stale |
| Group vs column | "one column = one parity group" at G = 64: TRM:511, TH:337, TH:2528, FN:894; vs "G = 128 making a group coincide exactly with a device column" TH:1704, 1722, `HARDENING_RESEARCH.md`:128 | Disagree |
| Configurations | (2,64), (4,64), (4,128); S8G64 does not fit, 8832 of 6000: TH:2072, TRM:1157, GR:540, FN:991 | Agree |
| `syndromes_mem_entries` | "128" TRM:515, 560, TH:2529; "should scale as 2G" TRM:1139; "derived in the package" TRM:104 | Three wordings (M3) |
| Campaign scores | 147/150: TH:1965, GR:495, TRM:102. Matrix 148/149/149/149: TH:2068–2071, TRM:1153–1156, GR:539, MX. Night 148; 123, 123; 146, 147; 147, 147: TH:2222–2225, TRM:1189–1193, GR, DEF:496–499, GA. 12/12, 28/28, 5/5: TH:1877–1879, GR:436–438, RD:37–39 | Agree; RD and VR still present superseded campaigns as the acceptance test |
| Replay | 299/300, 354/355, 300/300, 653/655: TH:2125, 2311–2313, 2398–2399, GR:561, 659–660, 715, DEF:466, TRM:105, 1261–1262 | Agree with each other; see §4b |
| **Self-upset fatal fraction** | "~7 %" TRM:105, GR:557; "5.5 % + 1 %, one in fifteen" TH:2111–2113; "6.5 → 3.8 %" TH:2194, GR:589, DEF:463, FN:1388; "4–6 %" TH:2152, GR:570; supervisor 5.5 / 2.5 / 4.0 / 11.9 / 7.0 %: TH:2270–2275, TRM:1230–1233, GR:649–651, DEF:513–514; "4–12 %" TH:2405, GR:718, DEF:548 | One 300-trial run is quoted as 7, 6.5 and "4–6"; TH:2152 ledger row still pre-ILA; see §4c |
| Supervisor statistics | 303 trials, 0 failed; 63 / 68 trials; 11/63; 36/68; 23/23: TH:2284–2296, TRM:1247–1257, GR:652–655, DEF:508, 515, FN:1497–1516. Alarm median prod 817 ms (FN, TRM:1232) vs 1166 ms `GUIDE_NOTES.md`:152 | Agree except the last |
| **Soak total** | 119 + 60 + 60 + 60 min: TH:2293–2295, TRM:1263, FN:1538–1541; "4 h 39 min" FN:1549 | The parts sum to 4 h 59 min. GR omits the soak |
| Utilisation / timing | (a) 2133 / 2597 / 37 RAMB18, core 1613 / 1746 / 36, WNS +1.97, "final": TRM:321–322, 341, TH:1446, GR:231, REP; "+1.8–2.1" DEF:190. (b) "final hardened" +1.12, core 1613 / 1746 / 37: RD:17, FN:8–9, TH:1882, GR:440. (c) 3289 / 3114 / 20, +0.97 etc.: TH:2068–2071, TRM:1153–1156, MX | Three generations. "37" is RAMB18 in (a)/(b), tiles in (c). GR goes from "36 BRAM" (231) to "20 BRAM" (539) with no unit. Core LUT/FF identical before and after hardening in (a)/(b) is implausible (H6) |
| **Dynamic columns** | 19–23: FN:1341. 19–24: FN:1374, 1384, RTL AXI:895, every other document | FN:1341 unmarked |
| TMR | three registers, three copies: TH:1751–1760, TRM:980, GR:380, DEF:335, RD:28 | Agree. The commit message's "3/21/23 FFs" appears in no document |
| Injectable set | Columns 18–27 and 34–55: TH:1933, GR:476, DEF:434. 58/150 = 39 % unreachable: TH:1943, GR:481, FN:598; 61 % reachable VR:35 | Agree; TH:1933 has no forward reference to the later 19–24 exclusion |
| Safe-state FSMs | seven: TH:1739, TRM:978, RD:27, DEF:332, GR:372; "all six" `HARDENING_RESEARCH.md`:138 | Disagree |
| RTL defects found | eight: TH:113, 2358, GR:93, 322, 690, DEF:534, REP:40; "eleven" REP:118; "five modules" DEF:535, GR:690 while DEF:266–272 names four | Disagree |
| Arbiter channels | "4 channels" TH:1153, 1236; "three masters" TH:1125; "0/1/2" TH:2529, TRM:516; RTL 3 (PKG:112–121) | Disagree inside TH |
| Golden rebuild | ~5.3 ms TRM:386; "≤ 8–9 ms measured" FN:66; "<15 ms" TH:1757, TRM:991, GR:379, DEF:334 | Loose |
| Revision cited | TRM title 1.15 (uncommitted); TH and GR cite 1.9, 1.10, 1.15; DEF:518 1.15; VR:29 stops at 1.14; RD:78 "rev 1.8, 21 pp" | RD stale |
| Page counts | RD:77–81: 65 / 21 / 22 / 18; working-tree PDFs: 75 / 28 / 25 / 23; DN:211 "22 slides" | Stale |
| Date on thesis title page | "Piraeus, August 2026" TH:75; content runs to 4 September and beyond | Stale |

### 3.2 Statements inside the current `.tex` files that contradict each other

1. TH:1485–1488 "does not preserve the frame's embedded ECC … plants a fixed, correctable error", contribution
   TH:199 "diagnosis of the fault injector's ICAP/ECC limitation", TH:2507 "bypassing the (ECC-limited) on-chip
   injector", vs TH:1552 "It was wrong". The Greek text (GR:265–269) has the corrected version.
2. "plus one genuinely inconsistent dynamic frame" (TH:1560, TRM:476, REP) vs "no genuinely dynamic frames"
   (TH:1672, TRM:1327).
3. Status code and heartbeat presented as existing (GR:216–220, TRM:234, 253–254, 261–267) vs "never
   implemented" (TH:1109–1112, TRM:306–307).
4. A background "Readback-CRC" engine that "continuously reads frames back" (TH:214–215, TH:1006, figure
   TH:1091, GR:150–151, TRM:129–130, 156) vs "not a bitstream option … must be actively driven" (TH:1452–1454,
   GR:237–239).
5. "scan counter advancing = autonomous" (RD:95), "confirming that the core reads frames" (TH:1466, 1521) vs
   "not by itself proof of scrubber progress" (TRM:874).
6. HOLD_CORRECTION (M1).

### 3.3 Terminology drift

* pass / sweep / scan pass / compare pass, interchangeably (TH has 19 "sweep", 34 "pass", 4 "compare pass").
* group / column / subgroup: see the row above; also "column-group" (TRM:384).
* capture vs detection: the campaign verdict's "detected" is an AXI capture at the target (TH:1955); TRM:1068
  uses "detected" for acceptance by the handler. Under HOLD the two differ, which is how M1 arose.
* golden parity / golden store / golden reference / `golden_parity_mem`.
* "Syndromes Handler" (TH:1007, TRM:229, 558) vs `syndrome_handler`.
* Three things called heartbeat or watchdog: the never-built "heartbeat watchdog" (TH:1109, TRM:254), the
  progress watchdog (TH:1764, TRM:981), the supervisor's heartbeat check (TH:2260, TRM:1218).
* Register names: TH "Word_pos / Fault_Word / CAP_FAR / CAP_SYN"; the TRM gives offsets only; "live core
  word", "live core-state word", `core_live`; "recovery word" vs `rst_dbg`; `SCRUB_DIAG` vs `scrub_diag`.
* Syndrome offsets: "−25 / −26 / −27" (TH:1251, DEF:596) vs "−0x99 / −0x9A / −0x9B" (TRM:532, TH:2535).
* test / prod builds vs "`TEST_MODE_G` true / false" vs "production build".

### 3.4 Figures

All `\ref`, `\cite`, `\input` and `\includegraphics` targets resolve. Content that no longer matches:

| Figure | Problem |
|---|---|
| TH:1088 data path (copied at GR:198) | Node "Readback-CRC / FRAME_ECCE2"; no scan driver, watchdog or injector |
| TH:1130 "Complete system schematic as built" | Arbiter "4 channels" under a caption saying three masters; no clock gate, watchdog, mark-and-skip, readback port, guard |
| TH:1304 controller FSM | READ_FRAMES leaves on "done"; TH:1914 says it exits only on stop |
| TH:1369 scan driver | "ADVANCE: +0x80 / wrap" predates the half jump |
| TH:323 FAR fields | Label "one column = one parity group" vs TH:1704 |
| TRM:183 architecture | Shows the Control / Status block that was never built; calculated-parity memory as BRAM while TRM:346 says LUTRAM |
| TRM:668 golden banking | "32 RAMB18, 86 %" holds for the August S2G64 build only |
| TRM:688 injector | No guard, no readback port |
| TRM:826 register bit-fields | L5 |
| DEF:232 | "CTRL=0 → scan paused" (H5) |

### 3.5 Greek thesis and abstract

GR is a 23-page condensed version (9 chapters, one figure, six references) with none of the English
chapters on the beam campaigns, dataset, tooling, pattern analysis and history, no appendices, and no
ledger, supervisor or soak tables. It does not say it is a summary; it should. As a summary its last two
chapters mirror the English numbers (about 60 checked, none different).

Divergences from the English text:
* Two different Greek abstracts: GR:65–103 "πρώτες εκστρατείες … (24 εισαγωγές)" without the beam-data
  paragraph; GA:38–39 "πρώτη εκστρατεία … δώδεκα"; TH:105 says twelve. GA is the one bound into the English thesis.
* "24 εισαγωγές" is used for the blind first campaigns (GR:288) and for the live-scan-verified ones (GR:87, 331, 683).
* GR:335 "έως 40 ms" where TH:1646 has 120 ms polls.
* GR:216–220 presents the status code and heartbeat as implemented.
* GR:525 "2--4 μονές" vs "2 or 4 singles" (TH:2026).
* GR:750 "B. Gruwell" vs "A. Gruwell" in TH and REP.
* GR:231 "36 BRAM", GR:539 "20 BRAM", no unit.
* Decimal marks mixed: "$+1.97$" (GR:231) beside "1{,}12".
* GR:499 says the two vectors lie "πέρα από το μετρημένο πλήθος"; `0x40111B` is minor 27 of a 30-frame column and `0x001308` minor 8
  of a 36-frame column: both inside the count (and see §4d).
* Every statement in §4 below applies to GR as well (GR:92, 556–570, 629–665, 715–719; GA:48).

Language. Errors I am confident of:
* "εντολεσμένες" (GR:269) is not a word (→ "που ζητήθηκαν"); "εντέλλεται εισαγωγή" (GR:265) is archaic.
* "διαμονάδική" (GR:395) has two accents (→ "διαμοναδική").
* "ρεύμα εξόδου" (GR:392) means electric current (→ "ροή εξόδου", used elsewhere).
* "ανακάμπτω" used transitively (GR:570, 719, 720: "δεν τις ανακάμπτει") — the verb is intransitive (→ "δεν ανακάμπτει από αυτές" / "δεν τις επαναφέρει").
* Latin ";" as a separator (GR:540); in Greek it is the question mark (→ "·").
* "Διόρθωση πρώτα:" (GR:520) reads as error correction, not as an erratum (→ "Πρώτα μια διόρθωση του κειμένου:").

Inconsistent renderings of one term (pick one each):
Syndromes Handler "διαχειριστής" (GR:175, 211, 244) / "χειριστής" (GR:339, 358, 390, 459, 528);
simulation "εξομοίωση" (GR:85, 429, 682, 688) / "προσομοίωση" (GR:295, 323) — the standard term is
"προσομοίωση", "εξομοίωση" is emulation; testbench "περιβάλλον εξομοίωσης" / "πάγκος"; hang "εμπλοκή" /
"κρέμασμα"; hardening "θωράκιση" / "σκλήρυνση"; bit "δυφίο" in chapters 1–7, `\en{bit}` in 8–9, both in the
conclusions; event "συμβάν" / "γεγονός"; pass "διέλευση" / "πέρασμα"; cell "κελί" / "κύτταρα"; matrix "μήτρα" /
"πίνακας"; build "υλοποίηση" / "κατασκευή"; heartbeat "επιτηρητής ζωτικότητας" / untranslated, while
"επιτηρητής" alone is the watchdog; SEU "μεμονωμένα συμβάντα" (GA:19) / "μονά συμβάντα" (GR:67).

Calques and register worth a second look: "κυριολεκτικά μηδενικά" (GR:359), "φραγμένο αριθμό" / "φράσσει"
(GR:530, 544), "ψηφοφόροι" for voters (GR:380, 573; → "κυκλώματα πλειοψηφίας"), "αγοράζει"
(GR:543), "ζωντανό αδιέξοδο" for livelock (GR:529), "Μηχανές καταστάσεων ασφαλούς κατάστασης" (GR:372),
"νούμερα" (GR:453, 483, 710; colloquial → "αριθμοί" / "μεγέθη"), "σκουπίδια" (GR:631), "ακτινο-θωράκιση" (GR:103).

### 3.6 Older documents that contradict FN §13–19 and carry no "superseded" mark

* RD: RD:17 (+1.12 ns), RD:41 (36 / 40 µs), RD:37–39 and 107–109 (acceptance = `final_campaign2.tcl` 12/12, which
  VR:22 calls superseded), RD:65 "75 scripts" (there are 190 Tcl files), RD:77–81 page counts, no mention of the
  sweep bug, the self-upset limit or the supervisor. Last committed at Rev 1.8.
* VR:23 "**The** acceptance campaign … Expect 147/150"; `campaign_v2/v3`, `selfupset_sup.tcl`, `sup_known.tcl` absent.
* DN:94–95 "dynamic (LUTRAM/SRL) frames … this design has none"; DN:118 quotes 1613 / 1746 / 36; DN:177; slide
  numbering collides (DN:68 and DN:140 both "14"); no notes for frames 18–20.
* REP (1 Sep): sweep "10–20 ms", the "dynamic content" frame, WNS +1.97, nothing after §12.
* `docs/HARDWARE_BRINGUP_2026.md`:3–8 "100% detected, 83% autonomously corrected" and :660–671 "the injector
  cannot perform controlled, parameter-addressed single-bit injection".
* `docs/HARDENING_RESEARCH.md`:143 plans SECDED on the parity memories; byte parity was built. RD:82 calls
  this file the "implementation record".
* `docs/REVIEW_GAPS_2026.md`:11 "Measured scan-pass time: Done" (refuted by FN:781–797).
* `docs/PROJECT_STATUS_VERDICT.md`: 26 August snapshot, no banner.
* `docs/InternalScrubberSpecs_v10b.docx`: the 2020 specification; TRM:242–267 still reproduces its interface.


---

## 4. Today's findings that no document reflects

Sources: `campaign/2026-11-23_ila/` (177 files, **no write-up**; the only narrative of the capture is
`campaign/2026-11-23_audit/RESEARCH_AUDIT.md` §2.6), `campaign/2026-11-23_offline/ANALYSIS.md` (AN, with
reproduction scripts), `campaign/2026-11-23_audit/METHODS_AUDIT.md` (recounts from raw logs). I read AN in
full and the two audit summaries; I did not re-derive their numbers. Replacement wording is a proposal
only; nothing was edited.

All of 4a–4d also invalidate FN itself (§14.3, §16.1, §16.3, §16.4, §17.6, §18.6, §19.1–19.6), which is
the document the others cite. FN needs a §20 before the `.tex` files are touched, otherwise they will
again be "aligned to FINDINGS" in the wrong direction.

### 4a. A mis-correction mechanism exists and was captured on silicon

Finding (`20_hunt_noguard_events_i1.csv`, decoded by `vivado/ila14_events.py`; guard-less scratch bitstream;
pattern in bottom column 19: `0x400988` w50 b2, `0x400989` w50 b1, `0x40099A` w92 b27, `0x40099B` w92 b27):
the pass in progress at release sees only two of the four frames; each is "corrected" by XOR with its
subgroup's golden⊕calculated parity, which was recomputed over the whole column and contains the other two
frames' errors; the next pass flags four frames, two of them now carrying their subgroup-mate's error; the
episode then repeats every ≈93 µs **with a write each time** (43,615 completed corrections in the host
window, handler busy 89 %). Mark-and-skip does not engage because its criterion is write-less episodes
(IP:850–871). Evidence is one clean capture in 42 landed iterations; four more iterations look the same but
are void (AXI fault). Generalisation (any errored frame of the subgroup that is not in the syndrome list of
the pass that triggers the parity correction) is an inference.

Statements that become wrong:

| Location | Text | Proposed replacement |
|---|---|---|
| TH:2042–2044 | "the algorithm channel never requests the port --- nothing is written, so there is no mis-correction" | "In the case staged here (two even-multiplicity frames in one subgroup, all visible to one pass) the algorithm channel was not seen to request the port in an 8 s sampled window. That is not a property of the design: when a pass sees only part of a multi-frame event, the single-frame parity correction writes the unseen frame's error pattern into the frame it repairs (Section X), and the group then cycles through correction writes indefinitely." |
| DEF:459 | "Beyond it a livelock, no mis-correction" | "Beyond it: a write-less livelock (now skipped) — and, when a pass sees only part of the event, a mis-correction followed by a writing livelock that mark-and-skip does not catch (captured 2026-11-23)" |
| TH:2046–2048 | "a coverage defect rather than a safety one" | "a coverage defect in the write-less case; the partial-view case is a correctness defect: the scrubber writes wrong data to configuration memory" |
| TH:2114–2121, TRM:105, TRM:1051, TRM:1166–1167, GR:~559, DEF:~460 | mark-and-skip makes the livelock "harmless"; "the livelock at the capacity limit becomes an idle handler and a full-rate scan" | add: "Mark-and-skip covers the write-less livelock only. A livelock in which every episode writes resets the streak counter and is not detected (open item)." |
| TH:2130–2134 | "It is episode bookkeeping across several corrections in one group; a reproducer is in the repository and it wants a logic analyser." | "The logic analyser has since shown the cause (2026-11-23): the four frames straddle the scan head at release, the first pass lists two of them, and their parity correction imports the errors of the other two. It is a property of combining the syndrome list of one pass with the parity difference of the next, not bookkeeping." |
| TH:2186–2188, TRM:106 ("that `cern0` is a race") | "the four-frame column-19 failure is a race, landing and correcting perfectly when readbacks are interleaved" | "…is timing-dependent — it occurs when the release falls between the frames of the event relative to the scan position — and the mechanism is the partial-view mis-correction of Section X" |
| TH:2327–2328, TRM:1301–1303, GR:664–665, DEF:524 | "a logic-analyser hunt made fifty attempts and captured none" (listed as open) | "The fifty September attempts captured nothing because the Rev 1.15 guard refused every injection in column 19 (`06_rej_test_c19_d0.log`: `rej=2 NOLAND` on each iteration). On a guard-less build the event was captured on 2026-11-23." Move from "open: cause unknown" to "open: no fix". |
| TH:2214–2216 | the exact flag "is what would expose a silent mis-correction" | add: "for the injected frame only; a mis-correction written into another frame of the column is not read back by this verdict" |
| TRM:1308–1328 limits; TRM:1290–1306 open items | no entry | new limitation: "**Partial-view mis-correction.** If an errored frame of a subgroup is not in the syndrome list when the parity correction of another frame of that subgroup runs, its error pattern is written into the corrected frame. Observed on silicon for a four-frame event straddling the scan head. No in-core detection; the writing livelock that follows is not caught by mark-and-skip." |
| FN §4 ("the mixed code never does this — it either corrects or declines"), coverage figures 99.45 / 99.80 / 100 % wherever quoted (TRM:101, 105, 1153–1157; TH:2129–2130; GR:~562; DEF:~467) | model has no mis-correction outcome | qualify each: "model figure; the model has no mis-correction or partial-view outcome and counts ECC-invisible patterns as corrected" |

### 4b. Beam replay counted events that were never planted

Finding (METHODS_AUDIT N1, items 24 and 38): `vivado/replay.tcl` has no landing check, no scan-alive check
and no readback; its pass condition (`dirty == 0 && busy < 50 && !skipped`) is satisfied by an event that
was never planted. In the night runs the Rev 1.15 guard refused every frame in columns 19–24: 113 of 355
events (run 06) and 85 of 300 (run 07) by FAR column. Planting was observed (`seen_held` ≠ 0) in 20 of 955
events over all three runs — including the pre-guard §16.3 run (11 of 300) — and both recorded failures are
among those 20. Run 07's events are identical to the §16.3 events, so it is not an independent sample.

Statements that become wrong or unsupported:

| Location | Text | Proposed replacement |
|---|---|---|
| TH:2124–2125, GR:561, DEF:466, TRM:105 | "299 of 300 were corrected" | "300 events were issued; the script's verdict (no dirty frame, handler idle) passed 299. The verdict has no landing check: planting was confirmed by a held capture for 11 of the 300, and the one failure is among those 11. The figure is not evidence of correction for the other 289." |
| TH:2311–2313, GR:659–660, TRM:1261–1262 | "354 corrected … At S=4, 300 of 300" | "Of 355 (S = 2) and 300 (S = 4) events, 113 and 85 target columns 19–24 and were refused by the injector guard, so nothing was planted; the remaining 242 and 215 passed the same landing-blind verdict except one, with planting confirmed in three events of each run. The S = 4 events are the same 300 as in Section X." |
| TH:2398–2399, GR:715 | "Of the 655 recorded multi-frame beam events replayed whole at S=2, 653 were corrected on the first attempt" | remove from the conclusions, or: "A replay of 655 recorded events was attempted; its verdict could not distinguish corrected from not planted, and the result is not used as evidence here." |
| TH:2126–2130, TRM:105 ("297/300 agreement", "sequential rule") | the model was corrected to agree with a silicon result that mostly did not occur | "The sequential rule is a hypothesis consistent with the 20 events known to have landed; the 297/300 agreement figure is withdrawn." |
| TH:2313–2314 | "Wherever silicon and the coverage model disagreed … the model had predicted an uncorrectable event that the silicon corrected" | withdraw: an unplanted event is "corrected" by the verdict regardless of the prediction |
| TRM:1260 | "Replay of recorded beam events (needs HOLD_CORRECTION…)" | add the guard interaction: events in columns 19–24 cannot be replayed on Rev 1.15 at all |

### 4c. Essential-bit lists, self-upset statistics, `0x401405 w66 b3`, column 42

Findings (AN §0, §2–§4, §6, each marked proved there with a reproduction script):
* `vivado/selfupset_ebd.py` reads the `.ebd` one frame early (the `.ebd` has a leading 101-word pad frame,
  the `.ll` offsets do not). All three `selfupset_targets*.tcl.out` lists are shifted by one frame: about
  81 % of "essential" entries are essential, 5–9 % of "control" entries are.
* The test-build list was generated from the 3 September matrix `S2G64.bit`, not from `night_test.bit`
  (57 % match, chance level); "402 trials" is 200 targets run twice with the same seed; 2.0 % of targets
  are reproducibly fatal.
* No list contains the anchor-less interconnect columns 22, 25, 34, 39, 42, 46, 49, so the column-42 class
  is absent from every supervised rate.
* `0x401405 w66 b3` **is essential** in prod. It is an unset select bit of a used routing mux
  (INT_L_X16Y32 `WW4BEG2`); setting it shorts a second live net onto an adder-operand net one carry and one
  LUT level in front of the ICAP write-data register (`ICAP I7`). The path is the ICAP command / write-data
  path, not the parity or "readback" path.
* FAR column 42 is `BRAM_L_X18` + `INT_L_X18`, the interconnect column of the middle BRAM column
  (`RAMB18_X1`), carrying parity-memory read and write data. ICAPE2 and FRAME_ECCE2 are in column 34,
  bottom half. `0x40150E` is hot in prod and test only; the s4g64 hot bit is `0x001508`, the same INT column
  in the top half.
* Word 45 is tile row Y22; the clock (HCLK) row is word 50 only.

| Location | Text | Proposed replacement |
|---|---|---|
| TRM:1296–1298, TH:2322–2324, GR:662–663 (open item) | "`0x401405` w66 b3 is marked non-essential by the `.ebd` … either the essential-bit mask omits configuration-interface routing or the offset arithmetic for that column is off. Unexplained." | Close the item: "Resolved 2026-11-23: the bit is essential. The script that built the target lists indexed the `.ebd` one frame early (a leading pad frame); the error applies to every column, not this one." |
| TRM:1299–1300, TH:2325–2326, GR:663–664, DEF:523 (open item); TRM:1212–1213, TH:2254, GR:641–642 | "Frame `0x40150E` (bottom column 42) is a self-upset hot spot in all three placements; what routes through that interconnect column has not been examined." | "FAR column 42 is the interconnect column of the middle block-RAM column (RAMB18_X1), through which the parity memories' data enter and leave the fabric. Frame `0x40150E` is hot in the prod and test builds; on s4g64 the hot bit is `0x001508`, the same column in the top half. The failing nets are single read-data or write-data bits of a parity memory." |
| TRM:1205–1206, TH:2241–2243 | "a self-upset in the scrubber's own readback path" / "a routing upset in the scrubber's own readback path" | "a routing upset on the scrubber's ICAP command / write-data path: the flipped bit shorts a second net onto an operand of the adder feeding the ICAP write-data register" (function inferred from structure; no prod checkpoint survives) |
| TH:2108–2113, TRM:105 ("300 essential bits of the scrubber's own fabric flipped --- 85 % self-corrected, ~7 % fatal"), GR:556–557, DEF:462, FN §16.1 | essential-bit hits with non-essential bits "as controls"; "Controls were clean" | "300 bits taken from a list intended to be the essential bits of the scrubber's columns. The list was later found to be one frame off: about four in five of its entries are essential bits and 5–9 % of the 'control' entries are. The percentages are per listed bit, not per essential bit, and the control arm is not a clean control." |
| TRM:1056, TH:2194, TH:2152, GR:589, 570, DEF:463 | "essential-bit hits: 88 % self-healed, 3.8 % fatal (test build…)" | same qualification; state that the ILA-build list was also from a different placement (FN already concedes this for §18.6) |
| TRM:1056, 1230–1233, 1239; TH:2270–2278; GR:649–651; DEF:513–514 | "4.0 % fatal over 402 supervised trials; 11.9 % on the prod build's own target list"; "The prod figure is on a different target list and is not directly comparable" | "prod 11.9 % and s4g64 7.0 % (201 trials each, lists matching their bitstreams but one frame off and without the block-RAM/DSP/clock/configuration interconnect columns, so both under-count). The test-build figure is withdrawn: its list was built from a different bitstream and its two runs are the same 200 targets; 2.0 % of them were reproducibly fatal, a lower bound." |
| TRM:1304–1305, TH:2329, GR:665 (open item "placement or target-list purity") | open | "Partly resolved: the lists cover the same columns; the test list did not match its bitstream. A residual build difference remains (prod 16/88 fatal per used-mux hit vs test 2/49, p ≈ 0.02) and cannot be separated offline." |
| TH:2305–2306, TH:2405, GR:718, DEF:548 ("About 4 % … on the test placement and about 12 % on the production one"; "4–12 %") | range | "about 7–12 % of listed bits on the two builds measured with matching lists; the true per-essential-bit rate is higher (lists diluted to ≈ 0.8 and blind to the BRAM-interface columns)" |
| TH:2111–2112 "clock-row and bus hits" ; FN §16.1 "word 45 — the clock-row region" | | "word 45 is an ordinary tile row; the clock row is word 50" |
| TRM:1223–1224 "each build with its own target list" | | false for the test build |

### 4d. The two 11/11 vectors are not injector failures

Finding (AN §5): `0x40111B w33 b27` (CFG_CENTER block frame, column 34 minor 27) and `0x001308 w50 b18`
(HCLK-row bits of column 38 minor 8) are excluded by Vivado's own readback mask (`.msk`) and are 0 in all
14 bitstreams in the repository. They are positions that are not writable configuration cells; "no
physical cell" is an inference, the mask and the constant value are proved.

| Location | Text | Proposed replacement |
|---|---|---|
| TH:2230–2233 | "Readback shows why: the bit never lands … They are failures of the injector, and the ceiling of this vector list is 148, not 150." | "Readback shows why: the bit never changes. Both positions are excluded by the vendor's readback mask and are zero in every bitstream of this project: they are not configuration cells that can be upset, so there is nothing to inject or to miss. The list has 148 valid vectors." |
| TRM:413–414 "Two vectors never land on any build (injector)"; TRM:107; TRM:1199–1201; TRM:1321 "a few individual bits never land" | | "Two of the 150 vectors address unimplemented (readback-masked) positions; valid vectors 148." |
| DEF:504 "the injector's failure" | | "not configuration cells (readback-masked)" |
| GR:92, GA:48 "διανύσματα που ο εισαγωγέας δεν τοποθετεί ποτέ"; GR:627 | | "δύο διανύσματα δείχνουν σε θέσεις που δεν είναι κελιά μνήμης διαμόρφωσης (η μάσκα ανάγνωσης του κατασκευαστή τις αποκλείει)· έγκυρα διανύσματα 148" |
| GR:499 "πέρα από το μετρημένο πλήθος" | | wrong on the geometry as well (§3.5) |
| TRM:1168–1170 (the matrix misses: frame `0x00091B` "in which the injected bits do not land") | | [S] same class; check `0x00091A–C` against the `.msk` before repeating the injector explanation |
| `vivado/gen_vectors.py` | no mask filter | note in VR: filter vectors with the `.msk` |

### 4e. Other results of today that the documents contradict

* **Watchdog** (H1, found in this audit) — every watchdog statement, the A/B, and the verdict term.
* **Detection latency "5 ms median"** (TRM:102, 415, 1119; TH:1966; GR:545) is the host poll floor: the
  hardware counter puts the capture 33–44 ms after Start, inside the script's own sleep (METHODS_AUDIT N2).
* **"Corrected" passes for a dead scrubber** in `campaign_honest.tcl` (no scan-alive check), which underlies
  the 147/150 and the matrix (METHODS_AUDIT N4).
* **Soak** (TRM:1262–1265, TH:2293–2295): never more than 7.2 minutes without a re-program; the same 150
  vectors recycled; one run was killed by a step timeout (METHODS_AUDIT N8).
* **The two RTL files carry uncommitted `mark_debug` attributes** (IP:293 and the handler): a build from the
  working tree does not reproduce the documented utilisation, and TRM:107 "No RTL change after the guard"
  is true of git, not of the tree.


---

## 5. Reproducibility and repository hygiene [V-d unless marked]

**Can a clean clone build and re-run a campaign from the READMEs alone? No.** In the order a newcomer
hits them:

1. **Wrong branch.** The only remote is a local bare mirror whose HEAD is `main` (df00c89, 29 August,
   TRM 1.6), 46 commits behind `feature/param-2d-hardening`. `main` has no `vivado/README.md`, no block-design
   export, no `run_matrix.sh`. No README names the branch that holds the thesis state; there are no tags.
2. **The evidence is not in git.** `.gitignore`:3 ignores `*.log`; 0 of 320 campaign logs are tracked.
   `campaign/2026-09-04_night/` has 79 files, one tracked. RD:68–69 calls `campaign/` "the evidence behind
   every claim above". FN cites 48 files that exist only on this disk; TH:2509 cites
   `sim/core_tb/results_final_run.log`, also ignored.
3. **Tool versions.** Vivado 2025.2 is stated consistently (RD:16, TRM:317, VR:8, the BD Tcl). GHDL is not:
   `docs/PROJECT_STATUS_VERDICT.md`:190 says "GHDL 1.0, VHDL-93"; TRM:318 "VHDL-93"; `sim/core_tb/build.sh`:4
   uses `--std=08 -fsynopsys -frelaxed`; the host has GHDL 6.0.0. `$VIVADO` (RD:105) is defined only in VR:8,
   as the author's private path.
4. **`sim/injector_tb/build.sh` cannot run**: it works in `/tmp/injsim` (gone) and hard-codes
   `/home/jvra/Unipi/fpgaMaster/rtl`. RD:63 and TH:2480 present the bench as retained.
5. **Absolute paths**: 191 of 224 scripts contain `/home/jvra/Unipi/fpgaMaster`; `rebuild_force.tcl`:1 opens
   the project by absolute path; 10 scripts contain `/mnt/HDDRStorage/xilinx/...`.
6. **Board files** (`digilentinc.com:zybo-z7-10:part0:1.0`) are required by the project; installation is
   described only in `docs/ZYBO_Z7_REVIVAL.md`:234 from a private zip. Cable, JTAG and boot-jumper
   assumptions appear in no README and not in the TRM.
7. **The tracked XDC is the ILA one**; RD:105 says "run `rebuild_force.tcl`", which then fails with
   `Chipscope 16-213`. The strip is automated only inside four build drivers through `/tmp/xdc.*.bak`
   (a crash leaves the tracked XDC stripped). Already flagged at `REVIEW_2026-09-03.md`:181–183.
8. **Block design**: VR:20 says the export is at `../scrubber_injection_bd.tcl`; it is at
   `vivado/scrubber_injection_bd.tcl`. No script recreates the project from it. RD:66–67 calls `*.gen/`
   "tool output", but it is tracked and 85 board scripts source `ps7_init.tcl` from it.
9. **Configurations are made by `sed` on RTL** (§2); `night.sh`:17 waits on `/tmp/build_night.log`, which
   only a manual redirect produces.
10. **Bitstreams**: 18 tracked `.bit`, no manifest, checksum or commit id (headers carry
    `UserID=0xFFFFFFFF`). `bitstream/scrubber_injection_wrapper.bit`, which RD:70 calls "current" and LIB:13
    loads by default, is byte-identical to `night_s4g64.bit` — the S = 4 test build — and the `.ltx` beside
    it is from another (ILA13) build.
11. **Per-build artefacts**: the four matrix configurations keep `timing.rpt`, `util.rpt`, `wns.txt`, `.bit`.
    The three night builds keep the `.bit` only; their logs went to `/tmp` and their `.dcp`, `.ll`, `.ebd`,
    `.msk` are gone except for s4g64 (AN §1), which is why prod and test nets cannot be named.
12. **Acceptance scripts in RD:107–109** (`firstep.tcl`, `stress.tcl`, `final_campaign2.tcl`) do not source
    LIB, and the last is marked superseded at VR:22. RD never mentions `campaign_honest`, `campaign_v2`,
    `campaign_v3`.
13. `vivado/NIGHT_GUIDE.md` is an operator prompt for one night on this machine, not a reproduction guide.

**`/tmp` state the scripts depend on** (none of it exists today): `/tmp/selfupset/design.{ll,ebd}`
(written by `selfupset_targets.tcl`:15, read by `selfupset_ebd.py`:19–20, `bram_targets.py`:10);
`/tmp/rams.log`, `/tmp/census_frames.txt`, `/tmp/notseen.txt` (read by `bram_targets.py`:11, `census.tcl`:5,
`rmw_locate.tcl`:5, `notseen_rb.tcl`:5; **written by no script in the repository**); `/tmp/map_<name>/`
(written by `map_build.sh`, read by an unrecorded invocation that produced the prod and s4g64 target
lists); `/tmp/farmap_*`, `/tmp/ila_armed`, `/tmp/rmw_result`, `/tmp/rmw_bad_words`, `/tmp/ila_c0_*.csv`,
`/tmp/board.lock`, `/tmp/night.log`. Documented only at VR:71 ("Capture scripts live in `/tmp` by
convention") and `REVIEW_2026-09-03.md`:182.

**Vectors, seeds, datasets.** Seeds are recorded (`random.seed(20260903)` in `gen_vectors.py`:23,
`gen_replay.py`:20, `selfupset_ebd.py`:90, `bram_targets.py`:36) — and identical, which is how runs 05 and
05b came to be the same 200 targets. `gen_vectors.py` is regenerable from GEO; the "147/150" list predates
the 19–24 exclusion and survives only in git history. `campaign_vectors.tcl`, `campaign_vectors_noself.tcl`,
`freeze_vectors.tcl`, `miscorr_vectors.tcl` are hand-made, no generator. **`gen_replay.py` and
`docs/cernfigs_pro.py` import code and read `CERN2018_UPSETS.csv` / `GSI2019_UPSETS.csv` from
`/home/jvra/Unipi/fpgaCern/temp`**, which is not in the repository; only RD:117–119 says so, and neither the
thesis nor the TRM names that repository. The essential-bit inputs are not in the repository; the derived
lists are tracked as 10–15 MB `.tcl.out` files.

**Dangling references.** VR:20 (wrong directory); FN:107, 186 `isolation.log` (nowhere); FN:1106
`_run1_121.log` (truncated name); `GUIDE_NOTES.md`:175 `followup8_steps.txt` (absent); TH:350–366, 449–561,
774, 2470–2473 name fourteen analysis scripts and data files (`find_errors.py`, `f_p.py`,
`group_analysis_cern.py`, `UPSETS.csv`, …) that belong to the external `fpgaCern` tree. 85 further
references resolve on this disk but not in a clone.

**Scripts no document mentions**: 86 of 227 (165 of the 221 under `vivado/` are in neither README),
including `campaign_conc_S.tcl` (used by `matrix.sh`:46), all `ila_arm1x` / `insert_ila1x`, the
`selfupset_sup_prod` / `_s4g64` variants, `replay_events*.tcl`, and all nine files left untracked today
(`c0_recover.tcl`, `c0hunt14.sh`, `c0run.sh`, `cern0_rate.tcl`, `cern0_seq.tcl`, `ila14_dump.tcl`,
`ila14_events.py`, `ila_arm14.tcl`, `insert_ila14.tcl`). `build_night.sh`, which produced the three
headline bitstreams, is among the undocumented.

**Clutter.** Top-level `insert_ila7.tcl` is a tracked empty file; `vivado*.jou/log` and `.Xil/` at top
level; nine `rebuild*.log` and five backup journal pairs in `vivado/`; the whole `vivado/bram_test` project
tracked; `rtl/modules/src for review/` (space in path); 18 bitstreams and 10 checkpoints (39 MB) and four
target lists (36 MB) tracked while the logs are not.

**`campaign/2026-09-04_night/GUIDE_NOTES.md`.** 302 lines in the working tree, 199 at HEAD. The 103
uncommitted lines (200–302) are 24 scheduled checks from 5 September 00:03 to 11:02, each opening "State
unchanged", ending "Reminder (eleventh time): disable the daily … schedules". Their only information is
line 252 (the two schedules are still enabled). Committed lines 186–199 are also no-change notes. The
content is lines 1–185. Heading formats vary (`## HH:MM`, `[01:33]`, `- 02:03`, bare `00:03`).

**Branches.** `main..feature/param-2d-hardening` = 46, reverse 0; `hw-refinements-v2` is an ancestor of
`main`; `feature/hit-storm` is 1 ahead ("Rev. 1.16 … simulation only, not built, not on silicon") and has
no mirror ref; no tags; 21 tracked files modified, among them seven Vivado outputs that churn with every
build.

### 5.8 Revision history (TRM:86–109) against git

1. **Rev 1.15 is not committed.** At HEAD the title page reads "Revision: 2026-08 hardware bring-up +
   closed-loop verification" and the table ends at 1.14.
2. Rev 1.7 is dated "Sep 2026"; its content is commits 041a602..2e3d134, all 29 August. The row first
   appears together with 1.8; no TRM 1.7 was issued.
3. `TEST_MODE_G` is in the Rev 1.11 row; it entered the RTL in b869865 ("docs at Rev. 1.10"). "Request-first
   injection" from that commit is in no row.
4. The Rev 1.13 row contains later work: the ledger generics (3fc62ae), "TMR demonstrated by a redesigned
   two-entry check" (Rev 1.14 commit cca0fc1, repeated in the 1.14 row), "88 % healed, ~4 % fatal once the
   AXI-FIFO frames are excluded" (ee61edb, after 1.14). The row gives two different self-upset results.
5. Rows 1.9, 1.11 and 1.13 carry retractions written later; no commit is labelled Rev 1.9.
6. Dates are month-only while Rev 1.9–1.15 span about 30 hours (2 Sep 18:27 to 3 Sep 23:56).
7. "No RTL change after the guard" (1.15): true in git, not in the working tree.
8. The RTL carries no revision: `scrubber_wrapper.vhd`:15–16 "Revision 0.01 - File Created"; `scrubber_ip.vhd`
   header "V. Vlagkoulis / University of Piraeus 2020"; no version register. A bitstream cannot be matched
   to a TRM revision except by file date.
9. Rev 1.16 exists on `feature/hit-storm` only (§7).
10. [V] Rows 1.8, 1.10 and 1.13 describe the watchdog as changed and working; none records H1.


---

## 6. Prioritised fix list

Effort is for the documentation change only, by someone who knows the project. Items marked (RTL) need a
decision outside documentation first; the documentation alternative is given.

### MUST before submission

| # | What | Where | Effort |
|---|---|---|---|
| 1 | **Watchdog (H1).** Either fix the counter width, rebuild and demonstrate one fire on silicon (RTL), or state in every document that the watchdog is absent from all Rev 1.8–1.15 bitstreams and is bench-only. Remove "silicon, hangs only" from the ledger; retitle the watchdog-off column as a no-op; drop "no watchdog fire" from the verdict or mark it vacuous | TRM:100, 408–409, 981, 999–1015, 1052, 1154, 1282; TH:1832, 2042, 2148; GR:418; DEF:385, 442, 476; RD:29; FN §15.4, §17.1, §17.6 | 2 h text; RTL fix is one line plus a build and a test |
| 2 | **Withdraw "no mis-correction"; add the partial-view mechanism as a limitation (§4a)** | TH:2042–2048, 2130–2134, 2186–2188, 2327–2328; DEF:459, 524; TRM:106, 1301–1303, new limit entry; GR mirror | 2 h, plus a short write-up in `campaign/2026-11-23_ila/` (there is none) |
| 3 | **Restate the beam-replay results (§4b)**; remove 653/655 from the conclusions and the abstract-level summaries; withdraw the 297/300 model agreement | TH:2124–2130, 2311–2314, 2398–2399; TRM:105, 1260–1262; GR:561, 659–660, 715; DEF:466 | 1.5 h |
| 4 | **Self-upset statistics and the three related open items (§4c)**: qualify every "essential-bit" percentage, withdraw the test-build 4.0 % / 402 trials, close the `0x401405` item, correct column 42 and "readback path" | TRM:105, 1056, 1205–1213, 1223–1239, 1296–1305; TH:2108–2113, 2152, 2194, 2241–2254, 2270–2278, 2305–2306, 2322–2329, 2405; GR:556–570, 629–665, 718; DEF:462–463, 513–514, 523, 548 | 3 h |
| 5 | **The two non-landers are not injector failures (§4d)** | TH:2230–2233; TRM:107, 413, 1199–1201, 1321; DEF:504; GR:92, 499, 627; GA:48 | 30 min |
| 6 | **Rewrite the TRM register section from §1.1**: one bit-accurate table with reset values; correct live word (H2), CAPFLAGS (H3), debug selects (H4); redraw or delete the bit-field figure | TRM:269–286, 825–914, 1077–1131, 1275; TH:1419–1434 | 3 h |
| 7 | **Replace the Programming Model listings (H5)** with the sequences of LIB (bring-up, inject, capture/ack, freeze/thaw, readback, live word), each tested as written; fix the deck diagram | TRM:916–946; DEF:232–234 | 2 h (needs a board session to test the listings as printed, or say they are transcribed from LIB) |
| 8 | **Implementation numbers (H6)**: replace the August table with the Rev 1.12 S2G64 reports, or label it historical; remove the LUTRAM statements; state that no report exists for the night builds | TRM:321–322, 333–359, 979; TH:1446, 1882; GR:231, 440; RD:17; REP | 1 h (re-running `report_utilization -hierarchical` on a current checkpoint would be better and is a build-side task) |
| 9 | **FN §20**: record today's findings and the retractions in the notebook the documents cite, before editing the documents | FN | 2 h |
| 10 | **Commit the TRM as Rev 1.15** (or 1.16 after the above) so that the cited revision exists; tag the thesis state; say in RD which branch it is | TRM:83, 107; RD | 15 min |
| 11 | **Evidence in the repository**: un-ignore and commit the campaign logs that FN and the thesis cite (or archive them and cite the archive) | `.gitignore`:3; `campaign/` | 1 h |
| 12 | **Internal contradictions that a reader will find in the first hour** (§3.2 items 1–4, correction latency 36/40 vs 60 µs, 3250 vs 3251, 19–23 vs 19–24, skip 5.4 vs 3.5 s, soak total, "2.1 million addresses") | TH:199, 1485–1488, 2507, 1560, 1992; TRM:384, 392, 447, 452, 476, 1109, 1326; DEF:284, 298; FN:1124, 1341, 1549 | 2 h |

### SHOULD

| # | What | Where | Effort |
|---|---|---|---|
| 13 | Clocking and reset section rewritten for both builds; state that the test build is the wrapper default (H7) | TRM:320, 361–370 | 45 min |
| 14 | Core port table and a generics table for wrapper and core (H8, M9, M10); remove the status codes and "heartbeat watchdog" from the interface | TRM:234, 242–267 | 1.5 h |
| 15 | Porting section: geometry package, guard literals, DEVICE_ID, prescaler, how the column table is measured (M8) | TRM:948–963 | 1 h |
| 16 | Limits and failure-modes table (§2.1) and an escalation paragraph: what a supervisor must poll, at what period, and what it does | TRM:1287–1328 | 1.5 h |
| 17 | Traceability table requirement → test → evidence path → "can the verdict fail" (§2.2) | TRM, TH appendix | 3 h |
| 18 | Medium items M1–M7, M12, M14–M18 and the undocumented behaviours of §1.3 | TRM | 2 h |
| 19 | Fix LIB header comments (M13) and the stale RTL comments (M18) — code comments are documentation here because the TRM defers to them | LIB:6, 10, 154–156; IP:32–34, 272 | 15 min (source edits, outside this audit's remit) |
| 20 | README rewrite: branch, tool versions including GHDL, `$VIVADO`, board files, the XDC strip, how each configuration is built, which script is the acceptance test, where the beam data live, what is in `/tmp` | RD; VR:3, 20, 23, 44–48 | 2 h |
| 21 | Greek thesis: say it is an extended summary; unify the two abstracts; apply §4; fix the language items of §3.5 | GR, GA | 3 h |
| 22 | Revision history corrections (§5.8 items 2–6) | TRM:86–109 | 30 min |
| 23 | Mark superseded documents as such (§3.6) | `docs/*.md`, REP | 30 min |
| 24 | Figures of §3.4 | TH:1088, 1130, 1304, 1369; TRM:183, 668, 688 | 2–3 h |
| 25 | Thesis title-page date; DEF notes for frames 18–20 and the duplicated slide number | TH:75; DN | 15 min |

### Nice to have

| # | What | Effort |
|---|---|---|
| 26 | Glossary; one term each for pass, group, capture | 1 h |
| 27 | Licence file and a note on the inherited copyrights | 30 min plus a decision |
| 28 | A version / build-id register so that a bitstream can be matched to a revision (RTL) | — |
| 29 | Bitstream manifest (name, commit, generics, sha256); note that `scrubber_injection_wrapper.bit` is the S4G64 test build | 30 min |
| 30 | Truncate `GUIDE_NOTES.md` at line 185 and discard the uncommitted idle entries; disable the two schedules they keep reminding about | 10 min |
| 31 | Repository clutter (§5) and the 86 unlisted scripts: move one-off probes to an `attic/` with a one-line index | 2 h |
| 32 | Per-build archive of `.dcp`, `.ll`, `.ebd`, `.msk` next to each `.bit` | build-side |

---

## 7. What the documents will need when `feature/hit-storm` merges

Not flagged as missing today. Branch state: one commit (6e7da35, "Rev. 1.16 … simulation only, not built,
not on silicon"), touching AXI, IP, PKG, WR and the bench.

From the diff: a sticky `self_fault` raised after `hit_storm_limit` (package default; 0 disables) writing
correction episodes without an intervening clean scan pass; while set, no new episode starts; cleared by
raw reset or by `self_fault_ack`, not by the watchdog soft reset; CAPFLAGS bit 3 reads it; CTRL bit 14
acknowledges it (write 1 then 0); new wrapper port `SELF_FAULT`.

Documentation that must change at merge:

* Register table: CAPFLAGS [18:3] is no longer all zero (bit 3); CTRL gains bit 14, which is a **level**
  that software must return to 0, unlike the self-clearing bit 4. LIB `cc` and every "write base" helper
  must be checked for clobbering or holding bit 14; LIB header and `recword` need the new bit.
* Wrapper port table (which does not exist yet, item 14): `SELF_FAULT`, its clock domain (core clock, gated
  in the test build), polarity, stickiness, and the recommended connection (PS interrupt or EMIO).
* Generics table: `hit_storm_limit` and its package constant; interaction with S and G (how many writing
  episodes a legitimate burst at capacity produces) and with the 2G store.
* Limits / escalation: this is the first in-core "needs attention" signal. The supervisor guidance
  (item 16) should become: on `SELF_FAULT`, stop trusting corrections, read the live word and CAP_FAR,
  re-program, acknowledge.
* Open items: TRM:1292–1295, TH:2319–2321, GR:660–661, DEF:523 and FN:1585 list the self-check as "not
  implemented" / "a design decision, deliberately not taken". After merge: implemented, bench-only, until
  built and exercised on silicon. The ledger (TRM:1047–1058, TH:2140–2155) needs a row with evidence
  "bench only".
* The mechanism it targets must be described correctly: it is the *writing* livelock of §4a and the
  self-upset loop class of FN §19.1, which mark-and-skip does not see. The text should say which of the two
  was reproduced in the bench and that neither has been shown to trip it on silicon.
* It inhibits corrections. A sentence is needed on what remains protected while the fault is latched
  (detection and capture continue; nothing is repaired) and on false-trip exposure during a real burst.
* Its relation to H1: the commit says the fault is "never [cleared] by the watchdog soft reset". If the
  watchdog is fixed in the same release, the two recovery paths need one combined description; if it is
  not, the sentence is moot and should say so.
* Revision history row 1.16; utilisation and timing for the new build; the campaign verdicts gain a term
  (`self_fault` must read 0) that, unlike "no watchdog fire", can actually fail.
* Greek thesis and deck mirror the above.
* `HITSTORM_NOTES.md` sits at the top level of that branch; decide whether it becomes FN §21 or a file
  under `campaign/`.
