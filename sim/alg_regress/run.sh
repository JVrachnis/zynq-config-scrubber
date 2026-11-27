#!/bin/bash
# sim/alg_regress/run.sh - correction-algorithm regression (Rev. 1.17: D2 veto,
# D3 decode, D4 frame-buffer flush). GHDL + Python 3 only.
#
#   ./run.sh                 all cases against the RTL of this working tree
#   ./run.sh a1 f3 e-E       selected cases (names as printed)
#   REF=c60f688 ./run.sh     the same benches against the RTL of a git commit
#                            (how the "before" lines are produced)
#
# Environment:
#   REF      git ref whose rtl/ is used instead of the working tree
#   D1       auto (default) | 0 | 1.  Defect D1 (parity_calculator: start_calc
#            not cleared on the end_frame_addr exit) makes every compare pass
#            over the LAST scanned column produce garbage parity. It belongs to
#            another change set. So that the result of this suite depends only
#            on the algorithm, the audit's one-line fix is applied TO THE
#            SCRATCH COPY when the unfixed text is found there ("auto"/"1").
#            Case h1 runs without it on purpose.
#   JOBS     parallel simulations (default: number of CPUs)
#   SCRATCH  build/log directory (default: a fresh mktemp directory)
#
# Nothing in the repository is written: RTL and benches are copied to SCRATCH.
# One line per case:  PASS|FAIL <case> <description> :: <measured values>
# Every frame write of every case is audited against the bench golden image
# (alg_tb.vhd, "AUDIT COMMIT"); viol = writes that turned a correct bit wrong.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
REF="${REF:-}"
D1="${D1:-auto}"
JOBS="${JOBS:-$(nproc)}"
SCRATCH="${SCRATCH:-$(mktemp -d "${TMPDIR:-/tmp}/alg_regress.XXXXXX")}"
mkdir -p "$SCRATCH"
FLAGS="--std=08 -fsynopsys -frelaxed --work=work --workdir=work -Punisim"

