# SEM 4.1 head-to-head builds — results (2026-11-27, Vivado 2025.2, xc7z010clg400-1)

Built on the host only (nice 19, maxThreads 2, 1 job); the board was NOT touched. Both builds passed on
the first attempt: SEM_ER 10:27–10:31 (~4.5 min wall time), SEM_R 10:31–10:36 (~4.5 min).

## Fixes applied to `build/sem_build.tcl` before building
- Outputs moved to `build_out/proj_<name>/` and `build_out/out_<name>/` (were `sem-ip/proj_*`, `out_*`).
- `set_param general.maxThreads 2`; launched with 1 job, `nice -n 19` (was nice 10, 4–6 jobs).
- The M_AXI_SEM / FCLK port FREQ_HZ now comes from the PS7 FCLK_CLK0 pin (was hard-coded); also ASSOCIATED_RESET.
- Implementation runs to `route_design` only. The script then calls `write_bitstream -mask_file
  -logic_location_file` itself, with BITSTREAM.SEU.ESSENTIALBITS YES, so .msk/.ll/.ebd/.ebc are written
  next to the .bit (before, only the run's .bit was copied: no maps). The routed .dcp is copied to `out_<name>/`.
- `impl_1` must report Complete, otherwise the script stops with an error.
- `build/run_builds.sh` was updated to match: it uses the build_out paths, archives with `archive_build.sh --adopt`
  (no second Vivado run), and passes `--root sem-ip` (no git commands run inside fpgaMaster-int). Its guard still
  refuses to start while /tmp/board.lock exists, so today's builds were launched by hand.

## Results
| | SEM_ER (enhanced_repair) | SEM_R (repair) |
|---|---|---|
| whole design LUT / FF / BRAM tiles | 1,248 / 1,559 / 4.5 | 1,059 / 1,376 / 2.5 |
| **sem_0 controller** LUT / FF / LUTRAM / RAMB36+RAMB18 | **539 / 531 / 26 / 2+1** | **349 / 348 / 26 / 0+3** |
| harness (not charged to SEM) LUT / FF / RAMB36 | 218 / 569 / 1 | 218 / 569 / 1 |
| BD (AXI interconnect + protocol converter) LUT / FF / SRL | 489 / 459 / 60 | 489 / 459 / 60 |
| ICAPE2 / FRAME_ECCE2 | ICAP_X0Y1 / FRAME_ECC_X0Y0 | same |
| WNS / WHS (100 MHz FCLK0) | **+0.509 ns** / +0.053 ns | **+0.545 ns** / +0.012 ns |
| ps7_init.tcl vs the scrubber build | identical | identical |

Comparison: the scrubber r119d_test uses 4,725 LUT for the whole design, and r119d_prod has WNS +0.055 ns.
The SEM_ER whole design is about 3.8x smaller, and SEM_ER has about 9x the timing slack. For the per-core
comparison (PLAN §7: sem_0 against `scrubber_ip` alone), take the `scrubber_ip` row of the r119d_prod
hierarchical report. Both arms share the 60 AXI-converter SRLs in the dynamic columns (RISKS R3).
The worst setup path runs from the harness to SEM (`wp_reg` -> sem_0).

## Files (`build_out/out_<name>/`, archived copies in `builds/<name>_sem-ip-20261127/` with MANIFEST.txt)
| file | SEM_ER sha256 | SEM_R sha256 |
|---|---|---|
| .bit | 0240932fbb3dd4e8d18a88113684788b6e0a147c12e6541dc38537ebe6cf9448 | 2691b72524e190c924d528677b2e69cf6fd67e18eb1ba4b4c19525a50d82b736 |
| .msk | 08188d3aca1424308c3847748d16aff220367bf9f4e6c1f56e5038f71ebcdec6 | b0682b6055a719af371e62d87dc2358ba112c9f57e7ffc64b46c02b17f044558 |
| .ebd | 9cc87bb72598b665a3a6916742aeb3587b01f2f2bf105979e82e3d616fa81bc9 | 2efdcbff31d42502f77207a07619301758bee36dc4eff99af4cc80766c49a404 |
| .ll | d922091be6701fc7213b3ce131bc4d2d86b408945eb2cd95baf63f6fe4d37fc3 | cf9e5c513ed2fd1162923cb27b6b5ee102707edf0a735b9f4c6b088d593ca637 |
| _routed.dcp | 2d604040a98bd5f92cd84c6f0706dc073f5d17833bac7f1c2e2a70bf101ee02b | 03fd547ac3a8bcacbb6d3cb280c76bbaf5b8e9faddd2f75d9c5dace9d149d23d |
| payload (FDRI) | e6369cb6f7ba15b2dee7d236c596ffdcd451d71ec4430cafd0afe96a378e0570 | 6e5f7040d0d9a67b64da39d50858a312a51dc98bc750d4ddee2b6ef75b8c69d0 |
- archive_build.sh: "maps: ok (payload identical)" for both builds. There is no .ltx because the design has no ILA.
- Reports: `utilization_hier.rpt`, `utilization.rpt`, `timing_summary.rpt`, `ram.rpt`, `BUILD.txt`, `build.log`.

## Lists regenerated against the real builds (`lists/SEM_{ER,R}_*.tcl`, header `SEM_LIST_BIT=<bit sha>`)
- List A: single 102, colend 30, w50ecc 30, w50hclk 10, sham 16, ctrl 8, neg_refuse 4, neg_masked 3,
  self 1. The SEM build masks one row fewer than the scrubber did, and one row lands in a SEM frame.
  The build has 13 self frames.
- Capacity: 12 events. Prediction: SEM_R 6 C / 6 U, SEM_ER 12 C.
- Replay: 655 events. Prediction: SEM_R 583 C / 72 U, SEM_ER 610 C / 45 U. 2 events are self, and there are
  123 frame clashes within blocks.
