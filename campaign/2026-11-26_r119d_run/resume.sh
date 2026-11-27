#!/usr/bin/env bash
# resume.sh - (re)start the driver; it continues at the first step without a DONE / FAILED marker
# (S1, S4, S5, S6, S7 continue inside the step after the last row / block already logged).
cd "$(dirname "$0")"
if [ -e driver.pid ] && kill -0 "$(cat driver.pid)" 2>/dev/null; then echo "driver already running (pid $(cat driver.pid)) - nothing to do"; exit 0; fi
l=$(cat /tmp/board.lock 2>/dev/null)
if [ -n "$l" ] && [ "$l" != r119d_run ]; then
  if pgrep -x xsdb > /dev/null || pgrep -x hw_server > /dev/null || pgrep -f "vivado.*rb_jtag" > /dev/null; then echo "board lock '$l' and JTAG tools running: someone else has the board - NOT starting"; exit 1; fi
  echo "stale board lock '$l' (no JTAG tool running) - removing"; rm -f /tmp/board.lock; fi
pkill -x xsdb; pkill -x hw_server; rm -f STOP driver.pid
echo "$(date '+%F %T') resume.sh called" >> progress.log
nohup setsid ./driver.sh > steplogs/driver.out 2>&1 < /dev/null &
sleep 3; ./status.sh | head -8
