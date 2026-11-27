#!/usr/bin/env bash
# ila15_run.sh <tag> <far> <word> <mask> [bitname]  - one ILA capture of a PLAIN single on the ILA bitstream:
#   xsdb programs bitstream/<bitname>.bit (default r117b_ila15), vivado arms the core (trigger: the
#   handler stores an entry), xsdb plants the bit, vivado uploads campaign/2026-11-24_rev117/<tag>.csv
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd); VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
OUT=$ROOT/campaign/2026-11-24_rev117; tag=$1; far=$2; word=$3; mask=$4; bn=${5:-r117b_ila15}
LOCK=/tmp/board.lock; [ -e $LOCK ] && { echo "board locked by $(cat $LOCK)"; exit 1; }; echo "$tag" > $LOCK
cd $ROOT/vivado
pkill -x hw_server; pkill -x xsdb; sleep 2; $VIV/hw_server -d > /dev/null 2>&1; sleep 3
{ echo "=== $tag $(date '+%F %T') ila15_run $far $word $mask bit=$bn sha256=$(sha256sum $ROOT/bitstream/$bn.bit | cut -c1-16) git=$(git -C $ROOT rev-parse --short HEAD)"
  HBIT=$ROOT/bitstream/$bn.bit timeout 120 $VIV/xsdb ila15_plant.tcl prog 2>&1
  rm -f /tmp/ila_armed
  ILA_LTX=$ROOT/bitstream/$bn.ltx ILA_CSV=$OUT/$tag.csv ILA_ARMED=/tmp/ila_armed timeout 240 $VIV/vivado -mode batch -nojournal -log /tmp/claude-1000/integ/ila_arm_$tag.log -source ila_arm15.tcl > /tmp/claude-1000/integ/ila_arm_$tag.out 2>&1 &
  VP=$!
  for i in $(seq 1 90); do [ -e /tmp/ila_armed ] && break; sleep 1; done
  [ -e /tmp/ila_armed ] && echo "armed after ${i}s" || echo "NOT ARMED"
  HBIT=$ROOT/bitstream/$bn.bit timeout 120 $VIV/xsdb ila15_plant.tcl plant $far $word $mask 2>&1
  wait $VP; grep -a "CSV written\|TIMEOUT\|ERROR\|armed" /tmp/claude-1000/integ/ila_arm_$tag.out
  echo "--- $tag finished $(date '+%F %T')"; } > "$OUT/$tag.log" 2>&1
pkill -x hw_server; pkill -x xsdb; rm -f $LOCK
tail -4 "$OUT/$tag.log"
