#!/usr/bin/env bash
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=r119d_test; CAN="0x401B01 48 15"
echo "S7 start $(date '+%F %T') $(uptime)"
$F rb S7_01_rb_baseline_$B $B; echo "S7_01 rc=$? $(date '+%T')"
TMO=900 $F run S7_02_canary_cand_$B $B campaign_v3.tcl 400 $B 1 $L/canary_cand_$B.tcl 1 1; echo "S7_02 rc=$? $(date '+%T') $(uptime)"
TMO=900 $F run S7_03_canary_idle600_$B $B $PWD/can_idle.tcl 600 $CAN fresh; echo "S7_03 rc=$? $(date '+%T') $(uptime)"
$F rb S7_04_rb_after_idle_$B $B -; echo "S7_04 rc=$?"
echo "S7 done $(date '+%F %T') $(uptime)"
[ -e STOP ] && exit 0
CAN="$CAN" P6_BUDGET=2100 ./s6_sup.sh $B > s6_sup.out 2>&1
