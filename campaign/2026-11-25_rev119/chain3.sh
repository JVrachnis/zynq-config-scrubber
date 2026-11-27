#!/usr/bin/env bash
cd "$(dirname "$0")"; F=./fl.sh; B=r119_test; CAN="0x401B81 20 15"
while pgrep -f chain2.sh > /dev/null || [ -e /tmp/board.lock ]; do sleep 10; done
rm -f STOP
{ echo "S4 start $(date '+%F %T') $(uptime)"
  TMO=900 $F run S4_01_canary_idle600_$B $B $PWD/can_idle.tcl 600 $CAN fresh; echo "S4_01 rc=$? $(date '+%T') $(uptime)"
  $F rb S4_02_rb_after_idle_$B $B -; echo "S4_02 rc=$?"; } > s4.out 2>&1
[ -e STOP ] && exit 0
./s4b.sh > s4b.out 2>&1
[ -e STOP ] && exit 0
P6_BUDGET=${P6_BUDGET:-2700} ./s6_sup.sh > s6_sup.out 2>&1
