#!/usr/bin/env bash
# Stage 3 items 4 + 5 on r119_test: canary ON at idle 10 min (then OFF, JTAG attach), busy-capture plants with the
# canary ON (n=3) and OFF (n=3), JTAG after reprogram
cd "$(dirname "$0")"; F=./fl.sh; B=${1:-r119_test}; CAN="0x401B81 20 15"
EV="0x00148C,49,0x00100010 0x00148E,55,0x00100010"
echo "S45 start $(date '+%F %T') $(uptime)"
TMO=900 $F run S4_01_canary_idle600_$B $B $PWD/can_idle.tcl 600 $CAN fresh; echo "S4_01 rc=$? $(date '+%T') $(uptime)"
$F rb S4_02_rb_after_idle_$B $B -;                       echo "S4_02 rc=$?"
TMO=600 $F run S5_01_busy_on_$B $B $PWD/busy.tcl 3 on $CAN 6000 $EV;   echo "S5_01 rc=$? $(date '+%T') $(uptime)"
TMO=600 $F run S5_02_busy_off_$B $B $PWD/busy.tcl 3 off $CAN 6000 $EV; echo "S5_02 rc=$? $(date '+%T') $(uptime)"
$F rb S5_03_rb_reprog_$B $B;                               echo "S5_03 rc=$?"
echo "S45 done $(date '+%F %T') $(uptime)"
