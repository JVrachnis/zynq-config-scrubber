#!/usr/bin/env bash
# Stage 3 item 3: injector hold 40 s with an upset held (golden re-learn watch), pause / freeze 60 s, JTAG; capacity A-H once
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=${1:-r118_test}
echo "T3 start $(date '+%F %T') $(uptime)"
TMO=900 $F run T3_01_hold_$B $B r118_hold.tcl 40 60; echo "T3_01 rc=$?"
$F rb T3_02_rb_after_hold_$B $B -;                   echo "T3_02 rc=$?"
echo "T3_03 start $(date '+%F %T') $(uptime)"
TMO=1800 $F run T3_03_capacity_$B $B replay.tcl 2 11 1 rb plain $L/capacity_events_$B.tcl full; echo "T3_03 rc=$?"
$F run T3_04_wdinfo_after_capacity_$B $B r118_idle.tcl 20 attach; echo "T3_04 rc=$?"
echo "T3 done $(date '+%F %T') $(uptime)"
