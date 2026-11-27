#!/usr/bin/env bash
# r117b_builds.sh [names...]  - the three Rev. 1.17b record builds, one after the other, each with
# update_module_reference (README 1.5: a wrapper generic changed by sed needs it) and the mode
# VERIFIED from the out-of-context synthesis log. RTL and the Vivado project are restored after
# each configuration. Summary lines "CFG <name> ..." in $LOGD/r117b_builds.log.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
export LOGD=${LOGD:-/tmp/claude-1000/integ}; mkdir -p "$LOGD"
W=$ROOT/rtl/v1.8/scrubber_wrapper.vhd; P=$ROOT/rtl/v1.8/scrubber_ip_pkg.vhd
OOC=$ROOT/vivado/scrubber2025/scrubber2025.runs/scrubber_injection_scrubber_wrapper_0_0_synth_1/runme.log
SUM=$LOGD/r117b_builds.log
[ $# -eq 0 ] && set -- r117b_test r117b_prod r117b_s4g64
for name in "$@"; do
  cp "$W" "$LOGD/wrapper.keep"; cp "$P" "$LOGD/pkg.keep"
  case $name in
    *_prod)  sed -i -E 's/(TEST_MODE_G\s*:\s*boolean\s*:=\s*)true/\1false/' "$W" ;;
    *_s4g64) sed -i -E 's/(constant subgroups_per_group_c\s*:\s*integer\s*:=\s*)2/\14/' "$P" ;;
  esac
  echo "CFG $name start $(date '+%T') rtl-diff-lines=$(git -C $ROOT diff --stat -- rtl | tail -1)" >> "$SUM"
  "$HERE/r117_build.sh" "$name" mref >> "$SUM" 2>&1
  echo "CFG $name mode: $(grep -ao 'TEST_MODE_G bound to: [0-9a-z]*' "$OOC" | sort -u | tr '\n' ' ') $(grep -ao 'subgroups_per_group bound to: [0-9]*' "$OOC" | sort -u | tr '\n' ' ') $(grep -ao 'max_frames_per_group bound to: [0-9]*' "$OOC" | sort -u | tr '\n' ' ')" >> "$SUM"
  cp "$OOC" "$LOGD/ooc_synth_$name.log"
  cp "$LOGD/wrapper.keep" "$W"; cp "$LOGD/pkg.keep" "$P"
  echo "CFG $name end $(date '+%T')" >> "$SUM"
done
git -C "$ROOT" checkout -- vivado/scrubber2025 2>> "$SUM"
echo "ALL BUILDS DONE $(date '+%T')" >> "$SUM"
