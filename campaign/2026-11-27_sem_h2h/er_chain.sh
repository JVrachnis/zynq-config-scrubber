#!/usr/bin/env bash
. /tmp/semenv.sh; cd /home/jvra/Unipi/thesis-extras/sem-ip
pkill -x xsdb; pkill -x hw_server; sleep 2
$X harness/sem_scan2.tcl > $HOUT/F1c_scan2.log 2>&1
$HOUT/run_arm.sh ER LB LC LK LR
