#!/usr/bin/env bash
# S3: watchdog on THIS placement, fabric canary ON. (a) screen of lists/wd_candidates_r120c_test.txt (320 candidate bits
# next to the scan / calculator / ICAP state flip-flops; a search, not a record; wd_screen.tcl 10 per half, default
# window 1.5 x the longest limit), (b) wd_test_live.tcl (run-local copy of wd_test.tcl + pins / WDLIVE every 2 s, as the
# first light step 6) 5 reps on EVERY stalling bit (5 inj + sham + ctrl each, fresh board each trial) with a 65 s window
# (>= 60 s: covers the escalation of an episode-type hang, (max_fires + 1) x episode limit + 20 % = 51.5 s), so that
# escalation to wd_unrecoverable is OBSERVED; expected classes WD_RECOVERED / WD_UNRECOVERABLE; NO_WD, or
# WD_FIRED_NOT_RECOVERED without escalation (unrec_end 0), is a finding; (c) canary off + JTAG readback (attach).
. "$(dirname "$0")/common.sh"
CAND=$L/wd_candidates_r120c_test.txt; WDWIN=${S3_WDWIN:-65000}
grep "^0x" "$CAND" | awk '{print $1, $2, $3}' > $L/wd_cand.tmp
for h in 1 2; do
  base=S3_0${h}_wd_screen${h}_r120c_test
  if cat $base*.log 2>/dev/null | grep -aq "^SCREEN done"; then continue; fi
  if [ $h = 1 ]; then args=$(head -160 $L/wd_cand.tmp | tr '\n' ' '); else args=$(tail -n +161 $L/wd_cand.tmp | tr '\n' ' '); fi
  TMO=3600 $F run $base$A r120c_test wd_screen.tcl 10 $args; echo "$base rc=$?"
  grep -aq "^SCREEN done" $base$A.log || { echo "S3 incomplete: $base"; exit 1; }
done
rm -f $L/wd_cand.tmp
cat S3_0[12]_wd_screen*.log | grep -a "^SCR .* STALL " | awk '{print $3, substr($4, 2), substr($5, 2)}' | sort -u > $L/wd_stall_bits_r120c_test.txt
nb=$(wc -l < $L/wd_stall_bits_r120c_test.txt)
P "S3 screen: $(cat S3_0[12]_wd_screen*.log | grep -a '^SCREEN done' | tr '\n' ' ' | cut -c1-200) -> $nb distinct stalling bit(s) (first light: 8)"
if [ "$nb" -eq 0 ]; then P "ATTENTION S3: no stalling bit found - the watchdog is NOT tested on this placement"; echo "S3 complete: no stalling bit"; exit 0; fi
if ! cat S3_03_wd_test_r120c_test*.log 2>/dev/null | grep -aq "^=== WD_TEST"; then
  TMO=$((nb * 900 + 900)) $F run S3_03_wd_test_r120c_test$A r120c_test $HERE/wd_test_live.tcl 5 $WDWIN $(tr '\n' ' ' < $L/wd_stall_bits_r120c_test.txt); echo "wd_test rc=$?"
  grep -aq "^=== WD_TEST" S3_03_wd_test_r120c_test$A.log || { echo "S3 incomplete: wd_test"; exit 1; }
fi
P "S3 $(cat S3_03_wd_test_r120c_test*.log | grep -a '^=== WD_TEST' | tail -1 | cut -c1-220)"
WDR=$(cat S3_03_wd_test_r120c_test*.log | grep -a "^WD,[0-9]")
nw=$(echo "$WDR" | grep -c ",NO_WD$"); [ "$nw" -gt 0 ] && P "ATTENTION S3: $nw NO_WD trial(s) - a stall the watchdog never fired on (finding)"
# WD row: WD,idx,far,word,bit,arm,raw_d,stall_ms_ub,back_ms_ub,wd_fires_d,scan_end,init_end,canary_end,healed,unrec_end,fire_ms,holds,live_stall,verdict
nf=$(echo "$WDR" | awk -F, '$NF=="WD_FIRED_NOT_RECOVERED" && $15!="1"' | wc -l)
[ "$nf" -gt 0 ] && P "ATTENTION S3: $nf WD_FIRED_NOT_RECOVERED trial(s) WITHOUT escalation (unrec_end 0 after a ${WDWIN} ms window) - finding"
nff=$(echo "$WDR" | grep -c ",WD_FALSE_FIRE$"); [ "$nff" -gt 0 ] && P "ATTENTION S3: $nff WD_FALSE_FIRE on a sham / ctrl trial - finding"
rbcheck S3_04_rb_after_wd_r120c_test$A r120c_test -; jr=$?
echo "S3 complete: $nb stalling bit(s) tested ($(echo "$WDR" | awk -F, '$6=="inj"{print $NF}' | sort | uniq -c | tr -s ' ' | tr '\n' ';')); JTAG rc=$jr"
