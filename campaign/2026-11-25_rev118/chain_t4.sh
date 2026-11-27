#!/usr/bin/env bash
# waits for T3, starts the T4 screen only if T2 / T3 show no STOP condition (rc 0 on the JTAG steps, HOLD_OK, no fire)
cd "$(dirname "$0")"
while ! grep -q "^T3 done" t3_hold.out 2>/dev/null; do sleep 10; done
ok=1
grep -q "^T2_01 rc=0" t2_noreg.out || ok=0
grep -q "^T2_03 rc=0" t2_noreg.out || ok=0
grep -q "^T3_02 rc=0" t3_hold.out || ok=0
grep -aq "verdict=HOLD_OK" T3_01_hold_r118_test.log || ok=0
grep -aq "verdict=IDLE_QUIET" T2_04_wdinfo_after_stratA_r118_test.log || ok=0
grep -aq "verdict=IDLE_QUIET" T3_04_wdinfo_after_capacity_r118_test.log || ok=0
if [ $ok = 1 ]; then ./t4_screen.sh r118_test > t4_screen.out 2>&1; else echo "chain stopped: a T2/T3 condition is not met $(date '+%T')" > t4_screen.out; fi
