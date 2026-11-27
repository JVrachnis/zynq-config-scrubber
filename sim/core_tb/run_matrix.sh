#!/bin/bash
# Run the closed-loop core testbench across the validated (S,G) configuration matrix.
#
#   S = subgroups_per_group  (interleave depth; must be a power of two)
#   G = max_frames_per_group (group window; must be >= the largest column minor count)
#
# Every check in core_tb.vhd runs for each configuration, including the ones that
# only become meaningful at S>=4 (four adjacent upset frames corrected together)
# and the self-hardening checks (golden-store upset, TMR flip, watchdog recovery).
#
# Usage:  ./run_matrix.sh              # the three validated configurations
#         ./run_matrix.sh 4 128        # one specific configuration
#         STOP=500ms ./run_matrix.sh   # override the simulation time limit (default 400ms)
#         LOGDIR=/some/dir ./run_matrix.sh
#
# The script restores core_tb.vhd to its committed (S,G) on exit, including on
# interrupt, so a failed run never leaves the testbench edited.

set -u
cd "$(dirname "$0")"
TB=core_tb.vhd
STOP="${STOP:-400ms}"   # Rev. 1.19: + canary section 14

[ -f "$TB" ] || { echo "error: $TB not found (run from sim/core_tb)"; exit 2; }

ORIG_S=$(grep -oP 'constant S_TB\s+: integer := \K[0-9]+' "$TB")
ORIG_G=$(grep -oP 'constant G_TB\s+: integer := \K[0-9]+' "$TB")
[ -n "$ORIG_S" ] && [ -n "$ORIG_G" ] || { echo "error: could not read S_TB/G_TB from $TB"; exit 2; }

restore() { sed -i -E "s/(constant S_TB\s+: integer := )[0-9]+/\1$ORIG_S/; \
                       s/(constant G_TB\s+: integer := )[0-9]+/\1$ORIG_G/" "$TB"; }
trap restore EXIT INT TERM

if [ $# -eq 2 ]; then
  CONFIGS="$1:$2"
else
  CONFIGS="2:64 4:64 4:128"
fi

fail=0
printf '%-10s %-10s %s\n' "S" "G" "RESULT"
printf '%-10s %-10s %s\n' "-" "-" "------"
# Rev. 1.17b: every configuration against both pieces of the device the bench
# models (core_tb generic GEOM_G: 0 = bottom columns 54/55, the end of the scan
# range; 1 = top column 55 + bottom column 0, the top row end inside the range).
GEOMS="${GEOMS:-0 1}"
for cfg in $CONFIGS; do
  S=${cfg%%:*}; G=${cfg##*:}
  sed -i -E "s/(constant S_TB\s+: integer := )[0-9]+/\1$S/; \
             s/(constant G_TB\s+: integer := )[0-9]+/\1$G/" "$TB"
  for geom in $GEOMS; do
  # Rev. 1.17: LOGDIR (default /tmp) - two worktrees running the matrix at the
  # same time would otherwise overwrite each other's logs
  log="${LOGDIR:-/tmp}/core_tb_S${S}_G${G}_geom${geom}.log"
  if STOP="$STOP" TAIL=100 GEN="${GEN:-} -gGEOM_G=$geom" bash build.sh > "$log" 2>&1 && grep -qa "ALL CHECKS PASSED" "$log"; then
    printf '%-10s %-10s PASS   geom %s  %s\n' "$S" "$G" "$geom" "$(grep -ao 'AUDIT: .*' "$log" | tail -1 | cut -c1-70)"
  else
    printf '%-10s %-10s FAIL   geom %s (see %s)\n' "$S" "$G" "$geom" "$log"
    grep -aE "assertion failure|error:" "$log" | head -3 | sed 's/^/           /'
    fail=1
  fi
  done
done

echo
if [ $fail -eq 0 ]; then
  echo "matrix green (restored to committed S=$ORIG_S G=$ORIG_G)"
else
  echo "matrix FAILED (restored to committed S=$ORIG_S G=$ORIG_G)"
fi
exit $fail
