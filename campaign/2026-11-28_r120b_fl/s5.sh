#!/bin/bash
# s5.sh - step 5 bank probe on r120b_test: 48 singles in bottom columns 40-55, then 8 phantom(c)+content(c+40) pairs;
# rb_event_cycle full full (PLAIN) = per-event verdict + injector restore check, then whole-device JTAG readback.
export HLOCK_OWNER=claude-r120b-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120b/campaign/2026-11-28_r120b_fl; L=$PWD/lists; B=r120b_test
ok() { [ -e STOP ] && { echo "STOP file"; exit 0; }; }
echo "S5 start $(date '+%T') $(uptime)"
[ -e S5_01_DONE ] || { RB_PREP_TMO=2400 ./fl.sh ev S5_01_bank_singles_$B $B - $(cat $L/bank_singles.txt); echo "S5_01 rc=$? $(date '+%T') $(uptime)"; touch S5_01_DONE; }; ok
[ -e S5_02_DONE ] || { RB_PREP_TMO=900 ./fl.sh ev S5_02_bank_pairs_$B $B - $(cat $L/bank_pairs.txt); echo "S5_02 rc=$? $(date '+%T') $(uptime)"; touch S5_02_DONE; }
echo "S5_DONE $(date '+%T')"
