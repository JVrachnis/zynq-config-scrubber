#!/usr/bin/env bash
# S1: stratified campaign, independent list B, on r117d_test (204 rows, 172 injected), then JTAG readback (attach).
# Resumable: continues after the last VL row already logged.
. "$(dirname "$0")/common.sh"
VEC=$L/campaign_vectors_r117d_testB.tcl; NROWS=$(grep -c "^  {" "$VEC")
n=$(last_idx VL S1_01_stratB_r117d_test*.log)
if [ "$n" -lt "$NROWS" ]; then
  TMO=2400 $F run S1_01_stratB_r117d_test_from$((n + 1))$A r117d_test campaign_v3.tcl 400 r117d_testB $((n + 1)) "$VEC" 1 1
  echo "campaign rc=$?"
fi
n=$(last_idx VL S1_01_stratB_r117d_test*.log)
[ "$n" -ge "$NROWS" ] || { echo "S1 incomplete: $n of $NROWS rows"; exit 1; }
rbcheck S1_02_rb_after_stratB_r117d_test$A r117d_test -; jr=$?
echo "S1 complete: $n rows; JTAG rc=$jr (0 clean, 1 residual bits, 2 no readback)"
