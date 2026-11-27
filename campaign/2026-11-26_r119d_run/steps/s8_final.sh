#!/usr/bin/env bash
# S8: end of run. Program r119d_test, whole-device JTAG baseline (must be clean), 30 s idle (attach), canary status
# (attach), write RESULTS.md with summarise.py, commit this directory on integ/rev1.17 (git add -f; never pushes).
# The board is left on r119d_test with the scrubber running and the fabric canary OFF (reset state of the build).
. "$(dirname "$0")/common.sh"
rbcheck S8_01_rb_final_r119d_test$A r119d_test; jr=$?
$F run S8_02_idle30_attach_r119d_test$A r119d_test r117_idle.tcl 30 attach; echo "idle rc=$?"
P "S8 final state: JTAG rc=$jr; $(grep -a '^=== R117_IDLE' S8_02_idle30_attach_r119d_test$A.log | cut -c1-160)"
python3 summarise.py > RESULTS.md 2> steplogs/summarise.err; echo "summarise rc=$?"
cd "$ROOT" && [ "$(git rev-parse --abbrev-ref HEAD)" = integ/rev1.17 ] && git add -f campaign/2026-11-26_r119d_run \
  && git commit -q -m "r119d unattended run: logs, JTAG readbacks, RESULTS.md (written by the driver's final step; see campaign/2026-11-26_r119d_run/RESULTS.md)" \
  && P "S8 committed $(git rev-parse --short HEAD)"
[ $jr -eq 0 ] || { echo "S8: final JTAG baseline not clean / not obtained (rc=$jr)"; exit 1; }
echo "S8 complete: board on r119d_test, JTAG clean, RESULTS.md written"
