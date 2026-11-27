#!/usr/bin/env bash
# r117b_fl.sh <step> [args]   - Rev. 1.17b first-light steps (campaign/2026-11-24_rev117), one board step each.
#   run  <logname> <build> <xsdb-script> [args...]     hrun.sh with HBIT = bitstream/<build>.bit
#   rb   <logname> <build> [-]                         whole-device JTAG readback vs the build's .bit/.msk
#                                                      ("-" = attach: no reprogram), writes <logname>_compare.txt
#   ev   <logname> <build> <events.tcl|-> <event>...   rb_event_cycle.sh full full: events end to end, then JTAG
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd); export HOUT=$ROOT/campaign/2026-11-24_rev117
step=$1; name=$2; build=$3; shift 3
bit=$ROOT/bitstream/$build.bit
msk=$(ls $ROOT/builds/${build}_*/$build.msk 2>/dev/null | tail -1)
case $step in
  run) HBIT=$bit "$ROOT/vivado/hrun.sh" "$name" xsdb "$@" ;;
  rb)  b=$bit; [ "${1:-}" = "-" ] && b=-
       "$ROOT/vivado/rb_cycle.sh" "$name" "$b" release
       ( cd "$ROOT/vivado" && python3 rb_compare.py "$HOUT/$name.bin" --bit "$bit" --msk "$msk" --expect-clean --list 40 > "$HOUT/${name}_compare.txt" 2>&1; echo "rb_compare rc=$?" >> "$HOUT/${name}_compare.txt" )
       tail -3 "$HOUT/${name}_compare.txt" ;;
  ev)  "$ROOT/vivado/rb_event_cycle.sh" "$name" "$bit" full full "$@"; echo "rb_event_cycle rc=$?"; tail -3 "$HOUT/${name}_compare.txt" ;;
esac
