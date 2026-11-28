#!/bin/bash
# s6.sh - step 6 hit storm with the CTRL b18 test limit on r120_test, canary OFF
export HLOCK_OWNER=claude-r120-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120/campaign/2026-11-28_r120_fl; B=r120_test; LIST=$PWD/lists/campaign_vectors_$B.tcl
echo "HS start $(date '+%T') $(uptime)"
./fl.sh rb H0_rb_baseline_$B $B; echo "H0 rc=$? $(date '+%T')"
TMO=1800 ./fl.sh run H1_hs120_$B $B "$PWD/hs120.tcl" "$LIST" 8 80 3; echo "H1 rc=$? $(date '+%T') $(uptime)"
./fl.sh rb H2_rb_after_$B $B -; echo "H2 rc=$? $(date '+%T')"
echo "HS_DONE $(date '+%T')"
