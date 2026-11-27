#!/usr/bin/env bash
# T6: directed leftovers (ack re-arm on a WD_UNRECOVERABLE bit; what 0x40131C really stops), then the final board state:
# r118_test programmed, whole-device JTAG readback clean, scrubber running, idle 30 s quiet.
cd "$(dirname "$0")"; F=./fl.sh; B=r118_test
while pgrep -f "t4_wdtest.sh" > /dev/null; do sleep 5; done
echo "T6 start $(date '+%F %T') $(uptime)"
TMO=300 $F run T6_01_ack_$B $B r118_ack.tcl 0x40141D 79 30;            echo "T6_01 rc=$?"
TMO=300 $F run T6_02_probe_40131C_$B $B r118_probe.tcl 0x40131C 60 15; echo "T6_02 rc=$?"
$F rb T6_03_rb_final_$B $B;                                            echo "T6_03 rc=$?"
$F run T6_04_idle_final_$B $B r118_idle.tcl 30 attach;                 echo "T6_04 rc=$?"
echo "T6 done $(date '+%F %T') $(uptime); lock: $(ls /tmp/board.lock 2>&1 | head -1); xsdb/hw_server: $(pgrep -x xsdb | wc -l)/$(pgrep -x hw_server | wc -l)"
