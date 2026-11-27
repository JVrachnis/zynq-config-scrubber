# B - r119d_s4g64 on silicon (first S4G64 board run since r117c_s4g64 / C3_01)

Build `builds/r119d_s4g64_a607a84+dirty`: bit 9653ebe3.. (= bitstream/r119d_s4g64.bit, checked), maps ok, WNS +0.543.
Lists regenerated today from THAT archive into `lists/` (host only, nice 19, <1 min; repo untouched):
| list | command (vivado/, run from the repo root) | result |
|---|---|---|
| `campaign_vectors_r119d_s4g64.tcl` | `gen_vectors.py --msk/--ebd/--bit <archive> --n 160 --seed 20261124 --tag r119d_s4g64 --avoid-essential --outdir lists` | 204 rows (single 102, colend 30, w50ecc 30, w50hclk 10, sham 16, ctrl 8, neg_refuse 4, neg_masked 4); body 10d03fbe (`--verify` OK); header bit 9653ebe3 / msk ca4f09b1 |
| `selfupset_targets_r119d_s4g64.out` | `selfupset_ebd.py --build <archive> --n 3000 --seed 20261124` | 3514 essential + 1171 control; ebd alignment 98.85 % at +101 (r119d_test 99.25 %) |
| `canary_pick.log` | `canary_pick.py --build <archive>` | #1 0x401B81 w26 b15 (EDGE, col 55), spares 0x001B01 w48 b15, 0x001281 w61 b15, 0x401B01 w10 b15 |
| `canary_cand_r119d_s4g64.tcl` | hand-written | 10 x 0x401B81 w26 b15 + 10 x 0x401B01 w48 b15 (the r119d_test canary; value 0 / non-ess / unmasked here too) |
Position checks on this placement (`selfupset_ebd.py --query`): all seven last-column events (0x401B88 w24 b6,
0x401A84 w20 b3, 0x401B84 w27 b3, 0x401BA8/0x401BA9/0x001BA8/0x001BA9 w50 b3, 0x401AA3 w20 b3) and all eight
VLV_COLEND positions are value 0, non-essential, unmasked -> the r119d_test strings are reused unchanged.

## Run: `s4g64.sh` (copy it + lists/ + campaign/2026-11-26_r119d/fl.sh into a new campaign dir; criteria written before)
| step | what | min | PASS | FALSIFIED / STOP |
|---|---|---|---|---|
| S0 | bitstream-match: bitstream/ = archive sha, list headers bit+msk, list body checksum, maps ok (host) | 0 | all equal | any mismatch -> do not start |
| S1_01 | `vl_validate` | 3 | 0 BAD, negatives negative | any BAD |
| S1_02 | JTAG baseline (program) | 2 | 0 differing bits under .msk | dirty |
| S1_03 | canary candidates 20 plants via AXI injector (`campaign_v3`, canary_hw 0) | 3 | 20/20 PASS (detected, corrected exact) - choose the first candidate with 10/10 | <10/10 for both -> canary OFF for S3, say so |
| S1_04/05 | canary ON idle 120 s + JTAG attach | 4 | passes 120 +-10 %, misses 0, canary_fail 0, SELF_FAULT 0; JTAG 0 bits | any miss / false SELF_FAULT |
| S2_01 | last-column set 5 x 7 events, plain, JTAG after (`ev`) | 8 | every event CORRECTED, all frames exact, veto/recount/skip 0, JTAG 0 bits. Key rows: 0x401B88 w24 b6 (30-bit mis-correction on night_s4g64) 5/5 exact; pair 0x401A84+0x401B84 (16 wrong bits on night_s4g64) 5/5, 10/10 frames | any wrong bit written (JTAG), any MISCORRECTED -> regression vs r117c_s4g64 C3_01 (10/10) |
| S3_01 | list A 204 rows, canary ON (canary_hw 0), JTAG after each FAIL as campaign_v3 does | 15 | injected 172/172 PASS, sham 16/16, ctrl 8/8, neg_refuse 4/4, neg_masked >= 3/4 (each not-negative row named), 0 VOID, final word wd=0 drops=0 skip=0, canary_fail 0 / misses 0 | any injected FAIL / MISCORRECTED, a sham/ctrl that is not OK, VOID > 5 % (= block invalid, repeat once at lower load) |
| S3_02 | final JTAG attach | 2 | 0 differing bits | any |
Total ~37 min + programming / hw_server restarts ~15 min = **~55 min**. Host load (`uptime`) logged with each step.
Comparison: row-by-row vs r119d_test list A only where the vectors coincide (different placements -> different lists):
compare tallies, not rows. S4-specific open item (not in this hour): the bench side finding (16-frame burst never
clean at S=4, HITSTORM_NOTES §6) has no silicon test script yet; `capfinal.tcl` uses the old tree paths and must be
ported before it can answer that.
