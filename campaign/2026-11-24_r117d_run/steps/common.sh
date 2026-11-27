# common.sh - sourced by every step script of the r117d run.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd); ROOT=$(cd "$HERE/../.." && pwd)
F=$HERE/fl.sh; L=$HERE/lists; cd "$HERE"
A=""; [ "${ATT:-1}" != 1 ] && A="_a$ATT"          # log-name suffix of a retry (hrun.sh never overwrites a log)
P() { echo "$(date '+%F %T')   $*" >> "$HERE/progress.log"; }
# last_idx <row prefix> <log>... : highest row index found in those logs (0 if none)
last_idx() { local p=$1; shift; local n; n=$(cat "$@" 2>/dev/null | grep -a "^$p,[0-9]" | cut -d, -f2 | sort -n | tail -1); echo "${n:-0}"; }
# rbcheck <name> <build> [-] : whole-device JTAG readback vs the build's bitstream under its .msk.
#   returns 0 clean, 1 residual bits (ATTENTION line), 2 no readback obtained after two tries (ATTENTION line)
rbcheck() { local name=$1 rc try; shift
  for try in "" _again; do
    $F rb "$name$try" "$@" > /dev/null 2>&1; rc=$?
    if grep -aq "differing bits" "$HERE/$name${try}_compare.txt" 2>/dev/null; then
      local line; line=$(grep -a "under .msk" "$HERE/$name${try}_compare.txt" | tail -1)
      if [ $rc -eq 0 ]; then P "JTAG $name$try: $line"; return 0; fi
      P "ATTENTION JTAG $name$try NOT clean: $line"; return 1
    fi
    P "ATTENTION JTAG $name$try: no readback (rc=$rc: $(grep -a 'PREP\|ERROR' "$HERE/$name$try.log" 2>/dev/null | tail -1 | cut -c1-120))"
  done; return 2; }
