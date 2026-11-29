# common.sh - sourced by every step script of the r120c run.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd); ROOT=$(cd "$HERE/../.." && pwd)
F=$HERE/fl.sh; L=$HERE/lists; cd "$HERE"
A=""; [ "${ATT:-1}" != 1 ] && A="_a$ATT"          # log-name suffix of a retry (hrun.sh never overwrites a log)
# the fabric canary of Rev. 1.20c, ON for every xsdb step (fl.sh run); 0x401B81 w65 b15 (EDGE col 55) = canary_pick.py
# choice #1 for r120c_test (first light 2026-11-28 step 5: 10/10 plants, 600 s idle 0 misses / 0 WD fires).
# fl.sh unsets R119_CANARY: the canary is passed ONLY through RUN_CANARY. R119_CANARY_HW defaults to 0 (suspended
# around record injections); S5 sets it to 1.
export RUN_CANARY="0x401B81 65 15"
export HLOCK_OWNER=${HLOCK_OWNER:-r120c_run}
P() { echo "$(date '+%F %T')   $*" >> "$HERE/progress.log"; }
load() { cut -d' ' -f1-3 /proc/loadavg; }
# last_idx <row prefix> <log>... : highest row index found in those logs (0 if none)
last_idx() { local p=$1; shift; local n; n=$(cat "$@" 2>/dev/null | grep -a "^$p,[0-9]" | cut -d, -f2 | sort -n | tail -1); echo "${n:-0}"; }
# rbcheck <name> <build> [-] : whole-device JTAG readback vs the build's bitstream under its .msk. With "-" (attach, no
#   reprogram) the fabric canary is switched off first (fl.sh canoff) so that its bit is never caught planted.
#   returns 0 clean, 1 residual bits (ATTENTION line), 2 no readback obtained after two tries (ATTENTION line)
rbcheck() { local name=$1 rc try; shift
  [ "${2:-}" = "-" ] && $F canoff ${name}_canoff "$1" > /dev/null 2>&1
  for try in "" _again; do
    $F rb "$name$try" "$@" > /dev/null 2>&1; rc=$?
    if grep -aq "differing bits" "$HERE/$name${try}_compare.txt" 2>/dev/null; then
      local line; line=$(grep -a "under .msk" "$HERE/$name${try}_compare.txt" | tail -1)
      if [ $rc -eq 0 ]; then P "JTAG $name$try: $line"; [ -n "${RB_DROP_CLEAN:-}" ] && rm -f "$HERE/$name$try.bin" "$HERE/$name$try.rbd"; return 0; fi
      P "ATTENTION JTAG $name$try NOT clean: $line"; return 1
    fi
    P "ATTENTION JTAG $name$try: no readback (rc=$rc: $(grep -a 'PREP\|ERROR' "$HERE/$name$try.log" 2>/dev/null | tail -1 | cut -c1-120))"
  done; return 2; }
# voidpct <log>... : VOID share of the VL / VLS / VLE / RPL rows in those logs (integer %)
voidpct() { local n v; n=$(cat "$@" 2>/dev/null | grep -a "^VL,[0-9]\|^VLS,[0-9]\|^VLE,\|^RPL,[0-9]" | wc -l)
  v=$(cat "$@" 2>/dev/null | grep -a "^VL,[0-9]\|^VLS,[0-9]\|^VLE,\|^RPL,[0-9]" | grep -c ",VOID")
  [ "$n" -gt 0 ] && echo $((100 * v / n)) || echo 0; }
