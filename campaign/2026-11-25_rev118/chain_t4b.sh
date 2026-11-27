#!/usr/bin/env bash
# after T3: repeat the hold check with the corrected detection test (T3_05, pause/freeze 5 s only), JTAG, then the T4 screen
cd "$(dirname "$0")"; F=./fl.sh
while ! grep -q "^T3 done" t3_hold.out 2>/dev/null; do sleep 10; done
sleep 15
{ echo "T3b start $(date '+%F %T') $(uptime)"
  TMO=900 $F run T3_05_hold_rerun_r118_test r118_test r118_hold.tcl 40 5; echo "T3_05 rc=$?"
  $F rb T3_06_rb_after_hold_rerun_r118_test r118_test -; echo "T3_06 rc=$?"
  echo "T3b done $(date '+%F %T') $(uptime)"; } > t3b_hold.out 2>&1
ok=1
grep -q "^T2_01 rc=0" t2_noreg.out || ok=0; grep -q "^T2_03 rc=0" t2_noreg.out || ok=0
grep -q "^T3_06 rc=0" t3b_hold.out || ok=0
grep -aq "verdict=HOLD_OK" T3_05_hold_rerun_r118_test.log || ok=0
if [ $ok = 1 ]; then ./t4_screen.sh r118_test > t4_screen.out 2>&1; else echo "chain stopped: a T2/T3 condition is not met $(date '+%T')" > t4_screen.out; fi
