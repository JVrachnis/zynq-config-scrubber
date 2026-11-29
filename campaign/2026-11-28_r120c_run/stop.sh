#!/usr/bin/env bash
# stop.sh - stop the run NOW (the interrupted step is not counted as a failed attempt; resume with ./resume.sh).
cd "$(dirname "$0")"; touch STOP
echo "$(date '+%F %T') stop.sh called" >> progress.log
pkill -f "steps/s[0-9][a-z]*_[a-zA-Z0-9]*\.sh"; pkill -f "2026-11-28_r120c_run/fl.sh"
pkill -f "vivado/hrun.sh"; pkill -f "vivado/rb_event_cycle.sh"; pkill -f "vivado/rb_cycle.sh"
pkill -x xsdb; pkill -x hw_server; pkill -f "vivado.*rb_jtag"
for i in $(seq 40); do [ -e driver.pid ] && kill -0 "$(cat driver.pid)" 2>/dev/null || break; sleep 1; done
if [ -e driver.pid ] && kill -0 "$(cat driver.pid)" 2>/dev/null; then kill "$(cat driver.pid)"; sleep 2; pkill -x xsdb; pkill -x hw_server; fi
[ "$(cat /tmp/board.lock 2>/dev/null)" = r120c_run ] && ! { [ -e driver.pid ] && kill -0 "$(cat driver.pid)" 2>/dev/null; } && rm -f /tmp/board.lock
./status.sh | head -5
