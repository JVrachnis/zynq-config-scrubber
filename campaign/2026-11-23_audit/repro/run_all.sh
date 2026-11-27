#!/bin/bash
# run_all.sh - every audit scenario; results (AUDIT lines only) in $OUT.
# ~10 min on a laptop; the three variant groups run in parallel.
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${OUT:-/tmp/claude-1000/rtl_audit/results}"
mkdir -p "$OUT"
cd "$HERE"
(
  ./run_audit.sh base 2  2 64 30ms               > "$OUT/base_scen2_S2.txt"  2>&1
  ./run_audit.sh base 1  2 64 30ms               > "$OUT/base_scen1_S2.txt"  2>&1
  ./run_audit.sh base 11 2 64 30ms               > "$OUT/base_scen11_S2.txt" 2>&1
  ./run_audit.sh base 12 2 64 30ms               > "$OUT/base_scen12_S2.txt" 2>&1
  ./run_audit.sh base 4  2 64 30ms               > "$OUT/base_scen4_S2.txt"  2>&1
  ./run_audit.sh base 5  2 64 30ms -gDYN_FRAME=30 > "$OUT/base_scen5_S2.txt" 2>&1
  ./run_audit.sh base 6  2 64 30ms               > "$OUT/base_scen6_S2.txt"  2>&1
  ./run_audit.sh base 61 2 64 30ms               > "$OUT/base_scen61_S2.txt" 2>&1
  ./run_audit.sh base 3  4 64 40ms               > "$OUT/base_scen3_S4.txt"  2>&1
  ./run_audit.sh base 31 4 64 40ms               > "$OUT/base_scen31_S4.txt" 2>&1
  ./run_audit.sh base 1  4 64 30ms               > "$OUT/base_scen1_S4.txt"  2>&1
) &
(
  ./run_audit.sh fixB 2  2 64 30ms               > "$OUT/fixB_scen2_S2.txt"  2>&1
  ./run_audit.sh fixB 3  4 64 40ms               > "$OUT/fixB_scen3_S4.txt"  2>&1
  ./run_audit.sh fixB 3  2 64 40ms               > "$OUT/fixB_scen3_S2.txt"  2>&1
  ./run_audit.sh fixB 3  4 128 40ms              > "$OUT/fixB_scen3_S4G128.txt" 2>&1
  ./run_audit.sh fixB 1  2 64 30ms               > "$OUT/fixB_scen1_S2.txt"  2>&1
) &
(
  ./run_audit.sh skipfast 7 2 64 40ms            > "$OUT/skipfast_scen7_S2.txt" 2>&1
  ./run_audit.sh base_frz 8  2 64 30ms           > "$OUT/base_scen8_S2.txt"  2>&1
  ./run_audit.sh base_frz 81 2 64 30ms           > "$OUT/base_scen81_S2.txt" 2>&1
) &
wait
echo SCENARIOS_DONE > "$OUT/DONE"

# --- syndrome decode (exhaustive) and watchdog harness ----------------------
T="$(dirname "$OUT")/misc"; mkdir -p "$T"; cd "$T"
cp "$HERE/synmap_tb.vhd" "$HERE/wd_repro.vhd" .
ghdl -a --std=08 -fsynopsys synmap_tb.vhd && ghdl -e --std=08 -fsynopsys synmap_tb \
  && ghdl -r --std=08 -fsynopsys synmap_tb --stop-time=9000ns > synmap_dump.txt 2>&1
python3 "$HERE/syndrome_check.py" "$HERE/../../../bitstream/night_prod.bit" synmap_dump.txt > "$OUT/syndrome_check.txt" 2>&1
ghdl -a --std=08 wd_repro.vhd && ghdl -e --std=08 wd_repro
( ghdl -r --std=08 wd_repro 2>&1 | tail -3
  ghdl -r --std=08 wd_repro -gHW_WRAP=true 2>&1 | tail -3
  ghdl -r --std=08 wd_repro -gwd_timeout_cycles=8388608 -gNCYC=20000000 2>&1 | tail -3 ) > "$OUT/wd_repro.txt" 2>&1
echo ALLDONE >> "$OUT/DONE"
