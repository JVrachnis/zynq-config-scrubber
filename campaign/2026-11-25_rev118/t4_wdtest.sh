#!/usr/bin/env bash
# Stage 3 item 4b (wd_test on the stalling bits of the r118_test placement), then item 2 on r118_prod, then item 5.
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=r118_test
while pgrep -f "T4_03_wd_rescreen" > /dev/null; do sleep 5; done
echo "T4b start $(date '+%F %T') $(uptime)"
# second-half candidates 1-37 again (valid rows in T4_02, but one fire happened there that no row shows: wd_abs column now)
TMO=900 $F run T4_04_wd_rescreen_h2_1_37_$B $B wd_screen.tcl 6 $(sed -n 161,197p $L/wd_cand_all_r118_test.txt | tr '\n' ' '); echo "T4_04 rc=$? $(date '+%T')"
TMO=3600 $F run T4_05_wd_test_auto_$B $B wd_test.tcl 5 auto 0x401322 62 1  0x40141D 79 30  0x401223 55 18  0x4011A2 53 8  0x40149B 79 22  0x40131C 60 15; echo "T4_05 rc=$? $(date '+%T') $(uptime)"
TMO=1200 $F run T4_06_wd_test_esc_$B $B wd_test.tcl 5 esc 0x40149B 79 5; echo "T4_06 rc=$? $(date '+%T') $(uptime)"
$F rb T4_07_rb_after_wd_$B $B -; echo "T4_07 rc=$?"
echo "T2 prod start $(date '+%F %T') $(uptime)"
TMO=2400 $F run T2_05_stratA_r118_prod r118_prod campaign_v3.tcl 400 r118_prod 1 $L/campaign_vectors_r118_prod.tcl 1 1; echo "T2_05 rc=$?"
$F run T2_06_wdinfo_after_stratA_r118_prod r118_prod r118_idle.tcl 20 attach; echo "T2_06 rc=$?"
echo "T2 prod done $(date '+%F %T') $(uptime)"
T5_BUDGET=${T5_BUDGET:-1800} ./t5_selfupset.sh > t5_selfupset.out 2>&1
echo "chain done $(date '+%F %T') $(uptime)"
