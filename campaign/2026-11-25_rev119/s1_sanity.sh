#!/usr/bin/env bash
# Stage 3 item 1 (canary OFF): vl_validate, JTAG baseline, idle 120 s with the pins, canary status, boot test x3
cd "$(dirname "$0")"; F=./fl.sh; B=${1:-r119_test}; P=$PWD/../2026-11-25_pins
export VLV_COLEND="0x401AA2 18 0x00200000 0x401B00 0x401AA3 20 0x8 0x401B01 0x001AA3 31 0x2 0x001B01 0x401B1D 35 0x00004000 0x401B81 0x401BA8 50 0x8 0x401BA9 0x401BA9 50 0x8 0x800000 0x001BA8 50 0x8 0x001BA9 0x001BA9 50 0x8 0x400000"
echo "S1 start $(date '+%F %T') $(uptime)"
$F run S1_01_vl_validate_$B $B vl_validate.tcl;          echo "S1_01 rc=$? $(date '+%T') $(uptime)"
$F rb  S1_02_rb_baseline_$B $B;                          echo "S1_02 rc=$? $(date '+%T')"
TMO=400 $F run S1_03_idle120_$B $B $P/pins_idle.tcl 120 attach; echo "S1_03 rc=$? $(date '+%T') $(uptime)"
TMO=60 $F run S1_04_canstat_$B $B $PWD/canstat.tcl attach;     echo "S1_04 rc=$? $(date '+%T')"
TMO=400 $F run S1_05_boot30x3_$B $B $P/pe_boot2.tcl 30 30 30;  echo "S1_05 rc=$? $(date '+%T') $(uptime)"
echo "S1 done $(date '+%F %T') $(uptime)"
