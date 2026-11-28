#!/bin/bash
# s8.sh - S5_08: canary-ON escalation check on 0x401820 w82 b9 with a 100 s window (REPS 1), canoff + JTAG; then
# step 6 (s6.sh) and step 7 (s7.sh).
export HLOCK_OWNER=claude-r120-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120/campaign/2026-11-28_r120_fl; D=$PWD; B=r120_test
RUN_CANARY="0x401B81 18 15" TMO=900 ./fl.sh run S5_08_wdlive100_can1_$B $B $D/wd_test_live.tcl 1 100000 0x401820 82 9; echo "S5_08 rc=$? $(date '+%T')"
./fl.sh canoff S5_09a_canoff_$B $B; echo "S5_09a rc=$?"
./fl.sh rb S5_09_rb_after_wd100_$B $B -; echo "S5_09 rc=$? $(date '+%T')"
[ -e STOP ] && exit 0
./s6.sh; [ -e STOP ] && exit 0
./s7.sh
echo "S8_DONE $(date '+%T')"
