#!/usr/bin/env bash
# Stage 3 item 1: sanity on r118_test (timeline, vl_validate, JTAG baseline, idle 360 s)
cd "$(dirname "$0")"; F=./fl.sh; B=${1:-r118_test}
export VLV_COLEND="0x401AA2 18 0x00200000 0x401B00 0x401AA3 20 0x8 0x401B01 0x001AA3 31 0x2 0x001B01 0x401B1D 35 0x00004000 0x401B81 0x401BA8 50 0x8 0x401BA9 0x401BA9 50 0x8 0x800000 0x001BA8 50 0x8 0x001BA9 0x001BA9 50 0x8 0x400000"
echo "T1 start $(date '+%F %T') $(uptime)"
$F run T1_01_timeline_$B $B r117_timeline.tcl 9;   echo "T1_01 rc=$?"
$F run T1_02_vl_validate_$B $B vl_validate.tcl;    echo "T1_02 rc=$?"
$F rb  T1_03_rb_baseline_$B $B;                    echo "T1_03 rc=$?"
echo "T1 idle start $(date '+%F %T') $(uptime)"
$F run T1_04_idle360_$B $B r118_idle.tcl 360 attach; echo "T1_04 rc=$?"
echo "T1 done $(date '+%F %T') $(uptime)"
