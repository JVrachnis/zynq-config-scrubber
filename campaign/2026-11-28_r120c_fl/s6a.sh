#!/bin/bash
# s6a.sh - step 6: r118_hold A/B/C, then the screen of the 320 wd_targets candidates (canary OFF, 8 s window).
export HLOCK_OWNER=claude-r120c-firstlight WDS_WIN=8000
cd /home/jvra/Unipi/fpgaMaster-r120c/campaign/2026-11-28_r120c_fl; D=$PWD; ROOT=$(cd ../.. && pwd); L=$D/lists; B=r120c_test
ok() { [ -e STOP ] && { echo "STOP file"; exit 0; }; }
[ -e S6_01_DONE ] || { TMO=400 ./fl.sh run S6_01_hold_$B $B $ROOT/vivado/r118_hold.tcl 40 60; echo "S6_01 rc=$? $(date '+%T') $(uptime)"; touch S6_01_DONE; }; ok
grep "^0x" $L/wd_candidates_$B.txt | awk '{print $1, $2, $3}' > $L/wd_cand.tmp
for h in 1 2; do
  ok; [ -e S6_02_${h}_DONE ] && continue
  if [ $h = 1 ]; then args=$(head -160 $L/wd_cand.tmp | tr '\n' ' '); else args=$(tail -n +161 $L/wd_cand.tmp | tr '\n' ' '); fi
  TMO=3600 ./fl.sh run S6_02_wdscreen${h}_$B $B wd_screen.tcl 10 $args; echo "screen$h rc=$? $(date '+%T') $(uptime)"; touch S6_02_${h}_DONE
done
rm -f $L/wd_cand.tmp
cat S6_02_wdscreen*.log | grep -a "^SCR .* STALL " | awk '{print $3, substr($4, 2), substr($5, 2)}' | sort -u > $L/wd_stall_bits_$B.txt
echo "stall bits: $(wc -l < $L/wd_stall_bits_$B.txt)"; echo S6A_DONE
