#!/usr/bin/env bash
# r119_builds.sh [names...]  - the three Rev. 1.19 builds (r118_builds.sh with r119 names; r117_build.tcl now adds the canary source and re-applies r118e_bd_pins.tcl after the module-reference update), one after the other, each with
# update_module_reference (README 1.5: a wrapper generic changed by sed needs it) and the mode
# VERIFIED from the out-of-context synthesis log. RTL and the Vivado project are restored after
# each configuration. Summary lines "CFG <name> ..." in $LOGD/r118_builds.log.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
export LOGD=${LOGD:-/tmp/claude-1000/integ}; mkdir -p "$LOGD"
W=$ROOT/rtl/v1.8/scrubber_wrapper.vhd; P=$ROOT/rtl/v1.8/scrubber_ip_pkg.vhd
OOC=$ROOT/vivado/scrubber2025/scrubber2025.runs/scrubber_injection_scrubber_wrapper_0_0_synth_1/runme.log
SUM=$LOGD/r119_builds.log
[ $# -eq 0 ] && set -- r119_prod r119_s4g64 r119_test
for name in "$@"; do
  cp "$W" "$LOGD/wrapper.keep"; cp "$P" "$LOGD/pkg.keep"
  case $name in
    *_prod)  sed -i -E 's/(TEST_MODE_G\s*:\s*boolean\s*:=\s*)true/\1false/' "$W" ;;
    *_s4g64) sed -i -E 's/(constant subgroups_per_group_c\s*:\s*integer\s*:=\s*)2/\14/' "$P" ;;
  esac
  echo "CFG $name start $(date '+%T') rtl-diff-lines=$(git -C $ROOT diff --stat -- rtl | tail -1)" >> "$SUM"
  "$HERE/r117_build.sh" "$name" mref >> "$SUM" 2>&1
  echo "CFG $name mode: $(grep -ao 'TEST_MODE_G bound to: [0-9a-z]*\|CANARY_PERIOD_G bound to: [0-9]*\|CANARY_ENABLE_G bound to: [0-9a-z]*' "$OOC" | sort -u | tr '\n' ' ') $(grep -ao 'subgroups_per_group bound to: [0-9]*' "$OOC" | sort -u | tr '\n' ' ') $(grep -ao 'max_frames_per_group bound to: [0-9]*' "$OOC" | sort -u | tr '\n' ' ')" >> "$SUM"
  cp "$OOC" "$LOGD/ooc_synth_$name.log"
  cp "$LOGD/wrapper.keep" "$W"; cp "$LOGD/pkg.keep" "$P"
  echo "CFG $name end $(date '+%T')" >> "$SUM"
done
# Rev. 1.18: the block design is NOT restored: the wrapper has a new pin (HEARTBEAT); the last configuration built
# (s4g64 = test mode) leaves the module reference as it must be committed.
echo "ALL BUILDS DONE $(date '+%T')" >> "$SUM"
