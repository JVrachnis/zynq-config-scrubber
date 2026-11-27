#!/usr/bin/env bash
# s4g64.sh <campaign_dir>   - ~1 h first silicon run of r119d_s4g64 (S4 G64, TEST_MODE 1), fl.sh conventions.
# Copy this file + lists/ into a NEW campaign dir (e.g. campaign/2026-11-27_s4g64/) together with a copy of
# campaign/2026-11-26_r119d/fl.sh (it resolves ROOT as ../.. of itself), then run it from there. Board must be free.
# Logs + chain output in that dir; `touch STOP` stops between steps.
set -u
cd "${1:-$(dirname "$0")}"; F=./fl.sh; L=$PWD/lists; B=r119d_s4g64; ROOT=$(cd ../.. && pwd)
ARC=$ROOT/builds/r119d_s4g64_a607a84+dirty
CAN="${CAN:-0x401B81 26 15}"     # canary_pick #1 on this build; spare 0x401B01 48 15 (S0 checks both)
# column-end positions of vl_validate: all eight re-checked on THIS build (selfupset_ebd --query, 2026-11-26):
# value 0, non-essential, unmasked -> the r119d_test string is valid unchanged
export VLV_COLEND="0x401AA2 18 0x00200000 0x401B00 0x401AA3 20 0x8 0x401B01 0x001AA3 31 0x00010000 0x001B01 0x401B1D 35 0x00004000 0x401B81 0x401BA8 50 0x8 0x401BA9 0x401BA9 50 0x8 0x800000 0x001BA8 50 0x8 0x001BA9 0x001BA9 50 0x8 0x400000"
EV="@0x401B88,24,0x40 @0x401A84,20,0x8/0x401B84,27,0x8 @0x401BA8,50,0x8 @0x401BA9,50,0x8 @0x001BA8,50,0x8 @0x001BA9,50,0x8 @0x401A84,20,0x8/0x401AA3,20,0x8"
ALL=""; for i in 1 2 3 4 5; do ALL="$ALL $EV"; done
ok() { [ -e STOP ] && { echo "STOP file - chain stops"; exit 0; }; }
# ---- S0 bitstream-match check (host only): the bit that will be programmed = the archive = every list header
bs=$(sha256sum $ROOT/bitstream/$B.bit | cut -d' ' -f1); as=$(sha256sum $ARC/$B.bit | cut -d' ' -f1)
ms=$(sha256sum $ARC/$B.msk | cut -c1-16)
[ "$bs" = "$as" ] || { echo "S0 FAIL bitstream/$B.bit ($bs) != archive ($as)"; exit 1; }
grep -q "bit_sha256=${bs:0:16}" $L/campaign_vectors_$B.tcl && grep -q "msk_sha256=$ms" $L/campaign_vectors_$B.tcl \
  && grep -q "bit_sha256=$bs" $L/selfupset_targets_$B.out || { echo "S0 FAIL list headers do not match bit/msk"; exit 1; }
python3 -B $ROOT/vivado/gen_vectors.py --verify $L/campaign_vectors_$B.tcl || { echo "S0 FAIL list body checksum"; exit 1; }
grep -q "maps: ok" $ARC/MANIFEST.txt || { echo "S0 FAIL archive maps"; exit 1; }
echo "S0 OK bit=${bs:0:16} msk=$ms lists match $(date '+%F %T') $(uptime)"
# ---- S1 sanity
$F run S1_01_vl_validate_$B $B vl_validate.tcl;                 echo "S1_01 rc=$? $(date '+%T') $(uptime)"; ok
$F rb  S1_02_rb_baseline_$B $B;                                 echo "S1_02 rc=$? $(date '+%T')"; ok
TMO=600 $F run S1_03_canary_cand_$B $B campaign_v3.tcl 400 ${B}_cand 1 $L/canary_cand_$B.tcl 1 0; echo "S1_03 rc=$? $(date '+%T')"; ok
TMO=400 $F run S1_04_canary_idle120_$B $B $ROOT/campaign/2026-11-25_rev119/can_idle.tcl 120 $CAN fresh; echo "S1_04 rc=$? $(date '+%T')"; ok
$F rb  S1_05_rb_after_idle_$B $B -;                             echo "S1_05 rc=$? $(date '+%T')"; ok
# ---- S2 last-column set, 5 x 7 events, plain planting, whole-device JTAG after (rb_event_cycle full full)
RB_PREP_TMO=1500 $F ev S2_01_lastcol_5x7_$B $B - $ALL;          echo "S2_01 rc=$? $(date '+%T') $(uptime)"
# follow-up fix: rb_cycle.sh exits 1 when HLOCK_OWNER is set (last line `[ -z ... ] && rm`), so rb_event_cycle.sh
# returns 2 before comparing (the record run's S2_04/S4_03 rc=2). Compare here when it did not.
if ! grep -aq "rb_compare rc=" S2_01_lastcol_5x7_${B}_compare.txt 2>/dev/null; then
  ( cd $ROOT/vivado && python3 rb_compare.py $OLDPWD/S2_01_lastcol_5x7_$B.bin --bit $ROOT/bitstream/$B.bit --msk $ARC/$B.msk --expect-clean --list 60 > $OLDPWD/S2_01_lastcol_5x7_${B}_compare.txt 2>&1; echo "rb_compare rc=$?" >> $OLDPWD/S2_01_lastcol_5x7_${B}_compare.txt )
  echo "S2_01 offline compare: $(tail -3 S2_01_lastcol_5x7_${B}_compare.txt | tr '\n' ' ')"; fi; ok
# ---- S3 list A (canary ON, suspended around record injections = canary_hw 0), JTAG after (attach)
RUN_CANARY="$CAN" R119_CANARY_HW=0 TMO=2400 $F run S3_01_stratA_$B $B campaign_v3.tcl 400 ${B}A 1 $L/campaign_vectors_$B.tcl 1 0
                                                                echo "S3_01 rc=$? $(date '+%T') $(uptime)"; ok
$F canoff S3_02a_canoff_$B $B;                                 echo "S3_02a canoff rc=$?"
$F rb  S3_02_rb_after_stratA_$B $B -;                           echo "S3_02 rc=$? $(date '+%T')"
echo "S4G64 done $(date '+%F %T') $(uptime)"
