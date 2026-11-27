#!/usr/bin/env bash
# Stage 3 item 4 (2026-11-26): pins-only supervisor block on r119d_test, FABRIC CANARY ON THROUGH THE TRIALS
# (R119_CANARY, R119_CANARY_HW=1, Stage-1 accounting), pins_sup.tcl N=140 (100 essential : 20 sham : 20 ctrl), window
# 6000 ms, seed 20261126 (yesterday 20261125), fresh board per trial; a block ends on a fatal or any pin alarm ->
# reprogram + whole-device JTAG baseline (S3_09_rb_b<k>; .bin deleted when clean). Resumable. Budget B4_BUDGET s.
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=r119d_test; export R119_CANARY="0x401B01 48 15" R119_CANARY_HW=1
N=${N:-140}; WIN=6000; SEED=20261126; LIST=$L/selfupset_targets_$B.out
DEADLINE=$(( $(date +%s) + ${B4_BUDGET:-3300} )); nofwd=0
last_idx() { cat S3_09_sup_b*.log 2>/dev/null | grep -a "^VLS,[0-9]" | cut -d, -f2 | sort -n | tail -1; }
echo "S3B start $(date '+%F %T') $(uptime)"
while :; do
  n=$(last_idx); n=${n:-0}
  [ "$n" -ge "$N" ] && break
  [ "$(date +%s)" -ge "$DEADLINE" ] && { echo "S3B budget reached at trial $n of $N"; break; }
  [ -e STOP ] && { echo "STOP file at trial $n"; break; }
  k=$(( $(ls S3_09_sup_b*.log 2>/dev/null | wc -l) + 1 )); name=$(printf "S3_09_sup_b%03d" $k)
  TMO=4000 $F run $name $B pins_sup.tcl $N "$LIST" $WIN $SEED $n; echo "$name rc=$? ($(grep -a '^BLOCK' $name.log | tail -1)) $(date '+%T') load $(cut -d' ' -f1 /proc/loadavg)"
  n2=$(last_idx); n2=${n2:-0}
  if [ "$n2" -le "$n" ]; then nofwd=$((nofwd + 1)); [ $nofwd -ge 3 ] && { echo "S3B: three blocks without progress at trial $n"; break; }; sleep 10; continue; else nofwd=0; fi
  stop=$(grep -a "^BLOCK" $name.log | tail -1 | sed 's/.*stop=//')
  if [ -n "$stop" ] && [ "$stop" != none ]; then rbn=$(printf "S3_09_rb_b%03d" $k)
    $F rb $rbn $B > /dev/null 2>&1; rc=$?; echo "$rbn after $stop: rc=$rc $(grep -a 'under .msk\|differing' ${rbn}_compare.txt | tail -1)"
    [ $rc -eq 0 ] && rm -f $rbn.bin $rbn.rbd
  fi
done
echo "S3B trials done $(date '+%F %T') $(uptime): $(last_idx) of $N"
