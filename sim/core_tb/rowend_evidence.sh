#!/bin/bash
# Rev. 1.17b - discrimination evidence for the row-end bench (README A.3).
# Runs THIS tree's bench (sim/core_tb, device row end as measured on 2026-11-24)
# against the RTL of another revision, in a scratch directory; the worktree is not edited.
#
#   ./rowend_evidence.sh r117   [ghdl -g options]   RTL of commit 4d6942f (Rev. 1.17 as merged)
#   ./rowend_evidence.sh diag   [ghdl -g options]   4d6942f + campaign/2026-11-24_rev117/r117dA_diagnostic.patch
#   ./rowend_evidence.sh <ref>  [ghdl -g options]   RTL of any git ref
# Expected: r117 -> "golden-parity init never completed"; diag -> TIMEOUT on the first
# last-column check of section 2. Exit status = the simulator's. EVDIR (default /tmp/r117b_ev).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
EVDIR="${EVDIR:-/tmp/r117b_ev}"
V="${1:?variant}"; shift
case "$V" in r117|diag) REF=4d6942f ;; *) REF="$V" ;; esac
D="$EVDIR/$V"; rm -rf "$D"; mkdir -p "$D/sim/injector_tb"
git -C "$ROOT" archive "$REF" rtl | tar -x -C "$D" || exit 3
[ "$V" = diag ] && { ( cd "$D" && patch -s -p1 < "$ROOT/campaign/2026-11-24_rev117/r117dA_diagnostic.patch" ) || exit 3; }
cp -r "$HERE" "$D/sim/core_tb"; rm -rf "$D/sim/core_tb/work" "$D/sim/core_tb/core_tb" "$D/sim/core_tb"/*.o
cp "$ROOT/sim/injector_tb/unisim_stub.vhd" "$D/sim/injector_tb/"
GEN="$*" TAIL=${TAIL:-12} bash "$D/sim/core_tb/build.sh" > "$D/run.log" 2>&1; rc=$?
grep -aE "assertion failure|ALL CHECKS|section . passed|IPDBG scan range|PASS: (golden|row end|ROW END|D1)" "$D/run.log" | sed -E 's/^.*\((assertion|report) [a-z]+\): //' | cut -c1-230 | tail -${LINES_OUT:-8}
echo "rowend_evidence $V ($REF) $* : rc=$rc  log $D/run.log"
exit $rc
