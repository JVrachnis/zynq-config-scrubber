#!/usr/bin/env bash
# mklists.sh - r120c first-light lists, from each build's OWN archive (header = bit sha -> bitstream-match check).
# Same generator lines / seeds as r120b_fl/mklists.sh; + list A for r120c_s4g64.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd); V=$ROOT/vivado; L=$HERE/lists; mkdir -p $L
T=$ROOT/builds/r120c_test_6d986fe+dirty; P=$ROOT/builds/r120c_prod_6d986fe+dirty; S=$ROOT/builds/r120c_s4g64_6d986fe+dirty; TMP=$(mktemp -d)
cd $V
xz -dc $T/r120c_test.ebd.xz > $TMP/t.ebd; xz -dc $P/r120c_prod.ebd.xz > $TMP/p.ebd; xz -dc $S/r120c_s4g64.ebd.xz > $TMP/s.ebd
nice -n 10 python3 -B gen_vectors.py --msk $T/r120c_test.msk --ebd $TMP/t.ebd --bit $T/r120c_test.bit --n 160 --seed 20261124 --tag r120c_test --avoid-essential --outdir $L > $L/gen_vectors_test.log 2>&1; echo "gen test rc=$?"
nice -n 10 python3 -B gen_vectors.py --msk $P/r120c_prod.msk --ebd $TMP/p.ebd --bit $P/r120c_prod.bit --n 160 --seed 20261124 --tag r120c_prod --avoid-essential --outdir $L > $L/gen_vectors_prod.log 2>&1; echo "gen prod rc=$?"
nice -n 10 python3 -B gen_vectors.py --msk $S/r120c_s4g64.msk --ebd $TMP/s.ebd --bit $S/r120c_s4g64.bit --n 160 --seed 20261124 --tag r120c_s4g64 --avoid-essential --outdir $L > $L/gen_vectors_s4g64.log 2>&1; echo "gen s4g64 rc=$?"
nice -n 10 python3 -B selfupset_ebd.py --build $T --n 3000 --seed 20261124 --out $L/selfupset_targets_r120c_test.out > $L/selfupset_ebd.log 2>&1; echo "selfupset rc=$?"
nice -n 10 python3 -B canary_pick.py --build $T > $L/canary_pick.log 2>&1; echo "canary_pick rc=$?"
nice -n 10 python3 -B wd_targets.py --build $T --n 320 > $L/wd_candidates_r120c_test.txt 2> $L/wd_candidates_r120c_test.err; echo "wd_targets rc=$?"
nice -n 10 python3 -B $HERE/bank_pick.py --build $T > $L/bank_pick_r120c_test.out 2> $L/bank_pick.err; echo "bank_pick rc=$?"
rm -rf $TMP
cd $L && sha256sum *.tcl *.out *.txt > SHA256SUMS && ls -la
