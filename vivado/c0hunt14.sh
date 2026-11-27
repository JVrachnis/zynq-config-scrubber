#!/usr/bin/env bash
# ./c0hunt14.sh <name> <bit> <ltx> <N> <delay_ms> <pattern> [events|full]
# Per iteration: program (xsdb) -> arm ILA (vivado hw_manager) -> plant + release + verdict (xsdb).
# The ILA is armed BEFORE planting, so plant->release timing is the reproducer's own.
set -u
ROOT=/home/jvra/Unipi/fpgaMaster; VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
OUT=$ROOT/campaign/2026-11-23_ila; name=$1; BIT=$2; LTX=$3; N=$4; DELAY=$5; PAT=$6; MODE=${7:-events}
if [ -e /tmp/board.lock ]; then echo "board locked by $(cat /tmp/board.lock)"; exit 1; fi
if [ -e $OUT/$name.log ]; then echo "$name.log exists"; exit 1; fi
echo $name > /tmp/board.lock; cd $ROOT/vivado
pkill -x hw_server; pkill -x xsdb; sleep 3
$VIV/hw_server -d > /dev/null 2>&1; sleep 3
SY=/tmp/c0sync_$name
echo "=== $name $(date '+%F %T') bit=$BIT N=$N delay=$DELAY pat=$PAT mode=$MODE" > $OUT/$name.log
for i in $(seq 1 $N); do
  rm -f ${SY}_programmed ${SY}_armed ${SY}_result
  C0_SYNC=$SY timeout 400 $VIV/xsdb cern0_rate.tcl $BIT 1 $DELAY 1 $PAT > $OUT/${name}_x$i.log 2>&1 &
  XP=$!
  for k in $(seq 1 120); do [ -e ${SY}_programmed ] && break; sleep 1; done
  if [ ! -e ${SY}_programmed ]; then   # xsdb died before programming (DAP did not recover): rst -system and go on
    wait $XP; echo "iter $i: board_up failed - recovering" >> $OUT/$name.log
    timeout 120 $VIV/xsdb c0_recover.tcl $BIT > $OUT/${name}_r$i.log 2>&1; continue
  fi
  ILA_LTX=$LTX ILA_CSV=$OUT/${name}_i$i.csv ILA_ARMED=${SY}_armed ILA_MODE=$MODE \
    timeout 300 $VIV/vivado -mode batch -nojournal -log $OUT/${name}_v$i.log -source ila_arm14.tcl > /dev/null 2>&1
  wait $XP
  echo "iter $i: $(grep -a '^iter' $OUT/${name}_x$i.log | cut -c9-) | csv=$(grep -ac 'CSV written' $OUT/${name}_v$i.log)" >> $OUT/$name.log
  if [ -n "${STOP_ON_FAIL:-}" ] && grep -aq ' FAIL$' $OUT/${name}_x$i.log; then echo "FAILURE CAPTURED at iter $i" >> $OUT/$name.log; break; fi
done
echo "--- $name finished $(date '+%F %T')" >> $OUT/$name.log
pkill -x hw_server; pkill -x xsdb; rm -f /tmp/board.lock ${SY}_*
