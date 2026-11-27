#!/usr/bin/env bash
# 4a: sanity on r118e_test (vl_validate, JTAG baseline, idle 120 s with the pins) + 4b(i) pause / release cycles
cd "$(dirname "$0")"; F=./fl.sh; B=${1:-r118e_test}
export VLV_COLEND="0x401AA2 18 0x00200000 0x401B00 0x401AA3 20 0x8 0x401B01 0x001AA3 31 0x2 0x001B01 0x401B1D 35 0x00004000 0x401B81 0x401BA8 50 0x8 0x401BA9 0x401BA9 50 0x8 0x800000 0x001BA8 50 0x8 0x001BA9 0x001BA9 50 0x8 0x400000"
echo "PA start $(date '+%F %T') $(uptime)"
$F run PA_01_vl_validate_$B $B vl_validate.tcl;      echo "PA_01 rc=$? $(date '+%T') $(uptime)"
$F rb  PA_02_rb_baseline_$B $B;                      echo "PA_02 rc=$? $(date '+%T')"
TMO=400 $F run PA_03_idle120_$B $B $PWD/pins_idle.tcl 120 attach; echo "PA_03 rc=$? $(date '+%T') $(uptime)"
TMO=200 $F run PB_01_pause_$B $B $PWD/pins_probe.tcl attach;      echo "PB_01 rc=$? $(date '+%T') $(uptime)"
echo "PA done $(date '+%F %T') $(uptime)"
