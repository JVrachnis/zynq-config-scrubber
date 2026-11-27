#!/usr/bin/env bash
# 4c: no regression - stratified list A of this placement, JTAG after (attach)
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=${1:-r118e_test}
echo "PC start $(date '+%F %T') $(uptime)"
TMO=2400 $F run PC_01_stratA_$B $B campaign_v3.tcl 400 $B 1 $L/campaign_vectors_$B.tcl 1 1; echo "PC_01 rc=$? $(date '+%T') $(uptime)"
$F rb PC_02_rb_after_stratA_$B $B -; echo "PC_02 rc=$?"
echo "PC done $(date '+%F %T') $(uptime)"
