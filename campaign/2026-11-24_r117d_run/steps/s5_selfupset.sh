#!/usr/bin/env bash
# S5: three-arm supervised self-upset on r117d_test: N=500 trials = 300 essential : 100 true-control (non-essential
# bit in a used frame) : 50 sham : 50 ctrl, window 6000 ms, fresh board before every trial (sup_block.tcl =
# selfupset_sup.tcl + resume index + stop after every fatal). After EVERY fatal trial (DEAD / BLIND /
# ALIVE_UNHEALED / *_FP*): reprogram + whole-device JTAG baseline (S5_rb_b<k>; the .bin is deleted when clean).
# Resumable (last VLS row). Budget S5_BUDGET s (default 4.5 h) per attempt: at the deadline the step ends cleanly
# with the trials done so far (the arms are interleaved 6:2:1:1, so a partial run stays balanced).
. "$(dirname "$0")/common.sh"
N=500; WIN=6000; SEED=20261124; LIST=$L/selfupset_targets_r117d_test.out
DEADLINE=$(( $(date +%s) + ${S5_BUDGET:-16200} )); nofwd=0; nfatal=0; nrbbad=0
while :; do
  n=$(last_idx VLS S5_sup_b*.log)
  [ "$n" -ge "$N" ] && break
  [ "$(date +%s)" -ge "$DEADLINE" ] && { P "S5 budget reached at trial $n of $N - ending the step with a partial count"; break; }
  [ -e "$HERE/STOP" ] && { echo "STOP file - S5 interrupted at trial $n"; exit 1; }
  k=$(( $(ls S5_sup_b*.log 2>/dev/null | wc -l) + 1 )); name=$(printf "S5_sup_b%03d" $k)
  TMO=12000 $F run $name r117d_test "$HERE/sup_block.tcl" $N "$LIST" $WIN $SEED $n; echo "$name rc=$? ($(grep -a '^BLOCK' $name.log | tail -1))"
  n2=$(last_idx VLS S5_sup_b*.log)
  if [ "$n2" -le "$n" ]; then nofwd=$((nofwd + 1)); P "ATTENTION S5 $name made no progress (trial $n); $nofwd in a row"
    [ $nofwd -ge 3 ] && { echo "S5: three blocks without progress at trial $n"; exit 1; }; sleep 15; continue; fi
  nofwd=0
  stop=$(grep -a "^BLOCK" $name.log | tail -1 | sed 's/.*stop=//')
  if [ -n "$stop" ] && [ "$stop" != none ]; then nfatal=$((nfatal + 1))
    rbn=$(printf "S5_rb_b%03d" $k); rbcheck $rbn r117d_test; jr=$?
    [ $jr -ne 0 ] && nrbbad=$((nrbbad + 1))
    for t in "" _again; do [ -e "$rbn${t}_compare.txt" ] && grep -aq "rb_compare rc=0" "$rbn${t}_compare.txt" && rm -f "$rbn$t.bin" "$rbn$t.rbd"; done
  fi
done
n=$(last_idx VLS S5_sup_b*.log)
echo "S5 complete: $n of $N trials; fatals followed by a JTAG baseline this attempt: $nfatal, of which not clean / not obtained: $nrbbad"
