#!/usr/bin/env bash
# r120b_build.sh <name> [mref] - r117_build.sh for Rev. 1.20b (r120b_build.tcl: 2 threads; vivado under nice 19; logs in /tmp/claude-1000/r120b/build).
# hard-codes the main tree). The caller sets the configuration (sed on RTL) and restores it.
# Output: bitstream/<name>.bit, builds/<name>_<rev>/ (archive_build.sh), log in /tmp/claude-1000/integ/.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
VIV=${VIV:-/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin}
XDC=$ROOT/vivado/scrubber2025/scrubber2025.srcs/constrs_1/new/scrubber_injection_wrapper.xdc
RUN=$ROOT/vivado/scrubber2025/scrubber2025.runs/impl_1
LOGD=${LOGD:-/tmp/claude-1000/r120b/build}; mkdir -p "$LOGD" "$ROOT/bitstream"
name=${1:?name}; [ "${2:-}" = mref ] && export R117_UPDATE_MREF=1
cp "$XDC" "$LOGD/xdc.bak.$name"
grep -vi "mark_debug\|dbg_hub\|create_debug\|connect_debug\|set_property C_CLK\|probe" "$LOGD/xdc.bak.$name" > "$XDC"
( cd "$LOGD" && nice -n 19 "$VIV/vivado" -mode batch -source "$HERE/r120b_build.tcl" -log "$LOGD/vivado_$name.log" -journal "$LOGD/vivado_$name.jou" > "$LOGD/build_$name.log" 2>&1 )
cp "$LOGD/xdc.bak.$name" "$XDC"
if grep -q "write_bitstream Complete" "$LOGD/build_$name.log" "$RUN/runme.log" 2>/dev/null; then
  cp "$RUN/scrubber_injection_wrapper.bit" "$ROOT/bitstream/$name.bit"
  "$HERE/archive_build.sh" "$name" --root "$ROOT" --dest "$ROOT/builds" > "$LOGD/archive_$name.log" 2>&1 || echo "$name: WARNING archive_build failed ($LOGD/archive_$name.log)"
  echo "$name: WNS $(grep -m1 -A2 'WNS(ns)' $RUN/*timing_summary_routed.rpt | tail -1 | awk '{print $1}')"
else echo "$name: BUILD FAILED"; grep -hE "^ERROR" "$LOGD/build_$name.log" "$RUN/runme.log" 2>/dev/null | head -5; fi
echo "BUILD DONE $name"
