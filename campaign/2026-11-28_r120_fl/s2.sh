#!/bin/bash
# s2.sh - step 2 list A on r120_test (canary OFF, JTAG attach after) and on r120_prod (injector readback per row);
#         step 3 last column 5 x 7 on r120_test (rb_event_cycle full full, plain planting, JTAG after)
export HLOCK_OWNER=claude-r120-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120/campaign/2026-11-28_r120_fl; L=$PWD/lists
ok() { [ -e STOP ] && { echo "STOP file"; exit 0; }; }
echo "S2 start $(date '+%T') $(uptime)"
TMO=2400 ./fl.sh run S2_01_stratA_r120_test r120_test campaign_v3.tcl 400 r120_testA 1 $L/campaign_vectors_r120_test.tcl 1 0; echo "S2_01 rc=$? $(date '+%T') $(uptime)"; ok
./fl.sh rb S2_02_rb_after_stratA_r120_test r120_test -; echo "S2_02 rc=$? $(date '+%T')"; ok
TMO=2700 ./fl.sh run S2_03_stratA_r120_prod r120_prod campaign_v3.tcl 400 r120_prodA 1 $L/campaign_vectors_r120_prod.tcl 1 1; echo "S2_03 rc=$? $(date '+%T') $(uptime)"; ok
EV="@0x401B88,24,0x40 @0x401A84,20,0x8/0x401B84,27,0x8 @0x401BA8,50,0x8 @0x401BA9,50,0x8 @0x001BA8,50,0x8 @0x001BA9,50,0x8 @0x401A84,20,0x8/0x401AA3,20,0x8"
ALL=""; for i in 1 2 3 4 5; do ALL="$ALL $EV"; done
RB_PREP_TMO=1500 ./fl.sh ev S3_01_lastcol_5x7_r120_test r120_test - $ALL; echo "S3_01 rc=$? $(date '+%T') $(uptime)"
echo "S2_DONE $(date '+%T')"
