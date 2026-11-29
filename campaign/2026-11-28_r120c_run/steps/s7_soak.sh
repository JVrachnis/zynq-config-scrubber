#!/usr/bin/env bash
# S7: soak on r120c_test until 08:00 local on 2026-11-29 (fixed; state/soak_end; cut earlier: write an earlier epoch), blocks of
# <= 60 min (soak.tcl <min> list A <seed+k>), fabric canary ON (default canary_hw 0), each block followed by canary off
# + JTAG readback (attach, no reprogram; clean .bin deleted). Cut cleanly with: touch STOP (checked between blocks).
# An injection-endurance exercise, not a beam soak.
. "$(dirname "$0")/common.sh"
export RB_DROP_CLEAN=1
if [ ! -e state/soak_end ]; then
  date -d "2026-11-29 08:00" +%s > state/soak_end; fi
END=$(cat state/soak_end); fails=0; done_blocks=0
while :; do
  [ -e "$HERE/STOP" ] && { P "S7 STOP file - soak ends"; break; }
  rem=$(( (END - $(date +%s)) / 60 ))
  [ $rem -lt 12 ] && break
  min=$((rem - 5)); [ $min -gt 60 ] && min=60
  k=$(( $(ls S7_soak_b[0-9][0-9]_r120c_test*.log 2>/dev/null | wc -l) + 1 )); name=$(printf "S7_soak_b%02d_r120c_test" $k)
  TMO=$((min * 60 + 900)) $F run $name r120c_test soak.tcl $min "$L/campaign_vectors_r120c_test.tcl" $((20261128 + k)); rc=$?
  if grep -aq "^=== VL SOAK" $name.log; then fails=0; done_blocks=$((done_blocks + 1)); P "S7 $name: $(grep -a '^=== VL SOAK' $name.log | cut -c1-200) | $(grep -a '^longest stretch' $name.log | cut -c1-60) | load $(load)"
  else fails=$((fails + 1)); P "ATTENTION S7 $name did not finish (rc=$rc); $fails in a row"; [ $fails -ge 3 ] && { echo "S7: three soak blocks failed in a row"; exit 1; }; sleep 20; continue; fi
  v=$(voidpct $name.log); [ "$v" -gt 5 ] && P "ATTENTION S7 $name VOID $v % > 5 % (load $(load)) - block not evidence"
  rbcheck $(printf "S7_soak_b%02d_rb" $k) r120c_test -
done
echo "S7 complete: $done_blocks soak block(s) this attempt, until $(date -d @$END '+%F %T')"
