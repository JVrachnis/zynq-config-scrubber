#!/usr/bin/env bash
# S2: capacity cases A..H (FINDINGS 14.2; lists/capacity_events_r120c_test.tcl from this build's archive), plain
# planting, whole-frame landing readback, 3 repeats, fabric canary ON (suspended inside each event, vl_pre..vl_close);
# then JTAG adjudication with the canary off: the 9 positives end to end without a reprogram -> clean; E and G ->
# the residue must be EXACTLY the planted bits.
. "$(dirname "$0")/common.sh"
EVF=$L/capacity_events_r120c_test.tcl
for r in 1 2 3; do
  base=S2_0${r}_capacity_rep${r}_r120c_test
  if cat $base*.log 2>/dev/null | grep -aq "^=== REPLAY"; then continue; fi
  TMO=1800 $F run $base$A r120c_test replay.tcl 2 11 1 rb plain "$EVF" full; echo "$base rc=$?"
  grep -aq "^=== REPLAY" $base$A.log || { echo "S2 incomplete: $base"; exit 1; }
  v=$(voidpct $base$A.log); [ "$v" -gt 5 ] && P "ATTENTION S2 $base VOID $v % (load $(load))"
done
POS="capA8_p1 capA16_p1 capB_p1 capC2_p1 capC4_p1 capD_p1 capF_p1 capEprime_p1 capH_p1"
RB_PREP_TMO=900 $F ev S2_04_cap_pos_jtag_r120c_test$A r120c_test "$EVF" $POS > /dev/null 2>&1; rc=$?
if [ $rc -eq 0 ]; then P "JTAG S2_04 capacity positives: clean"; else P "ATTENTION JTAG S2_04 capacity positives rc=$rc: $(grep -a 'under .msk\|EXPECT' S2_04_cap_pos_jtag_r120c_test${A}_compare.txt 2>/dev/null | tail -2 | tr '\n' ' ' | cut -c1-200)"; fi
bit=$ROOT/bitstream/r120c_test.bit; msk=$(ls $ROOT/builds/r120c_test_*/r120c_test.msk | tail -1)
for c in capE_p0 capG_p0; do
  name=S2_05_${c}_jtag_r120c_test$A
  exp=$(grep -a "{$c " "$EVF" | grep -o "{0x[0-9A-Fa-f]* [0-9]* 0x[0-9A-Fa-f]*}" | tr -d '{}' | tr ' ' ':' | tr '\n' ' ')
  RB_PREP_TMO=600 $F ev $name r120c_test "$EVF" $c > /dev/null 2>&1      # rc 1 expected: the planted bits stay
  if [ -s $name.bin ]; then
    ( cd $ROOT/vivado && python3 rb_compare.py $HERE/$name.bin --bit $bit --msk $msk --expect $exp --list 60 > $HERE/${name}_expect_compare.txt 2>&1; echo "rb_compare rc=$?" >> $HERE/${name}_expect_compare.txt )
    if grep -aq "EXPECT OK" ${name}_expect_compare.txt; then P "JTAG $name: residue is exactly the planted bits (declared, no wrong bit)"
    else P "ATTENTION JTAG $name: residue differs from the planted bits: $(grep -a 'EXPECT\|under .msk' ${name}_expect_compare.txt | tail -2 | tr '\n' ' ' | cut -c1-240)"; fi
  else P "ATTENTION JTAG $name: no readback"; fi
done
echo "S2 complete: 3 repeats + JTAG adjudication (see progress.log)"
