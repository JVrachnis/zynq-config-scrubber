#!/usr/bin/env bash
# Stage 3 items 2 + 3 on r119_test (canary OFF): last-column set 5 x 7 (plain, JTAG), list A (JTAG after),
# canary candidates 20x each through the AXI injector (JTAG after)
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=${1:-r119_test}
EV="@0x401B88,24,0x40 @0x401A84,20,0x8/0x401B84,27,0x8 @0x401BA8,50,0x8 @0x401BA9,50,0x8 @0x001BA8,50,0x8 @0x001BA9,50,0x8 @0x401A84,20,0x8/0x401AA3,20,0x8"
ALL=""; for i in 1 2 3 4 5; do ALL="$ALL $EV"; done
echo "S2 start $(date '+%F %T') $(uptime)"
RB_PREP_TMO=1500 $F ev S2_01_lastcol_5x7_$B $B - $ALL;  echo "S2_01 rc=$? $(date '+%T') $(uptime)"
TMO=2400 $F run S2_02_stratA_$B $B campaign_v3.tcl 400 $B 1 $L/campaign_vectors_$B.tcl 1 1; echo "S2_02 rc=$? $(date '+%T') $(uptime)"
$F rb S2_05_rb_after_stratA_$B $B -;                     echo "S2_05 rc=$?"
TMO=1200 $F run S3_01_canary_cand_$B $B campaign_v3.tcl 400 $B 1 $L/canary_cand_$B.tcl 1 1; echo "S3_01 rc=$? $(date '+%T') $(uptime)"
$F rb S3_02_rb_after_cand_$B $B -;                       echo "S3_02 rc=$?"
echo "S2 done $(date '+%F %T') $(uptime)"
