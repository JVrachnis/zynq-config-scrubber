#!/usr/bin/env bash
# Step 1 (pre-run sanity on r117d_test): timeline, vl_validate, JTAG baseline, idle 120 s.
cd "$(dirname "$0")"; F=./fl.sh
export VLV_COLEND="0x401AA2 18 0x00200000 0x401B00 0x401AA3 20 0x8 0x401B01 0x001AA3 31 0x2 0x001B01 0x401B1D 35 0x00004000 0x401B81 0x401BA8 50 0x8 0x401BA9 0x401BA9 50 0x8 0x800000 0x001BA8 50 0x8 0x001BA9 0x001BA9 50 0x8 0x400000"
echo "P1 start $(date '+%F %T')"
$F run P1_01_timeline_r117d_test r117d_test r117_timeline.tcl 9;   echo "P1_01 rc=$?"
$F run P1_02_vl_validate_r117d_test r117d_test vl_validate.tcl;    echo "P1_02 rc=$?"
$F rb  P1_03_rb_baseline_r117d_test r117d_test;                    echo "P1_03 rc=$?"
$F run P1_04_idle120_r117d_test r117d_test r117_idle.tcl 120 attach; echo "P1_04 rc=$?"
echo "P1 done $(date '+%F %T')"
