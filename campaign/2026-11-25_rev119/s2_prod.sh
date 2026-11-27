#!/usr/bin/env bash
# Stage 3 item 2 (part): stratified list A on r119_prod (canary OFF), JTAG after (attach)
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=${1:-r119_prod}
echo "S2P start $(date '+%F %T') $(uptime)"
TMO=2400 $F run S2_03_stratA_$B $B campaign_v3.tcl 400 $B 1 $L/campaign_vectors_$B.tcl 1 1; echo "S2_03 rc=$? $(date '+%T') $(uptime)"
$F rb S2_04_rb_after_stratA_$B $B -; echo "S2_04 rc=$?"
echo "S2P done $(date '+%F %T') $(uptime)"