# ---- case table --------------------------------------------------------------
# name | scen | S | G | stop | rtl variant | extra ghdl args | pass criterion | description
# rtl variant: std; skipfast (skip timer 2^14 cycles, simulation speed only);
#              nod1 (D1 fix NOT applied to the scratch copy); norc (the
#              handler's re-count abort disabled in the scratch copy, to show
#              the syndrome-consistency veto alone); combinable with "_".
# criterion "XFAIL:<expr>": a documented limitation; reported as XFAIL when
#              <expr> is false (expected) and does not count as a failure.
CLEAN="viol==0 and dirty==0 and noop==0 and rate==0"
CASES=$(cat <<EOF
a1|1|2|64|6ms|std||$CLEAN and commits==4|(a) CERN_0 partial view: 26,27 seen, 8,9 (check bits 2,1) unseen
a2|11|2|64|6ms|std||$CLEAN and commits==4|(a) same staging, 8,9 carry data bits
a3|12|2|64|6ms|std||$CLEAN and commits==4|(a) same staging, 8,9 carry check bits 10,11
a4|1|4|64|6ms|std||$CLEAN|(a) CERN_0 pattern at S=4 (four subgroups)
b1|6|2|64|6ms|std||$CLEAN|(b) single-bit upset between detecting and compare pass
b2|61|2|64|6ms|std||$CLEAN|(b) double-bit upset between detecting and compare pass
b3|62|2|64|6ms|std||$CLEAN|(b) two-frame event landing while the scan is inside the column
c1|7|2|64|14ms|skipfast||viol==0 and commits==0 and dirty==2 and skip==1|(c) beyond-capacity pair, skip expiry mid-column (6 ms of retries)
e-A|20|2|64|6ms|std||$CLEAN and commits==2|(e) A: single-bit frames in two columns
e-B|21|2|64|6ms|std||$CLEAN and commits==2|(e) B: two singles, one column, two subgroups
e-C2|22|2|64|6ms|std||$CLEAN and commits==2|(e) C: two singles, same subgroup
e-C4|23|2|64|6ms|std||$CLEAN and commits==4|(e) C: four singles, same subgroup
e-D|24|2|64|6ms|std||$CLEAN and commits==1|(e) D: one adjacent double
e-F|25|2|64|6ms|std||$CLEAN and commits==2|(e) F: two doubles, two subgroups
e-E1|26|2|64|6ms|std||$CLEAN and commits==2|(e) E': double + single, same subgroup
e-H|27|2|64|6ms|std||$CLEAN and commits==2|(e) H: doubles in two columns
e-E|28|2|64|8ms|std||viol==0 and commits==0 and dirty==2 and skip==1|(e) E: two doubles, same subgroup = beyond capacity, declared
e-G|29|2|64|8ms|std||viol==0 and commits==0 and dirty==4 and skip==1|(e) G: four doubles, two per subgroup = beyond capacity, declared
e-odd3|30|2|64|10ms|std||$CLEAN and commits==3|(e) three bits in one frame (adjacent, spread, unlocated), alone in its subgroup
e-chk|31|2|64|8ms|std||$CLEAN and commits==5|(e) lone check-bit upsets: word 50 bits 0, 5, 10, 11, 12
e-chk2|32|2|64|6ms|std||$CLEAN and commits==2|(e) double + check-bit single, same subgroup
e-adj4|33|2|64|6ms|std||$CLEAN and commits==4|(e) four adjacent frames, one bit each (two per subgroup at S=2)
e-chk3|34|2|64|10ms|std||$CLEAN and commits==3|(e) doubles on word 50 bits 13:12 and 12:11, six spread bits in one frame: whole-frame writes, none vetoed
e-C2s4|22|4|64|6ms|std||$CLEAN and commits==2|(e) C at S=4, G=64
e-E1s4|26|4|64|6ms|std||$CLEAN and commits==2|(e) E' at S=4, G=64
e-Es4|28|4|64|8ms|std||viol==0 and commits==0 and dirty==2 and skip==1|(e) E at S=4, G=64
e-adj4s4|33|4|128|6ms|std||$CLEAN and commits==4|(e) four adjacent frames at S=4, G=128 (one per subgroup)
f1|40|2|64|6ms|std||$CLEAN and commits==2|(f) same data bit in two frames of one subgroup
f2|41|2|64|6ms|std||$CLEAN and commits==2|(f) same check bit 2 in two frames of one subgroup (syndrome 0x1004 twice)
f3|42|2|64|6ms|std||$CLEAN and commits==2|(f) same check bit 10 in two frames (0x1400 twice)
f4|43|2|64|6ms|std||$CLEAN and commits==2|(f) overall-parity bit 12 in two frames (0x1000 twice)
f5|44|2|64|6ms|std||$CLEAN and commits==3|(f) same data bit in three frames of one subgroup
f6|13|2|64|6ms|std||$CLEAN and commits==2|(f) same data bit, partial view (one frame seen, one not)
f7|45|2|64|6ms|std||$CLEAN and commits==4|(f) CERN_0 aftermath: 8,26 = 0x1004 and 9,27 = 0x1002
h1|2|2|64|10ms|nod1||viol==0|garbage parity (D1 left active, last column): no bad write allowed
h2|2|2|64|10ms|std||$CLEAN and commits==2|last column with D1 fixed: corrected, one write per frame
i1|5|2|64|6ms|std|-gDYN_FRAME=30|$CLEAN and commits==1|D5: masked frame changed (zero-syndrome pattern), then a single-bit upset in its subgroup
i2|51|2|64|6ms|std|-gDYN_FRAME=30 -gDYN_PAT=1|viol==0 and commits==0 and vetoes>0|D5: masked frame changed (non-zero syndrome), then a double: vetoed, no write
i3|52|2|64|6ms|std|-gDYN_FRAME=30|XFAIL:viol==0|residual hole: masked frame changed with a ZERO-syndrome pattern, then a double (whole-frame write)
k1|53|2|64|6ms|std||viol==0 and commits==1 and good==1 and dirty==1 and noop==0 and rate==0|invisible frame (zero-syndrome nibble, ordinary frame), then a single in its subgroup: one-bit write, nothing imported
k3|55|2|64|6ms|std||viol==0 and commits==0 and dirty==1|invisible frame alone: not detected, not written (documented blind spot of the ECC)
k2|54|2|64|6ms|std||XFAIL:viol==0|KNOWN LIMITATION: invisible frame, then a double in its subgroup: whole-frame write imports the invisible bits
k4|56|2|64|6ms|std||XFAIL:viol==0|KNOWN LIMITATION: invisible frame, then a single at one of its bit positions: parity fallback imports
k5|57|2|64|6ms|std||XFAIL:viol==0|KNOWN LIMITATION: invisible frame, then an unlocated three-bit error in its subgroup: whole-frame write imports
a1v|1|2|64|6ms|norc||$CLEAN and commits==4 and vetoes>0|veto alone (re-count disabled in the scratch copy): CERN_0 partial view
b1v|6|2|64|6ms|norc||$CLEAN and vetoes>0|veto alone: single-bit upset between detecting and compare pass
b2v|61|2|64|6ms|norc||$CLEAN and vetoes>0|veto alone: double-bit upset between detecting and compare pass
c1v|7|2|64|14ms|skipfast_norc||viol==0 and commits==0 and dirty==2 and skip==1|veto alone: skip expiry mid-column
j1v|81|2|64|8ms|norc||viol==0 and dirty==0 and vetoes>0|veto alone: core clock gated inside the compare pass
j1|81|2|64|8ms|std||viol==0 and dirty==0|D4: core clock gated 3 us inside the compare pass
j2|8|2|64|8ms|std||thaw_worse==0 and dirty==0 and rate==0|D4: core clock gated in the write burst: clean after the thaw
EOF
)

