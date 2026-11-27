#!/usr/bin/env bash
# Stage 1 sanity on r117d_test + watchdog test of last night's three stalling bits (17 s window, WDLIVE)
cd "$(dirname "$0")"; F=./fl.sh
export VLV_COLEND="0x401AA2 18 0x00200000 0x401B00 0x401AA3 20 0x8 0x401B01 0x001AA3 31 0x2 0x001B01 0x401B1D 35 0x00004000 0x401B81 0x401BA8 50 0x8 0x401BA9 0x401BA9 50 0x8 0x800000 0x001BA8 50 0x8 0x001BA9 0x001BA9 50 0x8 0x400000"
echo "S1 start $(date '+%F %T') $(uptime)"
$F run S1_01_timeline_r117d_test r117d_test r117_timeline.tcl 9;   echo "S1_01 rc=$?"
$F run S1_02_vl_validate_r117d_test r117d_test vl_validate.tcl;    echo "S1_02 rc=$?"
$F rb  S1_03_rb_baseline_r117d_test r117d_test;                    echo "S1_03 rc=$?"
echo "S1 wd start $(date '+%F %T') $(uptime)"
TMO=2400 $F run S1_04_wd17s_r117d_test r117d_test wd_test.tcl 5 17000 0x400D1C 69 11 0x400D1F 69 24 0x40129B 74 13; echo "S1_04 rc=$?"
echo "S1 done $(date '+%F %T') $(uptime)"
