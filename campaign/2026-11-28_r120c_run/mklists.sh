#!/usr/bin/env bash
# mklists.sh - every list of the r120c record run, generated from each build's OWN archive (.ebd/.msk/.bit/.ll); each
# header names the bit sha256 it was made for, and the harness refuses a list of another bitstream (bitstream-match
# check). Same generators / seeds as the r119d run (list A seed 20261124 = the r120c first-light list A, checked
# byte-identical below; list B = --second, seed+1, no shared bit with A).
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd); V=$ROOT/vivado; L=$HERE/lists; mkdir -p $L
T=$ROOT/builds/r120c_test_6d986fe+dirty; P=$ROOT/builds/r120c_prod_6d986fe+dirty; S=$ROOT/builds/r120c_s4g64_6d986fe+dirty
FL=$ROOT/campaign/2026-11-28_r120c_fl/lists; TMP=$(mktemp -d)
echo "== bitstream match (bitstream/<b>.bit must equal the archive's .bit)"
for b in test prod s4g64; do a=$(sha256sum $ROOT/bitstream/r120c_$b.bit | cut -c1-16); c=$(sha256sum $ROOT/builds/r120c_${b}_6d986fe+dirty/r120c_$b.bit | cut -c1-16)
  [ "$a" = "$c" ] && echo "r120c_$b $a OK" || { echo "r120c_$b MISMATCH $a vs $c"; exit 1; }; done
cd $V
xz -dc $T/r120c_test.ebd.xz > $TMP/t.ebd; xz -dc $P/r120c_prod.ebd.xz > $TMP/p.ebd; xz -dc $S/r120c_s4g64.ebd.xz > $TMP/s.ebd
nice -n 10 python3 -B gen_vectors.py --msk $T/r120c_test.msk --ebd $TMP/t.ebd --bit $T/r120c_test.bit --n 160 --seed 20261124 --tag r120c_test --avoid-essential --second --outdir $TMP > $L/gen_vectors_test.log 2>&1; echo "gen test A+B rc=$?"
cp $TMP/campaign_vectors_r120c_test.tcl $TMP/campaign_vectors_r120c_testB.tcl $L/
nice -n 10 python3 -B gen_vectors.py --msk $P/r120c_prod.msk --ebd $TMP/p.ebd --bit $P/r120c_prod.bit --n 160 --seed 20261124 --tag r120c_prod --avoid-essential --outdir $L > $L/gen_vectors_prod.log 2>&1; echo "gen prod rc=$?"
nice -n 10 python3 -B gen_vectors.py --msk $S/r120c_s4g64.msk --ebd $TMP/s.ebd --bit $S/r120c_s4g64.bit --n 160 --seed 20261124 --tag r120c_s4g64 --avoid-essential --outdir $L > $L/gen_vectors_s4g64.log 2>&1; echo "gen s4g64 rc=$?"
nice -n 10 python3 -B selfupset_ebd.py --build $T --n 3000 --seed 20261124 --out $L/selfupset_targets_r120c_test.out > $L/selfupset_ebd.log 2>&1; echo "selfupset rc=$?"
nice -n 10 python3 -B gen_replay.py 2 --retarget replay_events_S2.tcl --msk $T/r120c_test.msk --ebd $TMP/t.ebd --bit $T/r120c_test.bit --seed 20261123 --out $L/replay_events_S2_pne_r120c_test.tcl > $L/gen_replay.log 2>&1; echo "replay rc=$?"
nice -n 10 python3 -B gen_replay.py 2 --audit $L/replay_events_S2_pne_r120c_test.tcl --msk $T/r120c_test.msk --ebd $TMP/t.ebd --bit $T/r120c_test.bit > $L/replay_audit_r120c_test.txt 2>&1; echo "replay audit rc=$?"
nice -n 10 python3 -B r117b_events.py --build $T --seed 7 --S 2 --out $L/capacity_events_r120c_test.tcl > $L/capacity_events.log 2>&1; echo "capacity rc=$?"
nice -n 10 python3 -B wd_targets.py --build $T --n 320 > $L/wd_candidates_r120c_test.txt 2> $L/wd_candidates_r120c_test.err; echo "wd_targets rc=$?"
rm -rf $TMP
echo "== list A identical to the first-light list A (same generator / seed / archive)"
for b in test prod s4g64; do cmp -s $L/campaign_vectors_r120c_$b.tcl $FL/campaign_vectors_r120c_$b.tcl && echo "list A $b identical" || echo "list A $b DIFFERS from first light"; done
cmp -s $L/selfupset_targets_r120c_test.out $FL/selfupset_targets_r120c_test.out && echo "selfupset targets identical" || echo "selfupset targets DIFFER"
cmp -s $L/wd_candidates_r120c_test.txt $FL/wd_candidates_r120c_test.txt && echo "wd candidates identical" || echo "wd candidates DIFFER"
echo "== headers"; for f in $L/*.tcl; do echo "$(basename $f): rows $(grep -c '^  {' $f) | $(grep -m1 -o 'bit_sha256=[0-9a-f]*\|bit sha256[^ ]* [0-9a-f]*' $f | head -1)"; done
cd $L && sha256sum *.tcl *.out *.txt > SHA256SUMS && ls -la
