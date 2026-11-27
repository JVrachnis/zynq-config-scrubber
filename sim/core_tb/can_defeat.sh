#!/bin/bash
# Rev. 1.19b - canary defeat runs (CANARY_NOTES.md section 8): section 14 with
# ONE canary mechanism removed (-gCAN_DEFEAT_G = bit) must FAIL its check.
#   ./can_defeat.sh [BIN_DIR] [defeat:sub ...]
# BIN_DIR: a directory holding an elaborated core_tb (built by build.sh,
# default: this directory). Logs: canlogs/def_<defeat>_sub<sub>.log, one
# summary line each (the first FAIL line, or "NO FAIL" = the check is blind).
HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="${1:-$HERE}"; shift || true
LIST="${*:-1:4 2:4 4:2 8:4 16:8 32:3 64:6 128:2}"
FLAGS="--std=08 -fsynopsys -frelaxed --work=work --workdir=work -P../injector_tb/unisim"
mkdir -p "$HERE/canlogs"
cd "$BIN"
for p in $LIST; do
  d=${p%%:*}; s=${p##*:}
  log="$HERE/canlogs/def_${d}_sub${s}.log"
  ghdl -r $FLAGS core_tb -gSECTION_G=14 -gCAN_SUB_G=$s -gCAN_DEFEAT_G=$d ${GEN:-} --stop-time=${STOP:-100ms} > "$log" 2>&1
  rc=$?
  f=$(grep -a -m1 "FAIL" "$log" | sed -E 's/^.*\(assertion failure\): //' | cut -c1-220)
  printf 'defeat %-4s sub %s rc %s  %s\n' "$d" "$s" "$rc" "${f:-NO FAIL (check blind to this defeat)}"
done
