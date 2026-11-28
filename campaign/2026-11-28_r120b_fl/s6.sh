#!/bin/bash
# s6.sh - step 6 short three-arm self-upset block on r120b_test, canary ON through the trials (= r120_fl s7.sh):
# pins_sup.tcl PINS_ARMS=6211, N=100 (60 essential : 20 control : 10 sham : 10 ctrl), window 6000 ms, seed 20261128.
# A block ends on any fatal / pin alarm -> reprogram JTAG baseline (fl.sh rb) before the next. Resumable.
export HLOCK_OWNER=claude-r120b-firstlight PINS_ARMS=6211 R119_CANARY_HW=1
cd /home/jvra/Unipi/fpgaMaster-r120b/campaign/2026-11-28_r120b_fl; L=$PWD/lists; B=r120b_test
CAN="${CAN:-0x401B01 12 15}"; N=${N:-100}; WIN=6000; SEED=20261128; LIST=$L/selfupset_targets_$B.out
last() { cat S6_sup_b*.log 2>/dev/null | grep -a "^VLS,[0-9]" | cut -d, -f2 | sort -n | tail -1; }
nofwd=0; nfatal=0; nrbbad=0
while :; do
  n=$(last); n=${n:-0}; [ "$n" -ge "$N" ] && break
  [ -e STOP ] && { echo "STOP at $n"; exit 1; }
  k=$(( $(ls S6_sup_b*.log 2>/dev/null | wc -l) + 1 )); name=$(printf "S6_sup_b%03d" $k)
  RUN_CANARY="$CAN" TMO=3000 ./fl.sh run $name $B pins_sup.tcl $N "$LIST" $WIN $SEED $n; echo "$name rc=$? ($(grep -a '^BLOCK' $name.log | tail -1)) $(date '+%T') load $(cut -d' ' -f1 /proc/loadavg)"
  n2=$(last); n2=${n2:-0}
  if [ "$n2" -le "$n" ]; then nofwd=$((nofwd+1)); [ $nofwd -ge 3 ] && { echo "no progress x3 at $n"; exit 1; }; sleep 10; continue; fi
  nofwd=0; stop=$(grep -a "^BLOCK" $name.log | tail -1 | sed 's/.*stop=//')
  if [ -n "$stop" ] && [ "$stop" != none ]; then nfatal=$((nfatal+1))
    rbn=$(printf "S6_rb_b%03d" $k); ./fl.sh rb $rbn $B > /dev/null 2>&1; jr=$?
    echo "  $rbn: $(grep -a 'under .msk' ${rbn}_compare.txt | tail -1) rc=$jr"; [ $jr -ne 0 ] && { nrbbad=$((nrbbad+1)); echo "JTAG NOT CLEAN - STOP"; touch STOP; exit 2; }
    rm -f $rbn.bin $rbn.rbd; fi
done
echo "S6 complete: $(last) of $N trials; fatal/pin-alarm blocks $nfatal; JTAG not clean $nrbbad"
./fl.sh canoff S6_canoff $B > /dev/null 2>&1; ./fl.sh rb S6_rb_final $B -; echo "S6 final rb rc=$?"
echo "S6_DONE $(date '+%T')"
