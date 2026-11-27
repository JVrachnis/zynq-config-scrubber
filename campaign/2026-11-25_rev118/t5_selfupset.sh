#!/usr/bin/env bash
# Stage 3 item 5: supervised self-upset on r118_test, essential arm (8 essential : 1 sham : 1 ctrl per ten), window 6000 ms,
# fresh board before every trial, PINOBS line after every fatal (sup118_block.tcl). N=125 -> 100 essential trials.
# No JTAG baseline after each fatal (time): every trial starts with a reprogram; one JTAG readback at the end.
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=r118_test
N=${N:-125}; WIN=6000; SEED=20261124; LIST=$L/selfupset_targets_$B.out
DEADLINE=$(( $(date +%s) + ${T5_BUDGET:-3000} )); nofwd=0
last_idx() { cat T5_sup_b*.log 2>/dev/null | grep -a "^VLS,[0-9]" | cut -d, -f2 | sort -n | tail -1; }
echo "T5 start $(date '+%F %T') $(uptime)"
while :; do
  n=$(last_idx); n=${n:-0}
  [ "$n" -ge "$N" ] && break
  [ "$(date +%s)" -ge "$DEADLINE" ] && { echo "T5 budget reached at trial $n of $N"; break; }
  [ -e STOP ] && { echo "STOP file at trial $n"; break; }
  k=$(( $(ls T5_sup_b*.log 2>/dev/null | wc -l) + 1 )); name=$(printf "T5_sup_b%03d" $k)
  SUP_NOCONTROL=1 TMO=4000 $F run $name $B "$PWD/sup118_block.tcl" $N "$LIST" $WIN $SEED $n; echo "$name rc=$? ($(grep -a '^BLOCK' $name.log | tail -1)) $(date '+%T') load $(cut -d' ' -f1 /proc/loadavg)"
  n2=$(last_idx); n2=${n2:-0}
  if [ "$n2" -le "$n" ]; then nofwd=$((nofwd + 1)); [ $nofwd -ge 3 ] && { echo "T5: three blocks without progress at trial $n"; break; }; sleep 10; else nofwd=0; fi
done
echo "T5 trials done $(date '+%F %T') $(uptime): $(last_idx) of $N"
$F rb T5_rb_final_$B $B; echo "T5_rb rc=$?"
