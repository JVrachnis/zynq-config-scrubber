#!/bin/bash
# S3d: three-arm block, PS recovers, host only injects and observes (A_PLAN A5 method, A_ps_supervisor/host/psup.sh)
export HLOCK_OWNER=claude-board2
D=/home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-27_board2/psup/block; mkdir -p $D
cp -p /home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-26_r119d_run/lists/selfupset_targets_r119d_test.out $D/
export N=70 WIN=8000 POLICY=0 SEED=20261127 PS_BUDGET=3600 R119_CANARY="0x401B01 48 15" R119_CANARY_HW=1
/home/jvra/Unipi/thesis-extras/board-prep/A_ps_supervisor/host/psup.sh $D r119d_test
echo BLOCK_DONE
