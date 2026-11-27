#!/usr/bin/env bash
# ./c0run.sh <logname> <xsdb-script> [args...]   one board step, logs to campaign/2026-11-23_ila/
set -u
ROOT=/home/jvra/Unipi/fpgaMaster; VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
OUT=$ROOT/campaign/2026-11-23_ila; mkdir -p $OUT
name=$1; script=$2; shift 2
if [ -e /tmp/board.lock ]; then echo "board locked by $(cat /tmp/board.lock)"; exit 1; fi
if [ -e $OUT/$name.log ]; then echo "$OUT/$name.log exists - refusing to overwrite"; exit 1; fi
echo $name > /tmp/board.lock
cd $ROOT/vivado
pkill -x hw_server; pkill -x xsdb; sleep 3
echo "=== $name $(date '+%F %T') $script $*" > $OUT/$name.log
timeout ${TMO:-3000} $VIV/xsdb $script "$@" >> $OUT/$name.log 2>&1
echo "--- $name finished $(date '+%F %T') rc=$?" >> $OUT/$name.log
pkill -x hw_server; pkill -x xsdb
rm -f /tmp/board.lock
