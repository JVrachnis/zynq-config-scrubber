#!/usr/bin/env bash
# rb_cycle.sh <name> <bit|-> [post-arg] [-- far word mask ...]
# One independent JTAG readback of the whole configuration memory:
#   rb_prep.tcl (xsdb: optional program, optional plants under HOLD, freeze with hand-off)
#   rb_jtag.tcl (vivado hw_manager: readback_hw_device -> <name>.bin/.rbd)
#   rb_post.tcl (xsdb: frozen state intact? thaw; scan alive? device clean?)
# Output in campaign/2026-11-23_harness/ (or $HOUT). post-arg: keephold | release (default).
# RB_SKIP_POST=1 leaves the board frozen (for a second readback of the same state).
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd); VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
OUT=${HOUT:-$ROOT/campaign/2026-11-23_harness}; mkdir -p "$OUT"
name=$1; bit=$2; shift 2
post=release; if [ $# -gt 0 ] && [ "$1" != "--" ]; then post=$1; shift; fi
[ $# -gt 0 ] && [ "$1" = "--" ] && shift
LOCK=/tmp/board.lock
if [ -e $LOCK ] && [ "$(cat $LOCK)" != "${HLOCK_OWNER:-}" ]; then echo "board locked by $(cat $LOCK)"; exit 1; fi
if [ -e "$OUT/$name.log" ]; then echo "$OUT/$name.log exists"; exit 1; fi
[ -z "${HLOCK_OWNER:-}" ] && echo "$name" > $LOCK
cd $ROOT/vivado
L="$OUT/$name.log"
echo "=== $name $(date '+%F %T') rb_cycle bit=$bit post=$post plants=$*" > "$L"
echo "# git=$(git -C $ROOT rev-parse --short HEAD)$(git -C $ROOT diff --quiet -- vivado rtl || echo +dirty) lib_sha256=$(sha256sum lib.tcl | cut -c1-16)" >> "$L"
if [ -z "${RB_NO_RESTART:-}" ]; then pkill -x hw_server; pkill -x xsdb; sleep 3; $VIV/hw_server -d > /dev/null 2>&1; sleep 3; fi
# RB_PREP=<script>: another staging script with the same contract as rb_prep.tcl (argv 0 = bit|-,
# must end frozen with the hand-off asserted and print the "PREP handoff=1 frames_static=1" line) - rb_event.tcl
if [ -z "${RB_SKIP_PREP:-}" ]; then timeout ${RB_PREP_TMO:-300} $VIV/xsdb ${RB_PREP:-rb_prep.tcl} "$bit" "$@" >> "$L" 2>&1; fi
if grep -aq "PREP handoff=1 frames_static=1" "$L" || [ -n "${RB_SKIP_PREP:-}" ]; then
  timeout 600 $VIV/vivado -mode batch -nojournal -log "$OUT/${name}_vivado.log" -source rb_jtag.tcl -tclargs "$OUT/$name" 2>&1 | grep -a "^RB \|ERROR" >> "$L"
else echo "PREP FAILED - no readback" >> "$L"; fi
if [ -z "${RB_SKIP_POST:-}" ]; then timeout 300 $VIV/xsdb rb_post.tcl $post >> "$L" 2>&1; fi
echo "--- $name finished $(date '+%F %T')" >> "$L"
if [ -z "${RB_NO_RESTART:-}" ]; then pkill -x hw_server; pkill -x xsdb; fi
if [ -z "${HLOCK_OWNER:-}" ]; then rm -f $LOCK; fi
exit 0   # 2026-11-27 board2: was the && line above as last command -> exit 1 under HLOCK_OWNER
