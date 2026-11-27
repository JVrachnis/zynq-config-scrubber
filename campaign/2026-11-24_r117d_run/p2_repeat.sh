#!/usr/bin/env bash
# Step 2: repeat of the r117c record items on r117d_test (last-column set 10x7 plain + stratified list A), JTAG-adjudicated.
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists
EV="@0x401B88,24,0x40 @0x401A84,20,0x8/0x401B84,27,0x8 @0x401BA8,50,0x8 @0x401BA9,50,0x8 @0x001BA8,50,0x8 @0x001BA9,50,0x8 @0x401A84,20,0x8/0x401AA3,20,0x8"
ALL=""; for i in 1 2 3 4 5 6 7 8 9 10; do ALL="$ALL $EV"; done
echo "P2 start $(date '+%F %T')"
RB_PREP_TMO=1500 $F ev P2_01b_lastcol_10x7_r117d_test r117d_test - $ALL;  echo "P2_01 rc=$?"
TMO=2400 $F run P2_02b_stratA_r117d_test r117d_test campaign_v3.tcl 400 r117d_test 1 $L/campaign_vectors_r117d_test.tcl 1 1; echo "P2_02 rc=$?"
$F rb P2_03b_rb_after_stratA_r117d_test r117d_test -;                     echo "P2_03 rc=$?"
echo "P2 done $(date '+%F %T')"
