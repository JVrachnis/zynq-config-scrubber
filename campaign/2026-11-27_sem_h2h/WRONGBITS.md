# Wrong-bit writes in F5/F6 (CERN replay): cause (offline analysis, 2026-11-27)

**Verdict: SEM wrote wrong bits.** Each one is a frame-ECC miscorrection. An odd number of planted bits (3, or 11 for CERN_204) in one frame produces a syndrome equal to that of a single, unplanted neighbouring bit. SEM reports `SED OK` and flips that bit, and its own monitor report names it. The frame CRC then fails and SEM declares the event UNCORRECTABLE.

## Evidence
1. **Planted = source.** The rows in `lists/SEM_{ER,R}_replay_events_S2_pne_r119d_test.tcl` are word-for-word identical to the scrubber's `replay_events_S2_pne_r119d_test.tcl` (e.g. CERN_365: 0x00199C w44 0x70000000 = b28-30; 0x00199D w44 0x38000000 = b27-29). The `N C0..` echoes in `rows_*_LR.csv` match the list one-to-one. None of the 6 wrong bits was planted.
2. **SEM names the wrong bit itself (same in both modes)** (`rows_ER_LR.csv` / `rows_R_LR.csv`, monitor field):
   - CERN_365: `SED OK PA 0000199C WD 2C BT 1F COR` (w44 b31); `PA 0000199D WD 2C BT 1A` (w44 b26).
   - CERN_369: `PA 00001BA2 WD 4E BT 1F` (w78 b31); `PA 00001BA3 WD 4E BT 1A` (w78 b26).
   - CERN_204: `PA 00001BA2 WD 49 BT 0F` (w73 b15). The planted bits in that frame are w73 {6,14,22,30,31} and w74 {6,14,15,22,30,31}.
   - CERN_287 (ER only): `PA 00401B1D WD 14 BT 1F` (w20 b31). The planted bits there are b28-30. Each of these reports is followed by `CRC` then `FC 60` (UNCORRECTABLE).
3. **The miscorrection follows from the code.** The syndrome is linear in bit position: syn(28)^syn(29)^syn(30) = syn(31), and syn(27)^syn(28)^syn(29) = syn(26). An odd-weight error passes the overall parity check, so SEM treats it as a single error.
4. **Not dynamic or masked.** The stop-row readbacks are compared under the build's .msk (`rb_*_LR_row277_compare.txt`: `vs bitstream under .msk`, w44 xor 0xF0000000 / 0x3C000000 = planted residue + SEM's bit, CLB). Neither the 600 s idle soak nor the sham rows showed any changes.
5. **Not the reflash.** SEM reports the flip before any readback. The readback still shows the planted residue, so there was no reprogram in between.
6. **Why the bits are identical in both modes.** SED correction uses the same ECC in both modes. CERN_287 differs because in SEM_R the DED in 0x401B1C stops SEM before it reaches 0x401B1D (`adj_R_LR.csv`: residual 5, wrong 0).

## Thesis sentence
"On 4 of 300 CERN-2018 replay events (SEM_R: 3) SEM wrote 6 (5) bits that were not part of the upset: three or more upset bits in one frame had the same ECC syndrome as a single neighbouring bit, so SEM 'corrected' that bit, as its own report shows, before its CRC check declared the event uncorrectable; the 2-D scrubber wrote no wrong bits on the same events."
