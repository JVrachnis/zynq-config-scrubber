#!/usr/bin/env bash
# rb_event_cycle.sh <name> <bit> <held|full> <full|words> <events.tcl|-> <event>...
# One rb_cycle.sh with rb_event.tcl as the staging script, then rb_compare.py against the
# bitstream that was programmed (its .msk is looked up in builds/ by sha256):
#   held -> the JTAG readback must show EXACTLY the bits the events asked for (--expect)
#   full -> the JTAG readback must be clean after the corrections         (--expect-clean)
# Writes <name>.log, <name>.bin, <name>_compare.txt in campaign/2026-11-23_harness (or $HOUT).
# Exit status = rb_compare's (0 as expected, 1 not as expected, 2 self-check failed).
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd); OUT=${HOUT:-$ROOT/campaign/2026-11-23_harness}
name=$1; bit=$2; mode=$3; shift 3
[ -f "$bit" ] || { echo "need the bitstream file (attach mode is not attributable)"; exit 2; }
sha=$(sha256sum "$bit" | cut -d' ' -f1)
msk=""; for m in $ROOT/builds/*/MANIFEST.txt; do
  if grep -q "$sha" "$m"; then msk=$(ls $(dirname $m)/*.msk | head -1); fi; done
[ -n "$msk" ] || { echo "no builds/*/MANIFEST.txt lists $sha - run archive_build.sh first"; exit 2; }
post=release; [ "$mode" = held ] && post=keephold
RB_PREP=rb_event.tcl RB_PREP_TMO=${RB_PREP_TMO:-900} $ROOT/vivado/rb_cycle.sh "$name" "$bit" $post -- "$mode" "$@" || exit 2
cd $ROOT/vivado
exp=$(grep -a '^EXPECT' "$OUT/$name.log" | tail -1 | cut -d' ' -f2-)
frames=$(echo $exp | tr ' ' '\n' | cut -d: -f1 | sort -u | paste -sd,)
if [ "$mode" = held ]; then
  python3 rb_compare.py "$OUT/$name.bin" --bit "$bit" --msk "$msk" --expect $exp --frames "$frames" --list 60 > "$OUT/${name}_compare.txt" 2>&1
else
  python3 rb_compare.py "$OUT/$name.bin" --bit "$bit" --msk "$msk" --expect-clean --list 60 > "$OUT/${name}_compare.txt" 2>&1
fi
rc=$?
echo "rb_compare rc=$rc" >> "$OUT/${name}_compare.txt"
exit $rc