# ---- scratch RTL trees ----------------------------------------------------------
prep_tree() {  # $1 = variant
  local D="$SCRATCH/$1"
  [ -f "$D/.built" ] && return 0
  rm -rf "$D"; mkdir -p "$D/work" "$D/unisim"
  if [ -n "$REF" ]; then
    git -C "$REPO" archive "$REF" rtl sim/injector_tb/unisim_stub.vhd | tar -x -C "$D" || return 1
    mv "$D/sim/injector_tb/unisim_stub.vhd" "$D/"
  else
    cp -r "$REPO/rtl" "$D/rtl"; cp "$REPO/sim/injector_tb/unisim_stub.vhd" "$D/"
  fi
  cp "$HERE/alg_tb.vhd" "$D/"
  if [[ "$1" != *nod1* ]] && [ "$D1" != 0 ]; then
    python3 - "$D/rtl/modules/parity_calculator/parity_calculator.vhd" <<'PYEOF' > "$D/d1.txt"
import sys
p = sys.argv[1]; s = open(p).read()
old = """          parity_calc_done        <= '1';
          pmem_word_read          <= '0';
        elsif initialized = '1' and pass_frames"""
new = """          parity_calc_done        <= '1';
          start_calc              <= '0';   -- D1 one-line fix, scratch copy only
          pmem_word_read          <= '0';
        elsif initialized = '1' and pass_frames"""
if s.count(old) == 1:
    open(p, "w").write(s.replace(old, new)); print("applied")
else:
    print("not-needed")
PYEOF
  else
    python3 - "$D/rtl/modules/parity_calculator/parity_calculator.vhd" <<'PYEOF' > "$D/d1.txt"
import sys
s = open(sys.argv[1]).read()
old = """          parity_calc_done        <= '1';
          pmem_word_read          <= '0';
        elsif initialized = '1' and pass_frames"""
print("left-active" if s.count(old) == 1 else "already-fixed")
PYEOF
  fi
  if [[ "$1" == *norc* ]]; then
    python3 - "$D/rtl/modules/syndrome_handler/syndrome_handler.vhd" <<'PYEOF'
import sys
p = sys.argv[1]; s = open(p).read()
old = "rc_abort     <= '1';"
if s.count(old) == 1:
    s = s.replace(old, "rc_abort     <= '0';  -- regression: norc")
    s = s.replace("SHDBG RECOUNT abort:", "SHDBG RECOUNT (disabled, would abort):")
    s = s.replace(" - episode dropped, no write", "")
    open(p, "w").write(s)
PYEOF
  fi
  if [[ "$1" == *skipfast* ]]; then
    python3 - "$D/rtl/v1.8/scrubber_ip.vhd" <<'PYEOF' || return 1
import sys
p = sys.argv[1]; s = open(p).read()
old = "skip_timer      <= (others=>'1');"
assert s.count(old) == 1
open(p, "w").write(s.replace(old, "skip_timer      <= to_unsigned(16383, 29);  -- regression: skipfast"))
PYEOF
  fi
  ( cd "$D"; R=rtl
    ghdl -a --std=08 -fsynopsys --work=unisim --workdir=unisim unisim_stub.vhd &&
    ghdl -a $FLAGS $R/v1.8/log2_pkg.vhd $R/v1.8/icape_common.vhd $R/v1.8/scrubber_ip_pkg.vhd $R/v1.8/device_geometry_pkg.vhd \
      $R/modules/mem_blocks/dualportmem.vhd $R/modules/mem_blocks/pchk_dualportmem.vhd $R/modules/mem_blocks/fwft_fifo.vhd \
      $R/modules/icap_controller/icap_controller.vhd $R/modules/icap_arbiter/icap_arbiter.vhd \
      $R/modules/golden_parity_mem/golden_parity_mem.vhd $R/modules/calc_parity_mem/calc_parity_mem.vhd \
      $R/modules/parity_calculator/parity_calculator.vhd $R/modules/syndrome_handler/syndrome_handler.vhd \
      $R/modules/edc_algorithm/calc_mem_read_arbiter.vhd $R/modules/edc_algorithm/algorithm_icap_if.vhd \
      $R/modules/edc_algorithm/algorithm_state_machine.vhd $R/modules/edc_algorithm/edc_algorithm.vhd \
      $R/modules/fault_injection/fault_Injection.vhd $R/v1.8/scrubber_ip.vhd alg_tb.vhd &&
    ghdl -e $FLAGS alg_tb ) > "$D/build.txt" 2>&1 || { echo "BUILD FAILED ($1), see $D/build.txt"; return 1; }
  touch "$D/.built"
}

