#!/usr/bin/env bash
# mklists.sh - r120 first-light lists, from each build's OWN archive (header = bit sha -> bitstream-match check).
# Same generator lines / seeds as campaign/2026-11-26_r119d_run/mklists.sh.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd); V=$ROOT/vivado; L=$HERE/lists; mkdir -p $L
T=$ROOT/builds/r120_test_7ca2450+dirty; P=$ROOT/builds/r120_prod_7ca2450+dirty; TMP=$(mktemp -d)
cd $V
xz -dc $T/r120_test.ebd.xz > $TMP/t.ebd; xz -dc $P/r120_prod.ebd.xz > $TMP/p.ebd
nice -n 10 python3 -B gen_vectors.py --msk $T/r120_test.msk --ebd $TMP/t.ebd --bit $T/r120_test.bit --n 160 --seed 20261124 --tag r120_test --avoid-essential --outdir $L > $L/gen_vectors_test.log 2>&1; echo "gen test rc=$?"
nice -n 10 python3 -B gen_vectors.py --msk $P/r120_prod.msk --ebd $TMP/p.ebd --bit $P/r120_prod.bit --n 160 --seed 20261124 --tag r120_prod --avoid-essential --outdir $L > $L/gen_vectors_prod.log 2>&1; echo "gen prod rc=$?"
nice -n 10 python3 -B selfupset_ebd.py --build $T --n 3000 --seed 20261124 --out $L/selfupset_targets_r120_test.out > $L/selfupset_ebd.log 2>&1; echo "selfupset rc=$?"
nice -n 10 python3 -B canary_pick.py --build $T > $L/canary_pick.log 2>&1; echo "canary_pick rc=$?"
rm -rf $TMP
cd $L && sha256sum *.tcl *.out > SHA256SUMS && ls -la
