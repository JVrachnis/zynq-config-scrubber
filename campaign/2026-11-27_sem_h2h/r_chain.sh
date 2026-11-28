#!/usr/bin/env bash
# F6: SEM_R (repair mode). Waits for the SEM_ER chain (pid $1) to end, then calibration + JTAG events, then campaigns.
. /tmp/semenv.sh; S=/home/jvra/Unipi/thesis-extras/sem-ip; cd $S
while kill -0 $1 2>/dev/null; do sleep 10; done
[ -e $HOUT/STOP ] && exit 0
export HBIT=$(ls $S/builds/SEM_R_*/SEM_R.bit)
echo "$(date '+%F %T') START R_F1" >> $HOUT/progress_R.log
pkill -x xsdb; pkill -x hw_server; sleep 2
$X harness/sem_calibrate.tcl lists/SEM_R_campaign_vectors_r119d_test.tcl 8 1 > $HOUT/R_F1b_calib.log 2>&1
grep -a "CALIB SUMMARY" $HOUT/R_F1b_calib.log >> $HOUT/progress_R.log
harness/sem_rb.sh R_F1_ev1 - event 0x000D23 84 0x00400000 < /dev/null
harness/sem_rb.sh R_F1_ev2 - event 0x401191 84 0x00100000 < /dev/null
harness/sem_rb.sh R_F1_ev3 - event 0x40150D 98 0x00000020 < /dev/null
grep -a "landing rc" $HOUT/R_F1_ev?.log >> $HOUT/progress_R.log
$HOUT/run_arm.sh R LB LK LC LR