run_case() {  # one line of the table
  local name scen S G stop var extra crit desc
  IFS='|' read -r name scen S G stop var extra crit desc <<< "$1"
  local D="$SCRATCH/$var" LOG="$SCRATCH/$name.txt"
  if [[ "$var" == *nod1* ]] && [ "$(cat "$D/d1.txt" 2>/dev/null)" = already-fixed ]; then
    echo "SKIP $name $desc :: D1 is already fixed in this RTL, the case cannot be staged"; return
  fi
  ( cd "$D" && ghdl -r $FLAGS alg_tb -gSCEN=$scen -gS_TB=$S -gG_TB=$G $extra --stop-time=$stop ) > "$LOG" 2>&1
  python3 - "$LOG" "$name" "$crit" "$desc" <<'PYEOF'
import re, sys
log, name, crit, desc = sys.argv[1:5]
t = open(log, errors="replace").read()
v = dict(viol=t.count("AUDIT VIOLATION"), audited=t.count("AUDIT COMMIT"),
         vetoes=t.count("SMDBG VETO"), recounts=t.count("SHDBG RECOUNT abort"),
         fbuf=t.count("IFDBG frame buffer holds"))
m = re.search(r"REGRESS scen=.*", t)
if not m or "REGRESS SCENARIO DONE" not in t:
    print("FAIL %s %s :: scenario did not finish (see %s)" % (name, desc, log)); sys.exit(0)
for k, x in re.findall(r"(\w+)=('?[\w-]+'?)", m.group(0)):
    v[k] = int(x.strip("'")) if x.strip("'").lstrip("-").isdigit() else x
n = re.search(r"REGRESS-NOTE scen=8 after thaw: commits=(\d+) worse=(\d+)", t)
if n: v["thaw_commits"], v["thaw_worse"] = int(n.group(1)), int(n.group(2))
f = re.search(r"REGRESS-NOTE scen=8 while frozen: commits=(\d+) worse=(\d+)", t)
if f: v["frozen_commits"], v["frozen_worse"] = int(f.group(1)), int(f.group(2))
xf = crit.startswith("XFAIL:")
if xf: crit = crit[6:]
try: ok = bool(eval(crit, {}, v))
except Exception as e: ok = False; v["criterion_error"] = str(e)
keys = ["commits", "good", "worse", "noop", "dirty", "rate", "skip", "viol", "vetoes", "recounts", "fbuf",
        "frozen_worse", "thaw_worse"]
print("%s %s %s :: %s" % ((("XPASS" if ok else "XFAIL") if xf else ("PASS" if ok else "FAIL")), name, desc,
      " ".join("%s=%s" % (k, v[k]) for k in keys if k in v)))
PYEOF
}
export -f run_case; export SCRATCH FLAGS

