#!/usr/bin/env bash
# hrun.sh <logname> <xsdb|vivado|sh> <script> [args...]
# One board step with the board lock held; log to campaign/2026-11-23_harness/ (or $HOUT).
# Every log starts with a provenance header (what ran, on which tree) - METHODS_AUDIT §5.2.
#   HKEEP=1  keep hw_server alive after the step (a following step shares the JTAG session state)
#   TMO=<s>  timeout (default 3000 s)
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd); VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
OUT=${HOUT:-$ROOT/campaign/2026-11-23_harness}; mkdir -p "$OUT"
LOCK=/tmp/board.lock
name=$1; tool=$2; script=$3; shift 3
if [ -e $LOCK ] && [ "$(cat $LOCK)" != "${HLOCK_OWNER:-}" ]; then echo "board locked by $(cat $LOCK)"; exit 1; fi
if [ -e "$OUT/$name.log" ]; then echo "$OUT/$name.log exists - refusing to overwrite"; exit 1; fi
[ -z "${HLOCK_OWNER:-}" ] && echo "$name" > $LOCK
cd $ROOT/vivado
{
  echo "=== $name $(date '+%F %T') $tool $script $*"
  echo "# git=$(git -C $ROOT rev-parse --short HEAD)$(git -C $ROOT diff --quiet -- vivado rtl || echo +dirty) branch=$(git -C $ROOT rev-parse --abbrev-ref HEAD)"
  echo "# script_sha256=$(sha256sum "$script" 2>/dev/null | cut -c1-16) lib_sha256=$(sha256sum lib.tcl | cut -c1-16) host=$(hostname)"
} > "$OUT/$name.log"
[ -z "${HKEEP_IN:-}" ] && { pkill -x hw_server; pkill -x xsdb; sleep 3; }
case $tool in
  xsdb)   timeout ${TMO:-3000} $VIV/xsdb "$script" "$@" >> "$OUT/$name.log" 2>&1 ;;
  vivado) timeout ${TMO:-3000} $VIV/vivado -mode batch -nojournal -log "$OUT/${name}_vivado.log" -source "$script" -tclargs "$@" >> "$OUT/$name.log" 2>&1 ;;
  sh)     timeout ${TMO:-3000} bash "$script" "$@" >> "$OUT/$name.log" 2>&1 ;;
esac
rc=$?
echo "--- $name finished $(date '+%F %T') rc=$rc" >> "$OUT/$name.log"
[ -z "${HKEEP:-}" ] && { pkill -x hw_server; pkill -x xsdb; }
[ -z "${HLOCK_OWNER:-}" ] && rm -f $LOCK
exit $rc
