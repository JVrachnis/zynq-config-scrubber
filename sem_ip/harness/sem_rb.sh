#!/usr/bin/env bash
# sem_rb.sh <name> <bit|-> <clean|event> [F W M ...]     - JTAG adjudication for the SEM build
# Copy of vivado/rb_cycle.sh + rb_event_cycle.sh semantics, with sem_rb_prep/post instead of the scrubber's:
#   clean : SEM -> Idle, whole-device JTAG readback, rb_compare --expect-clean under the SEM build's .msk
#           (env PLANTED="F:W:M ..." additionally classifies residues with sem_adjudicate.py)
#   event : plant the bits with SEM in Idle -> readback #1 must show EXACTLY them (landing, --expect);
#           SEM -> Observation (post release) -> readback #2 must be clean (correction, --expect-clean)
# rb_jtag.tcl and rb_compare.py are used UNCHANGED from the repo. Output in $HOUT (default sem-ip/campaign/<date>).
set -u
H=$(cd "$(dirname "$0")/.." && pwd); REPO=/home/jvra/Unipi/fpgaMaster-int
VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
OUT=${HOUT:-$H/campaign/$(date +%F)}; mkdir -p "$OUT"
name=$1; bit=$2; mode=$3; shift 3
: "${HBIT:?export HBIT=<SEM bitstream> (also when bit is -)}"; export HBIT
ref=$HBIT; [ "$bit" != "-" ] && ref=$bit
sha=$(sha256sum "$ref" | cut -d' ' -f1)
msk=""; for m in $H/builds/*/MANIFEST.txt; do grep -q "$sha" "$m" && msk=$(ls $(dirname $m)/*.msk | head -1); done
[ -n "$msk" ] || { echo "no sem-ip/builds/*/MANIFEST.txt lists $sha"; exit 2; }
LOCK=/tmp/board.lock
if [ -e $LOCK ] && [ "$(cat $LOCK)" != "${HLOCK_OWNER:-}" ]; then echo "board locked by $(cat $LOCK)"; exit 1; fi
[ -e "$OUT/$name.log" ] && { echo "$OUT/$name.log exists"; exit 1; }
[ -z "${HLOCK_OWNER:-}" ] && echo "$name" > $LOCK
L=$OUT/$name.log; cd $H/harness
echo "=== $name $(date '+%F %T') sem_rb mode=$mode bit=$bit ref_sha=${sha:0:16} msk=$msk plants=$*" > "$L"
restart() { pkill -x hw_server; pkill -x xsdb; sleep 3; $VIV/hw_server -d > /dev/null 2>&1; sleep 3; }
readback() {  # $1 = suffix
  timeout 600 $VIV/vivado -mode batch -nojournal -log "$OUT/${name}$1_vivado.log" -source $REPO/vivado/rb_jtag.tcl \
    -tclargs "$OUT/${name}$1" 2>&1 | grep -a "^RB \|ERROR" >> "$L"; }
restart
pbit=$bit; [ "$mode" = event ] && pbit=$ref   # event mode always programs: a previous readback leaves SEM dead (F0)
timeout 300 $VIV/xsdb sem_rb_prep.tcl "$pbit" "$@" >> "$L" 2>&1
grep -aq "PREP handoff=1 frames_static=1" "$L" || { echo "PREP FAILED - no readback" >> "$L"; rc=2; }
rc=${rc:-0}
if [ $rc -eq 0 ]; then
  exp=$(grep -a '^EXPECT' "$L" | tail -1 | cut -d' ' -f2-)
  if [ "$mode" = event ]; then
    readback _held
    python3 $REPO/vivado/rb_compare.py "$OUT/${name}_held.bin" --bit "$ref" --msk "$msk" --expect $exp --list 60 > "$OUT/${name}_held_compare.txt" 2>&1; r1=$?
    # F0 finding: SEM does not survive readback_hw_device -> record its state, re-program, re-plant the same bits,
    # let SEM correct them (SEM_PREP_OBSERVE=1), back to Idle, then readback #2.
    timeout 300 $VIV/xsdb sem_rb_post.tcl keephold >> "$L" 2>&1
    restart; SEM_PREP_OBSERVE=1 timeout 300 $VIV/xsdb sem_rb_prep.tcl "$ref" "$@" >> "$L" 2>&1
    readback _full
    python3 $REPO/vivado/rb_compare.py "$OUT/${name}_full.bin" --bit "$ref" --msk "$msk" --expect-clean --list 60 > "$OUT/${name}_full_compare.txt" 2>&1; r2=$?
    [ -n "$exp" ] && python3 $H/harness/sem_adjudicate.py "$OUT/${name}_full.bin" --bit "$ref" --msk "$msk" --planted $exp >> "$L" 2>&1
    echo "landing rc=$r1 correction rc=$r2" >> "$L"; rc=$(( r1 > r2 ? r1 : r2 ))
  else
    readback ""
    python3 $REPO/vivado/rb_compare.py "$OUT/$name.bin" --bit "$ref" --msk "$msk" --expect-clean --list 60 > "$OUT/${name}_compare.txt" 2>&1; rc=$?
    [ -n "${PLANTED:-}" ] && python3 $H/harness/sem_adjudicate.py "$OUT/$name.bin" --bit "$ref" --msk "$msk" --planted $PLANTED >> "$L" 2>&1
  fi
  timeout 300 $VIV/xsdb sem_rb_post.tcl ${RB_POST:-keephold} >> "$L" 2>&1   # SEM is dead after a readback (F0): only record its state
fi
echo "--- $name finished $(date '+%F %T') rc=$rc" >> "$L"
pkill -x hw_server; pkill -x xsdb
[ -z "${HLOCK_OWNER:-}" ] && rm -f $LOCK
exit $rc