# ---- unit benches: decode (d1) and syndrome calculator (d2) ----------------------
unit_cases() {
  local D="$SCRATCH/std" BIT="$REPO/bitstream/night_prod.bit"
  [ -f "$BIT" ] || BIT=-
  ( cd "$D" && cp "$HERE/dec_tb.vhd" "$HERE/syncalc_tb.vhd" . &&
    ghdl -a $FLAGS dec_tb.vhd && ghdl -e $FLAGS dec_tb &&
    ghdl -r $FLAGS dec_tb --stop-time=2ms > decode_dump.txt 2>&1 ) > "$SCRATCH/d1_build.txt" 2>&1
  if python3 "$HERE/fecc_ref.py" check "$BIT" "$D/decode_dump.txt" > "$SCRATCH/d1.txt" 2>&1; then r=PASS; else r=FAIL; fi
  echo "$r d1 (d) exhaustive decode, 3232 single-bit positions incl. word 50, all 8192 syndromes :: $(grep -E 'corrected to golden|not a single-bit|above 100' "$SCRATCH/d1.txt" | sed -E 's/^.*RTL decode: /located=/; s/^syndromes that are not a single-bit position but decode with odd=1: /aliases=/; s/^syndromes whose word index is above 100: /index>100=/' | tr '\n' ' ')"
  python3 "$HERE/fecc_ref.py" vectors "$BIT" "$D/vectors.txt" > "$SCRATCH/d2.txt" 2>&1
  if ( cd "$D" && ghdl -a $FLAGS syncalc_tb.vhd && ghdl -e $FLAGS syncalc_tb &&
       ghdl -r $FLAGS syncalc_tb -gVEC=vectors.txt --stop-time=40ms ) >> "$SCRATCH/d2.txt" 2>&1 \
     && grep -q "consistent_refused=0 inconsistent_accepted=0" "$SCRATCH/d2.txt"; then r=PASS; else r=FAIL; fi
  l="$(grep -a -m1 '^SYNCALC vectors' "$SCRATCH/d2.txt")"
  [ -n "$l" ] || l="bench does not build against this RTL (no syndrome calculator / veto ports)"
  echo "$r d2 (d) streaming syndrome calculator + veto decision, 3232 single-bit and 600 multi-bit patterns :: $l"
}

# ---- main ------------------------------------------------------------------------
echo "alg_regress: RTL = ${REF:-working tree at $(git -C "$REPO" rev-parse --short HEAD 2>/dev/null)}, scratch = $SCRATCH"
SEL="$*"
want() { [ -z "$SEL" ] && return 0; for s in $SEL; do [ "$s" = "$1" ] && return 0; done; return 1; }
LIST=""; VARS=""
while IFS= read -r line; do
  n="${line%%|*}"; want "$n" || continue
  LIST="$LIST$line"$'\n'
  v="$(echo "$line" | cut -d'|' -f6)"; case " $VARS " in *" $v "*) ;; *) VARS="$VARS $v";; esac
done <<< "$CASES"
if want d1 || want d2; then case " $VARS " in *" std "*) ;; *) VARS="$VARS std";; esac; fi
for v in $VARS; do prep_tree "$v" || exit 2; done
[ -f "$SCRATCH/std/d1.txt" ] && echo "alg_regress: D1 one-line fix on the scratch copy: $(cat "$SCRATCH/std/d1.txt")"
OUT="$SCRATCH/results.txt"; : > "$OUT"
if want d1 || want d2; then unit_cases | tee -a "$OUT"; fi
printf '%s' "$LIST" | grep -v '^$' | xargs -d '\n' -P "$JOBS" -I{} bash -c 'run_case "$1"' _ {} | tee -a "$OUT"
P=$(grep -c '^PASS' "$OUT"); F=$(grep -c '^FAIL' "$OUT"); K=$(grep -c '^SKIP' "$OUT"); X=$(grep -c '^XFAIL' "$OUT")
python3 - "$OUT" "$SCRATCH" <<'PYEOF'
import re, sys
aud = vio = exc = 0; where = []
for line in open(sys.argv[1]):
    m = re.match(r"(\w+) (\S+) .* :: (.*)", line)
    if not m or "viol=" not in m.group(3): continue
    v = dict(kv.split("=") for kv in m.group(3).split() if "=" in kv)
    try: aud += open("%s/%s.txt" % (sys.argv[2], m.group(2)), errors="replace").read().count("AUDIT COMMIT")
    except OSError: pass
    n = int(v["viol"]); vio += n
    if n:
        # documented exceptions: XFAIL cases, writes issued while the core clock is gated
        e = n if m.group(1) == "XFAIL" else min(n, int(v.get("frozen_worse", 0)))
        exc += e; where.append("%s:%d" % (m.group(2), n))
print("per-write audit (g): %d frame writes audited in the bench cases; %d made a frame worse%s; outside the documented exceptions (XFAIL case, writes while the core clock is gated): %d"
      % (aud, vio, (" (" + ", ".join(where) + ")") if where else "", vio - exc))
PYEOF
echo "SUMMARY: $P passed, $F failed, $X known limitation (XFAIL), $K skipped  (RTL = ${REF:-working tree})"
[ "$F" -eq 0 ]
