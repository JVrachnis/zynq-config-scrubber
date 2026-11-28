#!/usr/bin/env bash
# F1c scan-period check, F0 10-min idle soak, readback after the soak (SEM_ER)
. /tmp/semenv.sh; cd /home/jvra/Unipi/thesis-extras/sem-ip
pkill -x xsdb; pkill -x hw_server; sleep 2
$X harness/sem_scan.tcl > $HOUT/F1c_scan.log 2>&1
$X harness/sem_idle.tcl 600 0 > $HOUT/F0_idle600.log 2>&1
harness/sem_rb.sh F0_rb_after_idle - clean
echo "f0b done rc=$? $(date '+%T')"
