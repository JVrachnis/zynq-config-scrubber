#!/usr/bin/env bash
# Stage 3 item 4a: watchdog screen of the r118_test placement (320 candidates of wd_targets.py, two halves,
# reworked wd_screen.tcl: 3-bit fire field unwrapped, stall observation 32.2 s, WDLIVE lines). A search, not a record.
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=${1:-r118_test}
grep "^0x" $L/wd_candidates_$B.txt | awk '{print $1, $2, $3}' > $L/wd_cand.tmp
echo "T4 screen start $(date '+%F %T') $(uptime)"
for h in 1 2; do
  if [ $h = 1 ]; then args=$(head -160 $L/wd_cand.tmp | tr '\n' ' '); else args=$(tail -n +161 $L/wd_cand.tmp | tr '\n' ' '); fi
  TMO=2700 $F run T4_0${h}_wd_screen${h}_$B $B wd_screen.tcl 10 $args; echo "T4_0$h rc=$? $(date '+%T') $(uptime)"
done
rm -f $L/wd_cand.tmp
cat T4_0[12]_wd_screen*_$B.log | grep -a "^SCR .* STALL " | awk '{print $3, substr($4, 2), substr($5, 2)}' | sort -u > $L/wd_stall_bits_$B.txt
echo "T4 screen done $(date '+%F %T'): $(cat T4_0[12]_wd_screen*_$B.log | grep -a '^SCREEN done' | tr '\n' ' ') -> $(wc -l < $L/wd_stall_bits_$B.txt) distinct stalling bit(s)"
