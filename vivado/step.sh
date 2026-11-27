#!/usr/bin/env bash
# run ONE step: ./step.sh <name> <bitstream-tag|-> <script> [args]   (logs to campaign/2026-09-04_night/<name>.log)
set -u
ROOT=/home/jvra/Unipi/fpgaMaster; VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
OUT=$ROOT/campaign/2026-09-04_night; mkdir -p $OUT
BIT=$ROOT/bitstream/scrubber_injection_wrapper.bit
name=$1; bit=$2; script=$3; shift 3
cd $ROOT/vivado
echo "=== $name  $(date +%H:%M)  (bit=$bit)" | tee -a /tmp/night.log
echo $name > /tmp/board.lock
if [ "$script" = "ILA" ]; then
  XDC=$ROOT/vivado/scrubber2025/scrubber2025.srcs/constrs_1/new/scrubber_injection_wrapper.xdc
  cp $XDC /tmp/xdc.night2.bak
  grep -vi "mark_debug\|dbg_hub\|create_debug\|connect_debug\|set_property C_CLK\|probe" /tmp/xdc.night2.bak > $XDC
  $VIV/vivado -mode batch -source rebuild_force.tcl > $OUT/10_rebuild.log 2>&1
  $VIV/vivado -mode batch -source insert_ila13.tcl > $OUT/10_ila13.log 2>&1
  grep -a "TOTAL:\|IMPL:\|MISS" $OUT/10_ila13.log
  R=$ROOT/vivado/scrubber2025/scrubber2025.runs/impl_1
  cp $R/scrubber_injection_wrapper.bit $BIT; cp $R/scrubber_injection_wrapper.ltx $ROOT/bitstream/
  cp /tmp/xdc.night2.bak $XDC
  pkill -x hw_server; pkill -x xsdb; sleep 4
  $VIV/hw_server -d > /dev/null 2>&1; sleep 3
  timeout 300 $VIV/xsdb /home/jvra/Unipi/fpgaMaster/vivado/prog.tcl > $OUT/10_prog.log 2>&1
  ./hunt13.sh 25 > $OUT/10_hunt.log 2>&1
  tail -3 $OUT/10_hunt.log; cp /tmp/ila_cern0_fail.csv $OUT/ 2>/dev/null
else
  [ "$bit" != "-" ] && cp $ROOT/bitstream/night_$bit.bit $BIT
  pkill -x hw_server; pkill -x xsdb; sleep 4
  timeout 7200 $VIV/xsdb $script "$@" > $OUT/$name.log 2>&1
  grep -a "=== \|RESULT\|SUPERVISED\|SOAK\|REPLAY" $OUT/$name.log | tail -2
fi
rm -f /tmp/board.lock
echo "--- $name finished $(date +%H:%M)" | tee -a /tmp/night.log
