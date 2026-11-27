#!/usr/bin/env bash
# S3: watchdog. (a) screen of lists/wd_candidates_r117d_test.txt (320 candidate bits near the scan / calculator /
# ICAP state flip-flops of THIS placement; a search, not a record), (b) wd_test.tcl 5 9000 on every stalling bit
# found (5 inj + sham + ctrl each, fresh board each trial, host only observes), (c) JTAG readback.
. "$(dirname "$0")/common.sh"
CAND=$L/wd_candidates_r117d_test.txt
grep "^0x" "$CAND" | awk '{print $1, $2, $3}' > $L/wd_cand.tmp
for h in 1 2; do
  base=S3_0${h}_wd_screen${h}_r117d_test
  if cat $base*.log 2>/dev/null | grep -aq "^SCREEN done"; then continue; fi
  if [ $h = 1 ]; then args=$(head -160 $L/wd_cand.tmp | tr '\n' ' '); else args=$(tail -n +161 $L/wd_cand.tmp | tr '\n' ' '); fi
  TMO=2700 $F run $base$A r117d_test wd_screen.tcl 10 $args; echo "$base rc=$?"
  grep -aq "^SCREEN done" $base$A.log || { echo "S3 incomplete: $base"; exit 1; }
done
rm -f $L/wd_cand.tmp
cat S3_0[12]_wd_screen*.log | grep -a "^SCR .* STALL " | awk '{print $3, substr($4, 2), substr($5, 2)}' | sort -u > $L/wd_stall_bits_r117d_test.txt
nb=$(wc -l < $L/wd_stall_bits_r117d_test.txt)
P "S3 screen: $(cat S3_0[12]_wd_screen*.log | grep -a '^SCREEN done' | tr '\n' ' ') -> $nb distinct stalling bit(s)"
if [ "$nb" -eq 0 ]; then P "ATTENTION S3: no stalling bit found - the watchdog is NOT tested on this placement"; echo "S3 complete: no stalling bit"; exit 0; fi
if ! cat S3_03_wd_test_r117d_test*.log 2>/dev/null | grep -aq "^=== WD_TEST"; then
  TMO=$((nb * 330 + 900)) $F run S3_03_wd_test_r117d_test$A r117d_test wd_test.tcl 5 9000 $(tr '\n' ' ' < $L/wd_stall_bits_r117d_test.txt); echo "wd_test rc=$?"
  grep -aq "^=== WD_TEST" S3_03_wd_test_r117d_test$A.log || { echo "S3 incomplete: wd_test"; exit 1; }
fi
P "S3 $(cat S3_03_wd_test_r117d_test*.log | grep -a '^=== WD_TEST' | tail -1 | cut -c1-220)"
rbcheck S3_04_rb_after_wd_r117d_test$A r117d_test -; jr=$?
echo "S3 complete: $nb stalling bit(s) tested; JTAG rc=$jr"
