#!/bin/bash
# s4.sh - step 4 canary candidates + canary idle 120 s on r120_test; step 5 (a) r118_hold A/B/C and (b0) screen
export HLOCK_OWNER=claude-r120-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120/campaign/2026-11-28_r120_fl; D=$PWD; ROOT=$(cd ../.. && pwd); L=$D/lists; B=r120_test
CAN="${CAN:-0x401B81 18 15}"
ok() { [ -e STOP ] && { echo "STOP file"; exit 0; }; }
echo "S4 start $(date '+%T') $(uptime)"
TMO=600 ./fl.sh run S4_01_canary_cand_$B $B campaign_v3.tcl 400 ${B}_cand 1 $L/canary_cand_$B.tcl 1 0; echo "S4_01 rc=$? $(date '+%T')"; ok
TMO=400 ./fl.sh run S4_02_canary_idle120_$B $B $ROOT/campaign/2026-11-25_rev119/can_idle.tcl 120 $CAN fresh; echo "S4_02 rc=$? $(date '+%T')"; ok
./fl.sh canoff S4_03a_canoff_$B $B; echo "S4_03a rc=$?"
./fl.sh rb S4_03_rb_after_canidle_$B $B -; echo "S4_03 rc=$? $(date '+%T')"; ok
TMO=400 ./fl.sh run S5_01_hold_$B $B $ROOT/vivado/r118_hold.tcl 40 60; echo "S5_01 rc=$? $(date '+%T') $(uptime)"; ok
TMO=900 ./fl.sh run S5_02_wdscreen6s_$B $B $D/wd_test_live.tcl 1 6000 0x40169C 78 4 0x40169B 78 5 0x40169E 78 15 0x4016A2 80 12 0x4016A2 81 6 0x4016A3 78 13 0x4016A3 79 15; echo "S5_02 rc=$? $(date '+%T') $(uptime)"
echo "S4_DONE $(date '+%T')"
