#!/bin/bash
# s4b.sh - step 4 (b) ON/OFF protocol on 0x40141E w64 b5 (n=3, 100 s), (c) three episode-held bits canary ON (n=2,
# 100 s), canoff + JTAG attach; then step 5 (s5.sh) and step 6 (s6.sh). Resumable (*_DONE markers).
export HLOCK_OWNER=claude-r120b-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120b/campaign/2026-11-28_r120b_fl; D=$PWD; B=r120b_test
CAN="0x401B01 12 15"
ok() { [ -e STOP ] && { echo "STOP file"; exit 0; }; }
echo "S4B start $(date '+%T') $(uptime)"
[ -e S4_03_DONE ] || { RUN_CANARY="$CAN" TMO=1500 ./fl.sh run S4_03_wdlive_can1_$B $B $D/wd_test_live.tcl 3 100000 0x40141E 64 5; echo "S4_03 rc=$? $(date '+%T') $(uptime)"; touch S4_03_DONE; }; ok
[ -e S4_04_DONE ] || { TMO=1500 ./fl.sh run S4_04_wdlive_can0_$B $B $D/wd_test_live.tcl 3 100000 0x40141E 64 5; echo "S4_04 rc=$? $(date '+%T') $(uptime)"; touch S4_04_DONE; }; ok
[ -e S4_05_DONE ] || { RUN_CANARY="$CAN" TMO=3000 ./fl.sh run S4_05_wdlive_3bits_can1_$B $B $D/wd_test_live.tcl 2 100000 0x40141E 65 6 0x400D9F 38 1 0x40141F 66 28; echo "S4_05 rc=$? $(date '+%T') $(uptime)"; touch S4_05_DONE; }; ok
[ -e S4_06_DONE ] || { ./fl.sh canoff S4_06a_canoff_$B $B; echo "S4_06a rc=$?"; ./fl.sh rb S4_06_rb_after_wd_$B $B -; r=$?; echo "S4_06 rc=$r $(date '+%T')"; [ $r -ne 0 ] && { touch STOP; exit 1; }; touch S4_06_DONE; }; ok
echo "S4B_DONE $(date '+%T')"
./s5.sh; ok
./s6.sh
echo "CHAIN_DONE $(date '+%T')"
