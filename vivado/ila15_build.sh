#!/usr/bin/env bash
# ila15_build.sh <name>  - diagnostic ILA bitstream of THIS tree (insert_ila15.tcl); not a record build.
# Output: bitstream/<name>.bit + .ltx; the Vivado project and XDC are restored from git afterwards.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
VIV=${VIV:-/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin}
XDC=$ROOT/vivado/scrubber2025/scrubber2025.srcs/constrs_1/new/scrubber_injection_wrapper.xdc
RUN=$ROOT/vivado/scrubber2025/scrubber2025.runs/impl_1
LOGD=${LOGD:-/tmp/claude-1000/integ}; mkdir -p "$LOGD"; name=${1:?name}
cp "$XDC" "$LOGD/xdc.bak.$name"
grep -vi "mark_debug\|dbg_hub\|create_debug\|connect_debug\|set_property C_\|set_property ALL_PROBE\|probe" "$LOGD/xdc.bak.$name" > "$XDC"
( cd "$LOGD" && "$VIV/vivado" -mode batch -source "$HERE/insert_ila15.tcl" -log "$LOGD/vivado_$name.log" -journal "$LOGD/vivado_$name.jou" -tclargs "$ROOT/vivado/scrubber2025/scrubber2025.xpr" > "$LOGD/build_$name.log" 2>&1 )
grep -a "^PROBE\|^MISS\|^CONST\|^TOTAL\|^SYNTH\|^IMPL" "$LOGD/build_$name.log"
if grep -q "write_bitstream Complete" "$RUN/runme.log" 2>/dev/null; then
  cp "$RUN/scrubber_injection_wrapper.bit" "$ROOT/bitstream/$name.bit"
  cp "$RUN/scrubber_injection_wrapper.ltx" "$ROOT/bitstream/$name.ltx" 2>/dev/null || cp "$RUN/debug_nets.ltx" "$ROOT/bitstream/$name.ltx"
  echo "$name: WNS $(grep -m1 -A2 'WNS(ns)' $RUN/*timing_summary_routed.rpt | tail -1 | awk '{print $1}')"
else echo "$name: BUILD FAILED"; grep -hE "^ERROR" "$LOGD/build_$name.log" "$RUN/runme.log" 2>/dev/null | head -5; fi
git -C "$ROOT" checkout -- vivado/scrubber2025
echo "ILA BUILD DONE $name $(date +%T)"
