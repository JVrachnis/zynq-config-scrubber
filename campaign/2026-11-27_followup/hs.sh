#!/usr/bin/env bash
# hs.sh <campaign_dir>  - deliberate hit-storm test on r119d_test (~20 min). Copy hs.sh + hitstorm.tcl and
# campaign/2026-11-26_r119d/fl.sh into a NEW campaign dir; list = the r119d_test list A (bit 9cde1411). Canary OFF.
set -u
cd "${1:-$(dirname "$0")}"; F=./fl.sh; B=r119d_test; ROOT=$(cd ../.. && pwd)
LIST=$ROOT/campaign/2026-11-26_r119d/lists/campaign_vectors_$B.tcl
ok() { [ -e STOP ] && { echo "STOP file - chain stops"; exit 0; }; }
grep -q "bit_sha256=$(sha256sum $ROOT/bitstream/$B.bit | cut -c1-16)" $LIST || { echo "list/bit mismatch"; exit 1; }
xzgrep -q "hit_storm_limit bound to: 64" $ROOT/campaign/2026-11-25_rev119/ooc_synth_r119_test.log.xz || echo "WARN: limit 64 not confirmed from the r119 synth log"
echo "HS start $(date '+%F %T') $(uptime)"
$F rb  H0_rb_baseline_$B $B;                                         echo "H0 rc=$? $(date '+%T')"; ok
TMO=1500 $F run H1_hitstorm_$B $B "$PWD/hitstorm.tcl" "$LIST" 24 80 3; echo "H1 rc=$? $(date '+%T') $(uptime)"; ok
$F rb  H2_rb_after_$B $B -;                                          echo "H2 rc=$? $(date '+%T')"
echo "HS done $(date '+%F %T') $(uptime)"
