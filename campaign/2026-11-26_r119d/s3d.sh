#!/usr/bin/env bash
# 2026-11-26 12:00: re-run of s3c items S3_10..S3_13 after the blind.tcl fix (loop var BIT clobbered lib.tcl global BIT = bitstream path; all three runs failed at board_up, no trial ran)
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=r119d_test; CAN="0x401B01 48 15"
echo "S3D start $(date "+%F %T") $(uptime)"
NB="0x401490:47:0 0x401490:47:1 0x401490:47:2 0x401490:47:3 0x401490:47:5 0x401490:47:6 0x401490:47:7 0x401490:46:3 0x401490:46:4 0x401490:46:5 0x401490:48:4 0x401490:48:5 0x401490:48:6 0x401491:47:4 0x40148E:47:4"
TMO=1200 $F run S3_10b_blind_screen_$B $B $PWD/blind.tcl 1 off $CAN 4000 $NB; echo "S3_10 rc=$? $(date '+%T') $(uptime)"
# class members: screen hits (skip seen, host canary dead after the window, no SF) + pins-block BLIND rows with skip=1 and no HB alarm
hits=$(grep -a "^BLINDRES" S3_10b_blind_screen_$B.log | awk '{t=$2; s=""; h=""; f=""; for(i=1;i<=NF;i++){ if($i ~ /^skip_ms_ub=/) s=substr($i,12); if($i ~ /^host_canary_after=/) h=substr($i,19); if($i ~ /^sf_ms_ub=/) f=substr($i,10)} if(s!="-1" && h=="0" && f=="-1") print t}')
pins=$(grep -ah "^PSUP" S3_09_sup_b*.log 2>/dev/null | awk -F, '$8=="BLIND" && $13=="-1" && $0 ~ /skip=1/ {print $3":"$4":"$5}')
BITS=$(echo "0x401490:47:4 $hits $pins" | tr ' ' '\n' | grep . | sort -u | head -5 | tr '\n' ' ')
echo "S3D class bits: $BITS (screen hits: $hits | pins block: $pins)"
TMO=1800 $F run S3_11b_blind_on_$B  $B $PWD/blind.tcl 3 on  $CAN 6000  $BITS; echo "S3_11 rc=$? $(date '+%T') $(uptime)"
TMO=1800 $F run S3_12b_blind_off_$B $B $PWD/blind.tcl 3 off $CAN 10000 $BITS; echo "S3_12 rc=$? $(date '+%T') $(uptime)"
$F rb  S3_13b_rb_final_$B $B;                                          echo "S3_13 rc=$? $(date '+%T')"
echo "S3D done $(date '+%F %T') $(uptime)"
