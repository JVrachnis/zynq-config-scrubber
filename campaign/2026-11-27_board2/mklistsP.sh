#!/usr/bin/env bash
# mklistsP.sh - list A for the RE-PLACED prod (thesis-extras/prod-timing/r119d_prod_eto_a607a84+dirty), with exactly the
# generator line of campaign/2026-11-26_r119d_run/mklists.sh for r119d_prod (same seed / n / tag / --avoid-essential),
# but from the re-placed archive's own .msk/.ebd/.bit -> the header names the re-placed bit sha (bitstream-match check).
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd); V=$ROOT/vivado; L=$HERE/lists; mkdir -p $L
P=/home/jvra/Unipi/thesis-extras/prod-timing/r119d_prod_eto_a607a84+dirty; TMP=$(mktemp -d)
cd $V
xz -dc $P/r119d_prod.ebd.xz > $TMP/p.ebd
nice -n 10 python3 gen_vectors.py --msk $P/r119d_prod.msk --ebd $TMP/p.ebd --bit $P/r119d_prod.bit --n 160 --seed 20261124 --tag r119d_prod --avoid-essential --outdir $L
rm -rf $TMP
mv $L/campaign_vectors_r119d_prod.tcl $L/campaign_vectors_r119d_prod_eto.tcl
cd $L && sha256sum * > SHA256SUMS && ls -la && head -5 campaign_vectors_r119d_prod_eto.tcl | cut -c1-200
