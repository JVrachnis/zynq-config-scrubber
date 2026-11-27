#!/bin/bash
export HLOCK_OWNER=claude-followup
cd /home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-27_followup; D=$PWD
echo "W start $(date '+%T') $(uptime)"
RUN_CANARY="0x401B01 48 15" ./fl.sh run W1_wdlive_can1_r119d_test r119d_test $D/wd_test_live.tcl 3 60000 0x40169C 78 4; echo "W1 rc=$? $(date '+%T') $(uptime)"
[ -e STOP ] && exit 0
./fl.sh run W2_wdlive_can0_r119d_test r119d_test $D/wd_test_live.tcl 3 60000 0x40169C 78 4; echo "W2 rc=$? $(date '+%T') $(uptime)"
./fl.sh canoff W3_canoff_r119d_test r119d_test; echo "W3 rc=$?"
./fl.sh rb W4_rb_after_wd_r119d_test r119d_test -; echo "W4 rc=$? $(date '+%T') $(uptime)"
echo W_DONE
