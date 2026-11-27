#!/bin/bash
export HLOCK_OWNER=claude-board2
D=/home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-27_board2; R=/home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-26_r119d_run
cd $D
RB_PREP_TMO=900 ./fl.sh ev E1a_ev_check r119d_test $R/lists/capacity_events_r119d_test.tcl capA8_p1 capB_p1; echo "E1a rc=$?"
TMO=200 ./fl.sh run E1b_idle30 r119d_test r117_idle.tcl 30; echo "E1b rc=$?"
echo S1_DONE
