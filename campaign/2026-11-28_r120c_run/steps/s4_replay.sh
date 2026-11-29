#!/usr/bin/env bash
# S4: beam-event replay S=2 on r120c_test, events 1..300 of lists/replay_events_S2_pne_r120c_test.tcl (655 events,
# re-targeted for THIS build: kept 229, moved 426, dropped 0; --audit: plantable 655), PLAIN planting, landing by
# WHOLE-FRAME injector readback, fabric canary ON (suspended inside each event); then canary off + JTAG (attach);
# then 20 further _p1 events (index > 300) end to end without any reprogram + JTAG expect-clean (canary off).
# Resumable: continues after the last RPL row already logged.
. "$(dirname "$0")/common.sh"
EVF=$L/replay_events_S2_pne_r120c_test.tcl; MAXN=300
n=$(last_idx RPL S4_01_replay_S2_r120c_test*.log)
if [ "$n" -lt "$MAXN" ]; then
  TMO=12600 $F run S4_01_replay_S2_r120c_test_from$((n + 1))$A r120c_test replay.tcl 2 $MAXN $((n + 1)) rb plain "$EVF" full
  echo "replay rc=$?"
fi
n=$(last_idx RPL S4_01_replay_S2_r120c_test*.log)
[ "$n" -ge "$MAXN" ] || { echo "S4 incomplete: $n of $MAXN events"; exit 1; }
v=$(voidpct S4_01_replay_S2_r120c_test*.log); [ "$v" -gt 5 ] && P "ATTENTION S4 VOID $v % > 5 % - replay block NOT evidence (load $(load)); not repeated automatically (2 h)"
rbcheck S4_02_rb_after_replay_r120c_test$A r120c_test -; jr=$?
names=$(grep -o "^  {[A-Za-z0-9_]*" "$EVF" | tr -d ' {' | tail -n +301 | grep "_p1$" | head -20 | tr '\n' ' ')
RB_PREP_TMO=900 $F ev S4_03_replay_jtag20_r120c_test$A r120c_test "$EVF" $names > /dev/null 2>&1; rc=$?
if [ $rc -eq 0 ]; then P "JTAG S4_03 (20 _p1 events end to end): clean"; else P "ATTENTION JTAG S4_03 rc=$rc: $(grep -a 'under .msk\|EXPECT' S4_03_replay_jtag20_r120c_test${A}_compare.txt 2>/dev/null | tail -2 | tr '\n' ' ' | cut -c1-200)"; fi
echo "S4 complete: $n events, VOID $v %; JTAG after replay rc=$jr; JTAG 20-event block rc=$rc"
