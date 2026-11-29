#!/usr/bin/env bash
# driver.sh - resumable unattended driver of the r120c run (conventions of vivado/step.sh / night_resume.sh).
#   steps.txt : one step per line:  <name> <timeout_s> <script under steps/> [args]      ('#' = comment)
#   state/<name>.DONE | .FAILED : markers; a step with a marker is never run again.
#   state/<name>.attempts       : attempts so far; a step that fails twice is marked FAILED and skipped.
#   steplogs/<name>.a<k>.out    : stdout/stderr of attempt k (the board logs themselves are *.log here).
#   progress.log                : one line per event (START / DONE / FAIL / FAILED / ATTENTION / driver start-stop).
#   /tmp/board.lock             : holds "r120c_run" while the driver lives (hrun.sh / rb_cycle.sh honour it
#                                 through HLOCK_OWNER); driver.pid = the driver's PID.
# Start / resume:   nohup setsid ./driver.sh > /dev/null 2>&1 &
# Stop cleanly:     touch STOP   (the driver exits after the current step; a soak block ends within <= 60 min;
#                   the soak step also watches STOP between blocks)
# A step's exit status 0 = "ran to completion" (its science verdict is in the logs / RESULTS.md, not here).
set -u
HERE=$(cd "$(dirname "$0")" && pwd); cd "$HERE"
mkdir -p state steplogs
LOCK=${DRV_TEST_LOCK:-/tmp/board.lock}; OWNER=r120c_run; PIDF=$HERE/driver.pid     # DRV_TEST_LOCK: dry tests of the driver only
P() { echo "$(date '+%F %T') $*" >> "$HERE/progress.log"; }
if [ -e "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then echo "driver already running (pid $(cat "$PIDF"))"; exit 1; fi
if [ -e $LOCK ] && [ "$(cat $LOCK)" != "$OWNER" ]; then echo "board locked by $(cat $LOCK)"; P "driver NOT started: board locked by $(cat $LOCK)"; exit 1; fi
echo $$ > "$PIDF"; echo $OWNER > $LOCK; export HLOCK_OWNER=$OWNER
cleanup() { pkill -x hw_server; pkill -x xsdb; rm -f "$PIDF"; [ "$(cat $LOCK 2>/dev/null)" = "$OWNER" ] && rm -f $LOCK; P "driver exit (pid $$)"; }
trap cleanup EXIT
trap 'P "driver got a signal"; exit 143' TERM INT HUP
P "driver start (pid $$) git=$(git -C "$HERE" rev-parse --short HEAD)"
mapfile -t STEPS < <(grep -v '^\s*#' steps.txt | grep -v '^\s*$')
for line in "${STEPS[@]}"; do
  read -r name tmo script args <<< "$line"
  while :; do
    [ -e STOP ] && { P "STOP file present - driver stops before $name"; exit 0; }
    [ -e "state/$name.DONE" ] || [ -e "state/$name.FAILED" ] && break
    k=$(cat "state/$name.attempts" 2>/dev/null || echo 0)
    if [ "$k" -ge 2 ]; then echo "two failed attempts $(date '+%F %T')" > "state/$name.FAILED"; P "FAILED $name (two attempts) - moving on"; break; fi
    k=$((k + 1)); echo $k > "state/$name.attempts"
    P "START $name attempt $k (timeout ${tmo}s): steps/$script $args"
    ATT=$k timeout --kill-after=60 "$tmo" bash "steps/$script" $args > "steplogs/$name.a$k.out" 2>&1
    rc=$?
    pkill -x xsdb; pkill -x hw_server; pkill -f "vivado.*rb_jtag" 2>/dev/null
    if [ $rc -eq 0 ]; then echo "attempt $k $(date '+%F %T')" > "state/$name.DONE"; P "DONE $name attempt $k: $(tail -1 "steplogs/$name.a$k.out" | cut -c1-200)"
    elif [ -e STOP ]; then echo $((k - 1)) > "state/$name.attempts"; mv "steplogs/$name.a$k.out" "steplogs/$name.a$k.stopped_$(date +%H%M%S).out"
      P "INTERRUPTED $name by STOP (rc=$rc; attempt not counted) - driver stops"; exit 0
    else P "FAIL $name attempt $k rc=$rc: $(tail -1 "steplogs/$name.a$k.out" | cut -c1-200)"; sleep 20; fi
  done
done
P "ALL STEPS VISITED: $(ls state | grep -c DONE) DONE, $(ls state | grep -c FAILED) FAILED"
