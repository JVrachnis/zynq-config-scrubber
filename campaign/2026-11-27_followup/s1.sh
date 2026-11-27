#!/bin/bash
export HLOCK_OWNER=claude-followup
D=/home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-27_followup; V=/home/jvra/Unipi/fpgaMaster-int/vivado
cd $D
TMO=200 ./fl.sh run S1a_idle30_normal r119d_test $V/r117_idle.tcl 30; echo "S1a rc=$?"
TMO=200 ./fl.sh run S1b_idle30_attach r119d_test $V/r117_idle.tcl 30 attach; echo "S1b rc=$?"
TMO=200 ./fl.sh run S1c_idlepc30_attach r119d_test $D/idle_pc.tcl 30 attach; echo "S1c rc=$?"
echo S1_DONE
