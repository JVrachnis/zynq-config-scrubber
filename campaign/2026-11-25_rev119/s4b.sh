#!/usr/bin/env bash
# Stage 3 item 4 (second half): list A with the fabric canary ON (default ::VL(canary_hw) 0: off around each record
# injection), canary status after, JTAG after (attach)
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=${1:-r119_test}
export R119_CANARY="0x401B81 20 15" R119_CANARY_HW=0
echo "S4B start $(date '+%F %T') $(uptime)"
TMO=2400 $F run S4_03_stratA_canon_$B $B campaign_v3.tcl 400 $B 1 $L/campaign_vectors_$B.tcl 1 1; echo "S4_03 rc=$? $(date '+%T') $(uptime)"
TMO=60 $F run S4_04_canstat_after_$B $B $PWD/canstat.tcl attach; echo "S4_04 rc=$?"
$F rb S4_05_rb_after_canon_$B $B -; echo "S4_05 rc=$?"
echo "S4B done $(date '+%F %T') $(uptime)"
