#!/usr/bin/env bash
# S6: stratified list A on r119d_prod (lists/campaign_vectors_r119d_prod.tcl, generated from the prod archive), fabric
# canary ON (default canary_hw 0). NO JTAG adjudication is possible on the prod build (TEST_MODE 0: no TEST_FREEZE
# hand-off) - a note line says so in the log; restore evidence = per-vector injector readback (column exact).
# Prod WNS +0.055 ns (timing met, thin margin; Stage 2 of campaign/2026-11-26_r119d/README.md).
. "$(dirname "$0")/common.sh"
VEC=$L/campaign_vectors_r119d_prod.tcl; NROWS=$(grep -c "^  {" "$VEC")
n=$(last_idx VL S6_01_stratA_r119d_prod*.log)
if [ "$n" -lt "$NROWS" ]; then
  log=S6_01_stratA_r119d_prod_from$((n + 1))$A
  ( for i in $(seq 100); do if [ -e $log.log ]; then echo "# NOTE: r119d_prod has no TEST_FREEZE hand-off - NO JTAG readback adjudication is possible for this step; restore evidence = per-vector injector readback (column exact) only" >> $log.log; break; fi; sleep 0.1; done ) &
  TMO=2700 $F run $log r119d_prod campaign_v3.tcl 400 r119d_prod $((n + 1)) "$VEC" 1 1; echo "campaign rc=$?"
fi
n=$(last_idx VL S6_01_stratA_r119d_prod*.log)
[ "$n" -ge "$NROWS" ] || { echo "S6 incomplete: $n of $NROWS rows"; exit 1; }
v=$(voidpct S6_01_stratA_r119d_prod*.log); [ "$v" -gt 5 ] && P "ATTENTION S6 VOID $v % > 5 % (load $(load))"
echo "S6 complete: $n rows on r119d_prod, VOID $v % (no JTAG adjudication possible on this build)"
