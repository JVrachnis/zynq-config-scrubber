#!/bin/bash
# s7.sh - steps 7-9 + end state: hit storm (CTRL b18, canary OFF), three-arm self-upset block N=200 canary ON,
# S4G64 sanity + list A, then back to r120c_test (canary OFF) with a clean JTAG baseline. Resumable.
export HLOCK_OWNER=claude-r120c-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120c/campaign/2026-11-28_r120c_fl; D=$PWD; ROOT=$(cd ../.. && pwd); L=$D/lists; B=r120c_test; S=r120c_s4g64
ok() { [ -e STOP ] && { echo "STOP file"; exit 0; }; }
echo "S7 start $(date '+%T') $(uptime)"
[ -e S7_DONE ] || {
./fl.sh rb H0_rb_baseline_$B $B; r=$?; echo "H0 rc=$r $(date '+%T')"; [ $r -ne 0 ] && { touch STOP; exit 1; }
TMO=1800 ./fl.sh run H1_hs120_$B $B "$D/hs120.tcl" "$L/campaign_vectors_$B.tcl" 8 80 3; echo "H1 rc=$? $(date '+%T') $(uptime)"
./fl.sh rb H2_rb_after_$B $B -; r=$?; echo "H2 rc=$r $(date '+%T')"; [ $r -ne 0 ] && { touch STOP; exit 1; }
touch S7_DONE; }; ok
[ -e S8_DONE ] || { N=200 ./s8.sh; r=$?; echo "s8 rc=$r"; [ $r -ne 0 ] && exit 1; touch S8_DONE; }; ok
[ -e S9_DONE ] || {
./fl.sh run S9_01_vl_validate_$S $S vl_validate.tcl; echo "S9_01 rc=$? $(date '+%T')"; ok
./fl.sh rb S9_02_rb_baseline_$S $S; r=$?; echo "S9_02 rc=$r $(date '+%T')"; [ $r -ne 0 ] && { touch STOP; exit 1; }
TMO=300 ./fl.sh run S9_03_pins_idle120_$S $S $ROOT/campaign/2026-11-25_pins/pins_idle.tcl 120; echo "S9_03 rc=$? $(date '+%T')"; ok
TMO=2400 ./fl.sh run S9_04_stratA_$S $S campaign_v3.tcl 400 ${S}A 1 $L/campaign_vectors_$S.tcl 1 0; echo "S9_04 rc=$? $(date '+%T') $(uptime)"
./fl.sh rb S9_05_rb_after_stratA_$S $S -; r=$?; echo "S9_05 rc=$r $(date '+%T')"; [ $r -ne 0 ] && { touch STOP; exit 1; }
touch S9_DONE; }
./fl.sh rb END_rb_baseline_$B $B; echo "END rc=$? $(date '+%T')"
echo "S7CHAIN_DONE $(date '+%T')"
