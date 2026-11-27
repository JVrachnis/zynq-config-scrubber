#!/usr/bin/env bash
# S5: three-arm supervised self-upset on r119d_test with BOTH verdicts per trial: pins_sup.tcl (PINS_ARMS=6211) logs the
# host (AXI) verdict (VLS) and the pins-only verdict (PSUP: HEARTBEAT / SELF_FAULT pins) of the same trial, plus the
# fabric canary page and the SELF_FAULT source (hs / wdu / can) when SF is first seen and at the end.
# N = 500 = 300 essential : 100 true-control : 50 sham : 50 ctrl, window 6000 ms, fresh board before every trial,
# fabric canary ON THROUGH the trials (R119_CANARY_HW=1, canary-aware accounting of lib.tcl raw_snap).
# A block ends on any fatal (DEAD / BLIND / ALIVE_UNHEALED / *_FP*) or any pin alarm -> reprogram + whole-device JTAG
# baseline (S5_rb_b<k>; .bin deleted when clean) before the next trial. Resumable (last VLS row). Budget S5_BUDGET s
# (default 5 h) per attempt: at the deadline the step ends cleanly with the trials done (arms interleaved 6:2:1:1).
. "$(dirname "$0")/common.sh"
export PINS_ARMS=6211 R119_CANARY_HW=1 RB_DROP_CLEAN=1
N=500; WIN=6000; SEED=20261127; LIST=$L/selfupset_targets_r119d_test.out
DEADLINE=$(( $(date +%s) + ${S5_BUDGET:-18000} )); nofwd=0; nfatal=0; nrbbad=0
while :; do
  n=$(last_idx VLS S5_sup_b*.log)
  [ "$n" -ge "$N" ] && break
  [ "$(date +%s)" -ge "$DEADLINE" ] && { P "S5 budget reached at trial $n of $N - ending the step with a partial count"; break; }
  [ -e "$HERE/STOP" ] && { echo "STOP file - S5 interrupted at trial $n"; exit 1; }
  k=$(( $(ls S5_sup_b*.log 2>/dev/null | wc -l) + 1 )); name=$(printf "S5_sup_b%03d" $k)
  TMO=6000 $F run $name r119d_test pins_sup.tcl $N "$LIST" $WIN $SEED $n; echo "$name rc=$? ($(grep -a '^BLOCK' $name.log | tail -1)) load $(load)"
  n2=$(last_idx VLS S5_sup_b*.log)
  if [ "$n2" -le "$n" ]; then nofwd=$((nofwd + 1)); P "ATTENTION S5 $name made no progress (trial $n); $nofwd in a row"
    [ $nofwd -ge 3 ] && { echo "S5: three blocks without progress at trial $n"; exit 1; }; sleep 15; continue; fi
  nofwd=0
  stop=$(grep -a "^BLOCK" $name.log | tail -1 | sed 's/.*stop=//')
  if [ -n "$stop" ] && [ "$stop" != none ]; then nfatal=$((nfatal + 1))
    rbn=$(printf "S5_rb_b%03d" $k); rbcheck $rbn r119d_test; jr=$?
    [ $jr -ne 0 ] && nrbbad=$((nrbbad + 1))
  fi
done
n=$(last_idx VLS S5_sup_b*.log); v=$(voidpct S5_sup_b*.log)
[ "$v" -gt 5 ] && P "ATTENTION S5 VOID $v % > 5 % over the step (load $(load))"
echo "S5 complete: $n of $N trials, VOID $v %; blocks ended by a fatal / pin alarm this attempt: $nfatal, JTAG baseline not clean / not obtained: $nrbbad"
