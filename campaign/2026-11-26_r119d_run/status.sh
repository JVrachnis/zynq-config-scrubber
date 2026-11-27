#!/usr/bin/env bash
# status.sh - one-screen state of the r119d run (read-only; safe at any time).
cd "$(dirname "$0")"
echo "== $(date '+%F %T')  load: $(cut -d' ' -f1-3 /proc/loadavg)"
if [ -e driver.pid ] && kill -0 "$(cat driver.pid)" 2>/dev/null; then echo "driver: ALIVE pid $(cat driver.pid)"; else echo "driver: NOT RUNNING"; fi
echo "board.lock: $(cat /tmp/board.lock 2>/dev/null || echo none)   STOP file: $([ -e STOP ] && echo yes || echo no)"
echo "tools: $(pgrep -x xsdb | wc -l) xsdb, $(pgrep -x hw_server | wc -l) hw_server, $(pgrep -f 'vivado.*rb_jtag' | wc -l) vivado(rb_jtag)"
echo "markers: $(ls state 2>/dev/null | grep -E 'DONE|FAILED' | tr '\n' ' ')"
echo "-- progress.log (last 12)"; tail -12 progress.log 2>/dev/null | cut -c1-240
new=$(ls -t *.log 2>/dev/null | grep -v progress.log | head -1)
if [ -n "$new" ]; then
  echo "-- newest board log: $new  ($(wc -l < "$new") lines, last write $(( $(date +%s) - $(stat -c %Y "$new") )) s ago)"
  echo "   rows: VL $(grep -ac '^VL,[0-9]' "$new")  VLE $(grep -ac '^VLE,' "$new")  RPL $(grep -ac '^RPL,[0-9]' "$new")  VLS $(grep -ac '^VLS,[0-9]' "$new")  WD $(grep -ac '^WD,[0-9]' "$new")  SCR $(grep -ac '^SCR ' "$new")  SOAK $(grep -ac "^SOAK,[0-9]" "$new")  PSUP $(grep -ac "^PSUP," "$new")"
  echo "   fabric canary (last line): $(grep -a "^canary end\|^# canary\|^PSUP," "$new" | tail -1 | grep -o "can_end=[^,]*\|canary.*" | tail -1 | cut -c1-120)"
  echo "   verdicts so far: $(grep -a '^VL,[0-9]\|^VLE,\|^VLS,[0-9]\|^WD,[0-9]' "$new" | grep -v ',verdict' | grep -ao 'PASS\|FAIL\|VOID\|NOTLANDED\|REFUSED\|SHAM_OK\|CTRL_OK\|CORRECTED\|FAILED\|ALIVE_HEALED\|ALIVE_UNHEALED\|DEAD\|BLIND\|WD_[A-Z_]*\|NO_WD\|NOT_STALLED\|[A-Z]*_FP[A-Z_]*' | sort | uniq -c | tr '\n' ' ')"
  echo "   DAP wedges: $(grep -ac 'DAP wedged' "$new")  landing mismatches: $(grep -ac 'landing mismatch' "$new")"
  echo "-- tail"; tail -4 "$new" | cut -c1-230
fi
