#!/bin/bash
# s1.sh - step 1 sanity on r120_test, canary OFF
export HLOCK_OWNER=claude-r120-firstlight
cd /home/jvra/Unipi/fpgaMaster-r120/campaign/2026-11-28_r120_fl; D=$PWD; ROOT=$(cd ../.. && pwd); L=$D/lists; B=r120_test
ARC=$ROOT/builds/r120_test_7ca2450+dirty
export VLV_COLEND="0x401AA2 18 0x00200000 0x401B00 0x401AA3 20 0x8 0x401B01 0x001AA3 31 0x00010000 0x001B01 0x401B1D 35 0x00004000 0x401B81 0x401BA8 50 0x8 0x401BA9 0x401BA9 50 0x8 0x800000 0x001BA8 50 0x8 0x001BA9 0x001BA9 50 0x8 0x400000"
ok() { [ -e STOP ] && { echo "STOP file"; exit 0; }; }
for b in r120_test r120_prod; do A=$(ls -d $ROOT/builds/${b}_7ca2450+dirty)
  bs=$(sha256sum $ROOT/bitstream/$b.bit | cut -d' ' -f1); as=$(sha256sum $A/$b.bit | cut -d' ' -f1); ms=$(sha256sum $A/$b.msk | cut -c1-16)
  [ "$bs" = "$as" ] || { echo "S0 FAIL $b bit != archive"; exit 1; }
  grep -q "bit_sha256=${bs:0:16}" $L/campaign_vectors_$b.tcl && grep -q "msk_sha256=$ms" $L/campaign_vectors_$b.tcl || { echo "S0 FAIL $b list header"; exit 1; }
  (cd $ROOT/vivado && python3 -B gen_vectors.py --verify $L/campaign_vectors_$b.tcl) || { echo "S0 FAIL $b checksum"; exit 1; }
  grep -q "maps: ok" $A/MANIFEST.txt || { echo "S0 FAIL $b maps"; exit 1; }
  echo "S0 OK $b bit=${bs:0:16} msk=$ms"; done
grep -q "bit_sha256=$(sha256sum $ROOT/bitstream/$B.bit | cut -d' ' -f1)" $L/selfupset_targets_$B.out && echo "S0 OK selfupset list"
echo "S1 start $(date '+%T') $(uptime)"
./fl.sh run S1_01_vl_validate_$B $B vl_validate.tcl; echo "S1_01 rc=$? $(date '+%T')"; ok
./fl.sh rb S1_02_rb_baseline_$B $B; echo "S1_02 rc=$? $(date '+%T')"; ok
TMO=300 ./fl.sh run S1_03_pins_idle120_$B $B $ROOT/campaign/2026-11-25_pins/pins_idle.tcl 120; echo "S1_03 rc=$? $(date '+%T')"; ok
TMO=200 ./fl.sh run S1_04_idle30_attach_$B $B $ROOT/vivado/r117_idle.tcl 30 attach; echo "S1_04 rc=$? $(date '+%T')"; ok
TMO=400 ./fl.sh run S1_05_boot_$B $B $ROOT/campaign/2026-11-25_pins/pe_boot2.tcl 30 30 30; echo "S1_05 rc=$? $(date '+%T')"; ok
TMO=200 ./fl.sh run S1_06_ctrl18_$B $B $D/ctrl18.tcl; echo "S1_06 rc=$? $(date '+%T')"
echo "S1_DONE $(date '+%T') $(uptime)"
