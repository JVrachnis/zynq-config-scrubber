#!/usr/bin/env bash
# S1: stratified list B on r120c_test (204 rows, 172 injected, shares no bit with list A), fabric canary ON with the
# default canary_hw 0 (suspended around each record injection), campaign_v3 ... 1 1; then canary off + JTAG (attach).
# Resumable: continues after the last VL row already logged. > 5 % VOID -> the block is repeated ONCE (S1_01r_*) after
# waiting (<= 30 min) for the 1-min load to drop below 12.
. "$(dirname "$0")/common.sh"
VEC=$L/campaign_vectors_r120c_testB.tcl; NROWS=$(grep -c "^  {" "$VEC")
run_block() { local pre=$1; local n; n=$(last_idx VL ${pre}*.log)
  if [ "$n" -lt "$NROWS" ]; then P "S1 $pre from row $((n + 1)), load $(load)"
    TMO=2700 $F run ${pre}_from$((n + 1))$A r120c_test campaign_v3.tcl 400 r120c_testB $((n + 1)) "$VEC" 1 1; echo "campaign rc=$?"; fi
  n=$(last_idx VL ${pre}*.log); [ "$n" -ge "$NROWS" ] || { echo "S1 incomplete: $n of $NROWS rows ($pre)"; exit 1; }; }
run_block S1_01_stratB_r120c_test
v=$(voidpct S1_01_stratB_r120c_test*.log)
if [ "$v" -gt 5 ]; then P "ATTENTION S1 VOID $v % > 5 % - block invalid, repeating once at lower load"
  for i in $(seq 30); do [ "$(cut -d. -f1 /proc/loadavg)" -lt 12 ] && break; sleep 60; done
  run_block S1_01r_stratB_r120c_test; P "S1 repeat VOID $(voidpct S1_01r_stratB_r120c_test*.log) %"; fi
rbcheck S1_02_rb_after_stratB_r120c_test$A r120c_test -; jr=$?
echo "S1 complete: $NROWS rows, VOID $v %; JTAG rc=$jr (0 clean, 1 residual bits, 2 no readback)"
