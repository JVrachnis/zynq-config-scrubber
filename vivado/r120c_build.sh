#!/usr/bin/env bash
# r120c_build.sh <name> [mref] - r117_build.sh for Rev. 1.20c (+ golden parity bank guard, gpm_guard.tcl) (r120c_build.tcl: 2 threads; vivado under nice 19; logs in /tmp/claude-1000/r120c/build).
# hard-codes the main tree). The caller sets the configuration (sed on RTL) and restores it.
# Output: bitstream/<name>.bit, builds/<name>_<rev>/ (archive_build.sh), log in /tmp/claude-1000/integ/.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
VIV=${VIV:-/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin}
XDC=$ROOT/vivado/scrubber2025/scrubber2025.srcs/constrs_1/new/scrubber_injection_wrapper.xdc
RUN=$ROOT/vivado/scrubber2025/scrubber2025.runs/impl_1
LOGD=${LOGD:-/tmp/claude-1000/r120c/build}; mkdir -p "$LOGD" "$ROOT/bitstream"
name=${1:?name}; [ "${2:-}" = mref ] && export R117_UPDATE_MREF=1
cp "$XDC" "$LOGD/xdc.bak.$name"
grep -vi "mark_debug\|dbg_hub\|create_debug\|connect_debug\|set_property C_CLK\|probe" "$LOGD/xdc.bak.$name" > "$XDC"
( cd "$LOGD" && nice -n 19 "$VIV/vivado" -mode batch -source "$HERE/r120c_build.tcl" -log "$LOGD/vivado_$name.log" -journal "$LOGD/vivado_$name.jou" > "$LOGD/build_$name.log" 2>&1 )
cp "$LOGD/xdc.bak.$name" "$XDC"
# Rev. 1.20c: the guard verdict of the OOC synthesis (TCL.POST): missing or FAIL = build failed
OOCD=$ROOT/vivado/scrubber2025/scrubber2025.runs/scrubber_injection_scrubber_wrapper_0_0_synth_1
cp "$OOCD/gpm_guard.log" "$LOGD/gpm_guard_$name.log" 2>/dev/null || echo "GPM_GUARD: FAIL no verdict (gpm_guard.log missing in $OOCD)" > "$LOGD/gpm_guard_$name.log"
echo "$name: $(tail -1 "$LOGD/gpm_guard_$name.log")"
if grep -q "^GPM_GUARD: PASS" "$LOGD/gpm_guard_$name.log" && grep -q "write_bitstream Complete" "$LOGD/build_$name.log" "$RUN/runme.log" 2>/dev/null; then
  cp "$RUN/scrubber_injection_wrapper.bit" "$ROOT/bitstream/$name.bit"
  "$HERE/archive_build.sh" "$name" --root "$ROOT" --dest "$ROOT/builds" > "$LOGD/archive_$name.log" 2>&1 || echo "$name: WARNING archive_build failed ($LOGD/archive_$name.log)"
  A=$(sed -n 's/^archive_build: .* -> //p' "$LOGD/archive_$name.log" | head -1); [ -n "$A" ] && [ -d "$A" ] && cp "$LOGD/gpm_guard_$name.log" "$A/gpm_guard.log"
  echo "$name: WNS $(grep -m1 -A2 'WNS(ns)' $RUN/*timing_summary_routed.rpt | tail -1 | awk '{print $1}')"
else echo "$name: BUILD FAILED"; grep -hE "^ERROR" "$LOGD/build_$name.log" "$RUN/runme.log" 2>/dev/null | head -5; fi
echo "BUILD DONE $name"
