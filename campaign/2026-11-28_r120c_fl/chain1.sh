#!/bin/bash
# chain1.sh - wait for s1.sh, then run s6a.sh (hold + wd screen) unless STOP.
cd /home/jvra/Unipi/fpgaMaster-r120c/campaign/2026-11-28_r120c_fl
while kill -0 1159804 2>/dev/null; do sleep 10; done
grep -q S1CHAIN_DONE s1.out && [ ! -e STOP ] && ./s6a.sh > s6a.out 2>&1
