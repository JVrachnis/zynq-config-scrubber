#!/bin/bash
# s6b.sh - step 6 (b) ON/OFF protocol on 0x40141E w40 b4 (n=3, 100 s), canoff + JTAG attach; then s7.sh (7-9 + end).
export HLOCK_OWNER=claude-r120c-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120c/campaign/2026-11-28_r120c_fl; D=$PWD; B=r120c_test
CAN="0x401B81 65 15"
ok() { [ -e STOP ] && { echo "STOP file"; exit 0; }; }
echo "S6B start $(date '+%T') $(uptime)"
[ -e S6_03_DONE ] || { RUN_CANARY="$CAN" TMO=1500 ./fl.sh run S6_03_wdlive_can1_$B $B $D/wd_test_live.tcl 3 100000 0x40141E 40 4; echo "S6_03 rc=$? $(date '+%T') $(uptime)"; touch S6_03_DONE; }; ok
[ -e S6_04_DONE ] || { TMO=1500 ./fl.sh run S6_04_wdlive_can0_$B $B $D/wd_test_live.tcl 3 100000 0x40141E 40 4; echo "S6_04 rc=$? $(date '+%T') $(uptime)"; touch S6_04_DONE; }; ok
[ -e S6_05_DONE ] || { ./fl.sh canoff S6_05a_canoff_$B $B; echo "S6_05a rc=$?"; ./fl.sh rb S6_05_rb_after_wd_$B $B -; r=$?; echo "S6_05 rc=$r $(date '+%T')"; [ $r -ne 0 ] && { touch STOP; exit 1; }; touch S6_05_DONE; }; ok
echo "S6B_DONE $(date '+%T')"
./s7.sh
