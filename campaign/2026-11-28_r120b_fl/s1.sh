#!/bin/bash
# s1.sh - steps 1-3 on r120b: sanity (r120b_test, canary OFF), list A test + prod, canary candidates + 600 s idle.
export HLOCK_OWNER=claude-r120b-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120b/campaign/2026-11-28_r120b_fl; D=$PWD; ROOT=$(cd ../.. && pwd); L=$D/lists; B=r120b_test
export VLV_COLEND="0x401AA2 18 0x00200000 0x401B00 0x401AA3 20 0x8 0x401B01 0x001AA3 31 0x00010000 0x001B01 0x401B1D 35 0x00004000 0x401B81 0x401BA8 50 0x8 0x401BA9 0x401BA9 50 0x8 0x800000 0x001BA8 50 0x8 0x001BA9 0x001BA9 50 0x8 0x400000"
CAN="${CAN:-0x401B01 12 15}"
ok() { [ -e STOP ] && { echo "STOP file"; exit 0; }; }
for b in r120b_test r120b_prod; do A=$(ls -d $ROOT/builds/${b}_*+dirty | tail -1)
  bs=$(sha256sum $ROOT/bitstream/$b.bit | cut -d' ' -f1); as=$(sha256sum $A/$b.bit | cut -d' ' -f1); ms=$(sha256sum $A/$b.msk | cut -c1-16)
  [ "$bs" = "$as" ] || { echo "S0 FAIL $b bit != archive"; exit 1; }
  grep -q "bit_sha256=${bs:0:16}" $L/campaign_vectors_$b.tcl && grep -q "msk_sha256=$ms" $L/campaign_vectors_$b.tcl || { echo "S0 FAIL $b list header"; exit 1; }
  (cd $ROOT/vivado && python3 -B gen_vectors.py --verify $L/campaign_vectors_$b.tcl) || { echo "S0 FAIL $b checksum"; exit 1; }
  grep -q "maps: ok" $A/MANIFEST.txt || { echo "S0 FAIL $b maps"; exit 1; }
  echo "S0 OK $b bit=${bs:0:16} msk=$ms"; done
grep -q "bit_sha256=$(sha256sum $ROOT/bitstream/$B.bit | cut -d' ' -f1)" $L/selfupset_targets_$B.out && echo "S0 OK selfupset list"
[ -e S1_DONE ] || {
echo "S1 start $(date '+%T') $(uptime)"
./fl.sh run S1_01_vl_validate_$B $B vl_validate.tcl; echo "S1_01 rc=$? $(date '+%T')"; ok
./fl.sh rb S1_02_rb_baseline_$B $B; echo "S1_02 rc=$? $(date '+%T')"; ok
TMO=300 ./fl.sh run S1_03_pins_idle120_$B $B $ROOT/campaign/2026-11-25_pins/pins_idle.tcl 120; echo "S1_03 rc=$? $(date '+%T')"; ok
TMO=200 ./fl.sh run S1_04_idle30_attach_$B $B $ROOT/vivado/r117_idle.tcl 30 attach; echo "S1_04 rc=$? $(date '+%T')"; ok
TMO=400 ./fl.sh run S1_05_boot_$B $B $ROOT/campaign/2026-11-25_pins/pe_boot2.tcl 30 30 30; echo "S1_05 rc=$? $(date '+%T')"; ok
TMO=200 ./fl.sh run S1_06_ctrl18_$B $B $D/ctrl18.tcl; echo "S1_06 rc=$? $(date '+%T')"; ok
touch S1_DONE; echo "S1_DONE $(date '+%T') $(uptime)"; }
[ -e S2_DONE ] || {
TMO=2400 ./fl.sh run S2_01_stratA_$B $B campaign_v3.tcl 400 ${B}A 1 $L/campaign_vectors_$B.tcl 1 0; echo "S2_01 rc=$? $(date '+%T') $(uptime)"; ok
./fl.sh rb S2_02_rb_after_stratA_$B $B -; echo "S2_02 rc=$? $(date '+%T')"; ok
TMO=2700 ./fl.sh run S2_03_stratA_r120b_prod r120b_prod campaign_v3.tcl 400 r120b_prodA 1 $L/campaign_vectors_r120b_prod.tcl 1 1; echo "S2_03 rc=$? $(date '+%T') $(uptime)"; ok
touch S2_DONE; echo "S2_DONE $(date '+%T')"; }
[ -e S3_DONE ] || {
TMO=600 ./fl.sh run S3_01_canary_cand_$B $B campaign_v3.tcl 400 ${B}_cand 1 $L/canary_cand_$B.tcl 1 0; echo "S3_01 rc=$? $(date '+%T')"; ok
TMO=900 ./fl.sh run S3_02_canary_idle600_$B $B $ROOT/campaign/2026-11-25_rev119/can_idle.tcl 600 $CAN fresh; echo "S3_02 rc=$? $(date '+%T')"; ok
./fl.sh canoff S3_03a_canoff_$B $B; echo "S3_03a rc=$?"
./fl.sh rb S3_03_rb_after_canidle_$B $B -; echo "S3_03 rc=$? $(date '+%T')"; ok
touch S3_DONE; echo "S3_DONE $(date '+%T')"; }
