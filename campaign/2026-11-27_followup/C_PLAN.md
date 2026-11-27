# C - deliberate hit storm on silicon (r119d_test, S2G64), ~20 min

Threshold: `hit_storm_limit_c = 64` (rtl/v1.8/scrubber_ip_pkg.vhd:62; generic via scrubber_wrapper
HIT_STORM_LIMIT_G; r119 OOC synth log: `hit_storm_limit bound to: 64`). Counted quantity (scrubber_ip.vhd
hit_storm_p): correction episodes that WROTE since the last clean pass; at the 64th -> sticky storm_fault ->
CAPFLAGS b3, SELF_FAULT pin (EMIO b1), IRQ_F2P[0] (SPI 61); inhibit = no new episode; cleared only by reset / ack (CTRL b14).
Never exercised on silicon (HITSTORM_NOTES §7: latency, AXI b3 / ack path all "not measured").

## Method: a burst planted under HOLD_CORRECTION
The host cannot inject faster than one upset per ~65 ms (= >= 10 clean passes), so a storm cannot be made by
injection rate. Instead N single-bit upsets are planted in N distinct frames under HOLD (0x41: scan runs, error
flag filtered, no episode, passes count as clean) and released at once (0x1): every frame then needs >= 1
writing episode and no pass is clean until all are written. N = 80 > 64 must flag; N = 24 must not (bench peak
for legitimate load 40). Targets: list-A `single` rows of r119d_test (non-essential, value 0, unmasked; 101
distinct frames, 50 distinct columns; distinct columns first). Canary OFF (a canary MISS during the inhibit would
add `can` to the sf source and blur the attribution).

## Script: `hitstorm.tcl LIST 24 80 3` via `hs.sh` (fl.sh conventions; JTAG baseline before, attach after)
Arms, fresh board each: **ctrl** (HOLD 6 s, no injector) - **sham** (80 mask-0 RMW plants) - **below** (24) -
**above** x 3 (80). Per arm: sf polled every JTAG round trip for 3 s after release (t_sf upper bound); inhibit
(SCRUB_DIAG STATUS[22:17] frozen over 1 s while the frame counter moves); SELF_FAULT pin and GIC pending 61 (ID 61
enabled in the distributor, CPU interface off, as pe_irq2.tcl); per-frame audit vs the pre-images: corrected /
untouched (= pre-image ^ planted bit) / WRONG; ack -> 1.5 s -> every frame clean, sf 0, pin 0, pending clearable.

| arm | PASS | FALSIFIED by |
|---|---|---|
| ctrl, sham | sf 0, pin 0, pending 0, 0 changed frames | any flag (false alarm by HOLD/RMW), any changed frame |
| below (24) | sf 0, 24/24 corrected, 0 wrong | flag at 24 frames -> episodes/frame > 2.6 on silicon: the margin claim of §3 is wrong (the detector is not) |
| above (80) x3 | sf 1 within 3 s (report t_sf; expect ~5-220 ms), sf_src = hs only, pin 1 and pending 61 = 1 in the same read set, sf 0 while HOLD (sf_under_hold 0), inhibit (diag frozen, scan moving), corrected <= 65 and untouched > 0 (the frames past the limit are NOT written), **0 wrong**, after ack all 80 clean, sf/pin 0, pending clears | no flag (detector inert on silicon); flag but corrections continue (inhibit broken); any WRONG frame; ack does not clear or flag returns without cause; `wdu`/`can` in the source |
| H2 JTAG attach | 0 differing bits under .msk | any bit left flipped |
Board time: H0 rb 2 min; 6 arms x ~1.7 min (board_up 4 s, 80 readframes ~25 s twice, plants ~7 s, checks ~5 s)
~10 min; H2 rb 2 min; overhead ~3 min -> **~17-20 min**.
Not covered (say so): the natural S1 storm (`0x401405 w66 b3` was night-prod placement; on r119d_prod the
equivalent bit is unknown - HITSTORM_NOTES §8 step 2 still open); the PS supervisor reaction to `hs` can be added
by running the above arm once with sup.elf in POLICY 0 (A_PLAN step A5 shows the recovery path).
