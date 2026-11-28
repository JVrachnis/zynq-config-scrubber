#!/bin/bash
# s5w.sh - step 5 (b) ON/OFF protocol on 0x401820 w82 b9 (par-calc-granted stall type on r120_test), (c) re-test of
# three further stall bits with a 100 s window, canoff + JTAG attach; then S4_04 canary idle 600 s (task brief).
export HLOCK_OWNER=claude-r120-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120/campaign/2026-11-28_r120_fl; D=$PWD; ROOT=$(cd ../.. && pwd); B=r120_test
CAN="0x401B81 18 15"
ok() { [ -e STOP ] && { echo "STOP file"; exit 0; }; }
echo "W start $(date '+%T') $(uptime)"
RUN_CANARY="$CAN" TMO=900 ./fl.sh run S5_04_wdlive_can1_$B $B $D/wd_test_live.tcl 3 60000 0x401820 82 9; echo "S5_04 rc=$? $(date '+%T') $(uptime)"; ok
TMO=900 ./fl.sh run S5_05_wdlive_can0_$B $B $D/wd_test_live.tcl 3 60000 0x401820 82 9; echo "S5_05 rc=$? $(date '+%T') $(uptime)"; ok
TMO=1500 ./fl.sh run S5_06_wdlive100_can0_$B $B $D/wd_test_live.tcl 1 100000 0x40129C 44 30 0x40131E 60 6 0x401823 85 29; echo "S5_06 rc=$? $(date '+%T') $(uptime)"; ok
./fl.sh canoff S5_07a_canoff_$B $B; echo "S5_07a rc=$?"
./fl.sh rb S5_07_rb_after_wd_$B $B -; echo "S5_07 rc=$? $(date '+%T')"; ok
TMO=900 ./fl.sh run S4_04_canary_idle600_$B $B $ROOT/campaign/2026-11-25_rev119/can_idle.tcl 600 $CAN fresh; echo "S4_04 rc=$? $(date '+%T')"; ok
./fl.sh canoff S4_05a_canoff_$B $B; echo "S4_05a rc=$?"
./fl.sh rb S4_05_rb_after_canidle600_$B $B -; echo "S4_05 rc=$? $(date '+%T')"
echo "W_DONE $(date '+%T')"
