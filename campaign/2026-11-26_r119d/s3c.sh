#!/usr/bin/env bash
# Stage 3 continued (2026-11-26): waits for s3a; re-runs S3_05/S3_06 (killed by the driver dry test); item 4 pins
# block (s3b.sh); item 3: re-screen of trial 75's neighbours (canary OFF, 4 s), then for every bit of the class
# (BLIND, skip_active=1, heartbeat alive: trial 75 + screen hits + today's pins block) n=3 canary ON (6 s) and n=3
# canary OFF (10 s) with blind.tcl; JTAG (reprogram) at the end.
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=r119d_test; CAN="0x401B01 48 15"
while ! grep -q "^S3A done" s3a.out; do sleep 20; done
echo "S3C start $(date '+%F %T') $(uptime)"
R119_CANARY="$CAN" R119_CANARY_HW=0 TMO=2400 $F run S3_05b_stratA_can0_$B $B campaign_v3.tcl 400 ${B}A_can0 1 $L/campaign_vectors_$B.tcl 1 0
                                                                     echo "S3_05b rc=$? $(date '+%T') $(uptime)"
$F canoff S3_06b_canoff_$B $B > /dev/null 2>&1
$F rb  S3_06b_rb_after_A0_$B $B -;                                   echo "S3_06b rc=$? $(date '+%T')"
[ -e STOP ] && exit 0
./s3b.sh > s3b.out 2>&1;                                             echo "S3B rc=$? $(date '+%T') $(tail -1 s3b.out)"
[ -e STOP ] && exit 0
NB="0x401490:47:0 0x401490:47:1 0x401490:47:2 0x401490:47:3 0x401490:47:5 0x401490:47:6 0x401490:47:7 0x401490:46:3 0x401490:46:4 0x401490:46:5 0x401490:48:4 0x401490:48:5 0x401490:48:6 0x401491:47:4 0x40148E:47:4"
TMO=1200 $F run S3_10_blind_screen_$B $B $PWD/blind.tcl 1 off $CAN 4000 $NB; echo "S3_10 rc=$? $(date '+%T') $(uptime)"
# class members: screen hits (skip seen, host canary dead after the window, no SF) + pins-block BLIND rows with skip=1 and no HB alarm
hits=$(grep -a "^BLINDRES" S3_10_blind_screen_$B.log | awk '{t=$2; s=""; h=""; f=""; for(i=1;i<=NF;i++){ if($i ~ /^skip_ms_ub=/) s=substr($i,12); if($i ~ /^host_canary_after=/) h=substr($i,19); if($i ~ /^sf_ms_ub=/) f=substr($i,10)} if(s!="-1" && h=="0" && f=="-1") print t}')
pins=$(grep -ah "^PSUP" S3_09_sup_b*.log 2>/dev/null | awk -F, '$8=="BLIND" && $13=="-1" && $0 ~ /skip=1/ {print $3":"$4":"$5}')
BITS=$(echo "0x401490:47:4 $hits $pins" | tr ' ' '\n' | grep . | sort -u | head -5 | tr '\n' ' ')
echo "S3C class bits: $BITS (screen hits: $hits | pins block: $pins)"
TMO=1800 $F run S3_11_blind_on_$B  $B $PWD/blind.tcl 3 on  $CAN 6000  $BITS; echo "S3_11 rc=$? $(date '+%T') $(uptime)"
TMO=1800 $F run S3_12_blind_off_$B $B $PWD/blind.tcl 3 off $CAN 10000 $BITS; echo "S3_12 rc=$? $(date '+%T') $(uptime)"
$F rb  S3_13_rb_final_$B $B;                                          echo "S3_13 rc=$? $(date '+%T')"
echo "S3C done $(date '+%F %T') $(uptime)"
