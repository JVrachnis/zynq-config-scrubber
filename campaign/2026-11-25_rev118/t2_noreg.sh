#!/usr/bin/env bash
# Stage 3 item 2 on a TEST build: last-column set 5 x 7 (plain, JTAG) + stratified list A (JTAG after) + wdinfo
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=${1:-r118_test}
EV="@0x401B88,24,0x40 @0x401A84,20,0x8/0x401B84,27,0x8 @0x401BA8,50,0x8 @0x401BA9,50,0x8 @0x001BA8,50,0x8 @0x001BA9,50,0x8 @0x401A84,20,0x8/0x401AA3,20,0x8"
ALL=""; for i in 1 2 3 4 5; do ALL="$ALL $EV"; done
echo "T2 start $(date '+%F %T') $(uptime)"
RB_PREP_TMO=1500 $F ev T2_01_lastcol_5x7_$B $B - $ALL;  echo "T2_01 rc=$?"
echo "T2_02 start $(date '+%F %T') $(uptime)"
TMO=2400 $F run T2_02_stratA_$B $B campaign_v3.tcl 400 $B 1 $L/campaign_vectors_$B.tcl 1 1; echo "T2_02 rc=$?"
$F rb T2_03_rb_after_stratA_$B $B -;                     echo "T2_03 rc=$?"
$F run T2_04_wdinfo_after_stratA_$B $B r118_idle.tcl 20 attach; echo "T2_04 rc=$?"
echo "T2 done $(date '+%F %T') $(uptime)"
