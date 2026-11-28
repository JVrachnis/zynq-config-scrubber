#!/bin/bash
# s5s.sh - step 5 (b1) screen of the 320 wd_targets.py candidates on r120_test (canary OFF), as the r119d S3 screen,
# stall observation window 8 s (WDS_WIN), <= 10 stalls per half.
export HLOCK_OWNER=claude-r120-firstlight WDS_WIN=8000
cd /home/jvra/Unipi/fpgaMaster-r120/campaign/2026-11-28_r120_fl; L=$PWD/lists; B=r120_test
grep "^0x" $L/wd_candidates_$B.txt | awk '{print $1, $2, $3}' > $L/wd_cand.tmp
for h in 1 2; do
  [ -e STOP ] && exit 0
  if [ $h = 1 ]; then args=$(head -160 $L/wd_cand.tmp | tr '\n' ' '); else args=$(tail -n +161 $L/wd_cand.tmp | tr '\n' ' '); fi
  TMO=3600 ./fl.sh run S5_03_wdscreen${h}_$B $B wd_screen.tcl 10 $args; echo "screen$h rc=$? $(date '+%T') $(uptime)"
done
rm -f $L/wd_cand.tmp
cat S5_03_wdscreen*.log | grep -a "^SCR .* STALL " | awk '{print $3, substr($4, 2), substr($5, 2)}' | sort -u > $L/wd_stall_bits_$B.txt
echo "stall bits: $(wc -l < $L/wd_stall_bits_$B.txt)"; echo S5S_DONE
