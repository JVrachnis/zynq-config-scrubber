#!/usr/bin/env bash
# S8: end of run. Program r120c_test, whole-device JTAG baseline (must be clean), 30 s idle (attach), canary status
# (attach), write RESULTS.md with summarise.py, commit this directory on integ/rev1.17 (git add -f; never pushes).
# The board is left on r120c_test with the scrubber running and the fabric canary OFF (reset state of the build).
. "$(dirname "$0")/common.sh"
rbcheck S8_01_rb_final_r120c_test$A r120c_test; jr=$?
RUN_CANARY= $F run S8_02_idle30_attach_r120c_test$A r120c_test r117_idle.tcl 30 attach; echo "idle rc=$?"
P "S8 final state: JTAG rc=$jr; $(grep -a '^=== R117_IDLE' S8_02_idle30_attach_r120c_test$A.log | cut -c1-160)"
python3 summarise.py > RESULTS.md 2> steplogs/summarise.err; echo "summarise rc=$?"
cd "$ROOT" && [ "$(git rev-parse --abbrev-ref HEAD)" = integ/rev1.17 ] && git add -f campaign/2026-11-28_r120c_run \
  && git commit -q -m "r120c unattended run: logs, JTAG readbacks, RESULTS.md (written by the driver's final step; see campaign/2026-11-28_r120c_run/RESULTS.md)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" -- campaign/2026-11-28_r120c_run \
  && P "S8 committed $(git rev-parse --short HEAD)"
[ $jr -eq 0 ] || { echo "S8: final JTAG baseline not clean / not obtained (rc=$jr)"; exit 1; }
echo "S8 complete: board on r120c_test, JTAG clean, RESULTS.md written"
