#!/usr/bin/env bash
# S6: stratified list A on r117d_prod (204 rows, 172 injected). NO JTAG adjudication is possible on the prod build
# (TEST_MODE 0: no TEST_FREEZE hand-off, the ICAP is never released for a readback) - a note line says so at the
# top of the log; the restore evidence is the per-vector injector readback (column `exact`).
. "$(dirname "$0")/common.sh"
VEC=$L/campaign_vectors_r117d_prod.tcl; NROWS=$(grep -c "^  {" "$VEC")
n=$(last_idx VL S6_01_stratA_r117d_prod*.log)
if [ "$n" -lt "$NROWS" ]; then
  log=S6_01_stratA_r117d_prod_from$((n + 1))$A
  ( for i in $(seq 100); do if [ -e $log.log ]; then echo "# NOTE: r117d_prod has no TEST_FREEZE hand-off - NO JTAG readback adjudication is possible for this step; restore evidence = per-vector injector readback (column exact) only" >> $log.log; break; fi; sleep 0.1; done ) &
  TMO=2400 $F run $log r117d_prod campaign_v3.tcl 400 r117d_prod $((n + 1)) "$VEC" 1 1; echo "campaign rc=$?"
fi
n=$(last_idx VL S6_01_stratA_r117d_prod*.log)
[ "$n" -ge "$NROWS" ] || { echo "S6 incomplete: $n of $NROWS rows"; exit 1; }
echo "S6 complete: $n rows on r117d_prod (no JTAG adjudication possible on this build)"
