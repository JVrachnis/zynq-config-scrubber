#!/usr/bin/env bash
# Unattended night run. Each step: select bitstream, run, archive log.
set -u
ROOT=/home/jvra/Unipi/fpgaMaster; VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
OUT=$ROOT/campaign/2026-09-04_night; mkdir -p $OUT
BIT=$ROOT/bitstream/scrubber_injection_wrapper.bit
cd $ROOT/vivado
step() { # name bitstream script [args]
  local name=$1 bit=$2 script=$3; shift 3
  echo "=== $name  $(date +%H:%M)  (bit=$bit)"
  cp $ROOT/bitstream/night_$bit.bit $BIT
  pkill -x hw_server; pkill -x xsdb; sleep 4
  timeout 7200 $VIV/xsdb $script "$@" > $OUT/$name.log 2>&1
  grep -a "=== \|RESULT\|SUPERVISED\|SOAK\|REPLAY" $OUT/$name.log | tail -2
}
# wait for the builds
while ! grep -q "BUILDS DONE" /tmp/build_night.log; do sleep 30; done
cat /tmp/build_night.log
step 01_guard        test   guardtest.tcl
step 02_campaign_v2  test   campaign_v2.tcl 150 test
step 03_campaign_v2  prod   campaign_v2.tcl 150 prod
step 04_w091b        test   w091b.tcl
step 05_supervised   test   selfupset_sup.tcl 200
step 06_replay_S2    test   replay.tcl 2 655 301
step 07_replay_S4    s4g64  replay.tcl 4 300
step 08_campaign_S4  s4g64  campaign_v2.tcl 60 s4g64
step 09_soak         test   soak.tcl 120
# ILA on the handler for cern0: rebuild test synth (S=2 restored), insert ILA, hunt
echo "=== 10_ila13 build $(date +%H:%M)"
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
timeout 300 $VIV/xsdb /tmp/prog.tcl > $OUT/10_prog.log 2>&1
./hunt13.sh 25 > $OUT/10_hunt.log 2>&1
tail -3 $OUT/10_hunt.log
cp /tmp/ila_cern0_fail.csv $OUT/ 2>/dev/null
echo "=== NIGHT DONE $(date +%H:%M)"
