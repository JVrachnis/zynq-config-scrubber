#!/bin/bash
# step 2: list A on the re-placed prod; HBIT = the re-placed archive's bit (bitstream/ untouched)
export HLOCK_OWNER=claude-board2
D=/home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-27_board2; V=/home/jvra/Unipi/fpgaMaster-int/vivado
P=/home/jvra/Unipi/thesis-extras/prod-timing/r119d_prod_eto_a607a84+dirty
cd $D; export HOUT=$D RBE_PLANT=plain
log=P2_01_stratA_r119d_prod_eto
( for i in $(seq 100); do if [ -e $log.log ]; then echo "# NOTE: re-placed r119d_prod (ExtraTimingOpt, WNS +0.267) has no TEST_FREEZE hand-off - NO JTAG readback adjudication possible; restore evidence = per-vector injector readback only" >> $log.log; break; fi; sleep 0.1; done ) &
R119_CANARY="0x401B01 48 15" HBIT=$P/r119d_prod.bit TMO=2700 $V/hrun.sh $log xsdb campaign_v3.tcl 400 r119d_prod_eto 1 $D/lists/campaign_vectors_r119d_prod_eto.tcl 1 1
echo "P2 rc=$?"; echo S2_DONE
