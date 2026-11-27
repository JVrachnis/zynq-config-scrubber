#!/usr/bin/env bash
# Stage 3 items 1 + 2 on r119d_test (2026-11-26): sanity, canary ON idle 300 s, list A with the canary ON (canary_hw 0
# then 1), JTAG after each. Logs in this directory; chain output in s3a.out.
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=r119d_test; CAN="0x401B01 48 15"; R=$PWD/../2026-11-25_rev119
export VLV_COLEND="0x401AA2 18 0x00200000 0x401B00 0x401AA3 20 0x8 0x401B01 0x001AA3 31 0x00010000 0x001B01 0x401B1D 35 0x00004000 0x401B81 0x401BA8 50 0x8 0x401BA9 0x401BA9 50 0x8 0x800000 0x001BA8 50 0x8 0x001BA9 0x001BA9 50 0x8 0x400000"
ok() { [ -e STOP ] && { echo "STOP file - chain stops"; exit 0; }; }
echo "S3A start $(date '+%F %T') $(uptime)"
$F run S3_01_vl_validate_$B $B vl_validate.tcl;                      echo "S3_01 rc=$? $(date '+%T') $(uptime)"; ok
$F rb  S3_02_rb_baseline_$B $B;                                      echo "S3_02 rc=$? $(date '+%T')"; ok
TMO=600 $F run S3_03_canary_idle300_$B $B $R/can_idle.tcl 300 $CAN fresh; echo "S3_03 rc=$? $(date '+%T') $(uptime)"; ok
$F rb  S3_04_rb_after_idle_$B $B -;                                  echo "S3_04 rc=$? $(date '+%T')"; ok
R119_CANARY="$CAN" R119_CANARY_HW=0 TMO=2400 $F run S3_05_stratA_can0_$B $B campaign_v3.tcl 400 ${B}A_can0 1 $L/campaign_vectors_$B.tcl 1 0
                                                                     echo "S3_05 rc=$? $(date '+%T') $(uptime)"; ok
$F rb  S3_06_rb_after_A0_$B $B -;                                    echo "S3_06 rc=$? $(date '+%T')"; ok
R119_CANARY="$CAN" R119_CANARY_HW=1 TMO=2400 $F run S3_07_stratA_can1_$B $B campaign_v3.tcl 400 ${B}A_can1 1 $L/campaign_vectors_$B.tcl 1 0
                                                                     echo "S3_07 rc=$? $(date '+%T') $(uptime)"; ok
$F rb  S3_08_rb_after_A1_$B $B -;                                    echo "S3_08 rc=$? $(date '+%T')"
echo "S3A done $(date '+%F %T') $(uptime)"
