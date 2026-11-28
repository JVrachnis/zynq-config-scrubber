#!/usr/bin/env bash
# fl.sh <step> <logname> <build> [args]  - one board step of the r120c first light; logs land in THIS directory.
# (clone of vivado/r117b_fl.sh with HOUT here and PLAIN planting forced for rb_event.tcl:
#  rb_event.tcl's "full" mode defaults to FROZEN planting unless RBE_PLANT is set.)
#   run  <logname> <build> <xsdb-script> [args...]     hrun.sh with HBIT = bitstream/<build>.bit
#   rb   <logname> <build> [-]                         whole-device JTAG readback vs the build's .bit/.msk
#                                                      ("-" = attach: no reprogram) -> <logname>_compare.txt
#   ev   <logname> <build> <events.tcl|-> <event>...   rb_event_cycle.sh full full (plain): events, then JTAG
#   canoff <logname> <build>                           attach, switch the fabric canary off, wait until its bit is out
# Fabric canary (Rev. 1.19): env RUN_CANARY="FAR WORD BIT" -> exported as R119_CANARY for `run` only (lib.tcl
# enables it after every board_up); `rb` / `ev` / `canoff` always run with the canary NOT requested (JTAG
# adjudication is taken with the canary off; rbcheck in steps/common.sh runs canoff before an attach readback).
# Exit status: run = the script's rc; rb / ev = rb_compare's rc (0 = clean / as expected).
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd)
export HOUT=$HERE RBE_PLANT=${RBE_PLANT:-plain}
step=$1; name=$2; build=$3; shift 3
bit=$ROOT/bitstream/$build.bit
msk=$(ls $ROOT/builds/${build}_*/$build.msk 2>/dev/null | tail -1)
unset R119_CANARY
case $step in
  run) [ -n "${RUN_CANARY:-}" ] && export R119_CANARY="$RUN_CANARY"
       HBIT=$bit "$ROOT/vivado/hrun.sh" "$name" xsdb "$@" ;;
  canoff) HBIT=$bit TMO=${TMO:-120} "$ROOT/vivado/hrun.sh" "$name" xsdb "$HERE/canoff.tcl" ;;
  rb)  b=$bit; [ "${1:-}" = "-" ] && b=-
       "$ROOT/vivado/rb_cycle.sh" "$name" "$b" release
       cd "$ROOT/vivado" && python3 rb_compare.py "$HOUT/$name.bin" --bit "$bit" --msk "$msk" --expect-clean --list 40 > "$HOUT/${name}_compare.txt" 2>&1
       rc=$?; echo "rb_compare rc=$rc" >> "$HOUT/${name}_compare.txt"
       tail -3 "$HOUT/${name}_compare.txt"; exit $rc ;;
  ev)  "$ROOT/vivado/rb_event_cycle.sh" "$name" "$bit" full full "$@"; rc=$?
       echo "rb_event_cycle rc=$rc"; tail -3 "$HOUT/${name}_compare.txt"; exit $rc ;;
esac
