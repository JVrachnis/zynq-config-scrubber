#!/usr/bin/env bash
# mklists.sh - r120b first-light lists, from each build's OWN archive (header = bit sha -> bitstream-match check).
# Same generator lines / seeds as r120_fl/mklists.sh (and r119d_run for wd_targets --n 320); + bank_pick.py.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd); V=$ROOT/vivado; L=$HERE/lists; mkdir -p $L
T=$ROOT/builds/r120b_test_6f4c7b6+dirty; P=$ROOT/builds/r120b_prod_6d55815+dirty; TMP=$(mktemp -d)
cd $V
xz -dc $T/r120b_test.ebd.xz > $TMP/t.ebd; xz -dc $P/r120b_prod.ebd.xz > $TMP/p.ebd
nice -n 10 python3 -B gen_vectors.py --msk $T/r120b_test.msk --ebd $TMP/t.ebd --bit $T/r120b_test.bit --n 160 --seed 20261124 --tag r120b_test --avoid-essential --outdir $L > $L/gen_vectors_test.log 2>&1; echo "gen test rc=$?"
nice -n 10 python3 -B gen_vectors.py --msk $P/r120b_prod.msk --ebd $TMP/p.ebd --bit $P/r120b_prod.bit --n 160 --seed 20261124 --tag r120b_prod --avoid-essential --outdir $L > $L/gen_vectors_prod.log 2>&1; echo "gen prod rc=$?"
nice -n 10 python3 -B selfupset_ebd.py --build $T --n 3000 --seed 20261124 --out $L/selfupset_targets_r120b_test.out > $L/selfupset_ebd.log 2>&1; echo "selfupset rc=$?"
nice -n 10 python3 -B canary_pick.py --build $T > $L/canary_pick.log 2>&1; echo "canary_pick rc=$?"
nice -n 10 python3 -B wd_targets.py --build $T --n 320 > $L/wd_candidates_r120b_test.txt 2> $L/wd_candidates_r120b_test.err; echo "wd_targets rc=$?"
nice -n 10 python3 -B $HERE/bank_pick.py --build $T > $L/bank_pick_r120b_test.out 2> $L/bank_pick.err; echo "bank_pick rc=$?"
rm -rf $TMP
cd $L && sha256sum *.tcl *.out *.txt > SHA256SUMS && ls -la
