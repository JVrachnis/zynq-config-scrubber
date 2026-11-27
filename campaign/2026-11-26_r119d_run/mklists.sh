#!/usr/bin/env bash
# mklists.sh - every list of the r119d run, generated from each build's OWN archive (.ebd/.msk/.bit/.ll); each header
# names the bit sha256 it was made for, and the harness refuses a list of another bitstream (bitstream-match check).
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd); V=$ROOT/vivado; L=$HERE/lists; mkdir -p $L
T=$ROOT/builds/r119d_test_458d49d+dirty; P=$ROOT/builds/r119d_prod_a607a84+dirty; TMP=$(mktemp -d)
cd $V
xz -dc $T/r119d_test.ebd.xz > $TMP/t.ebd; xz -dc $P/r119d_prod.ebd.xz > $TMP/p.ebd
# list A (must equal the archived one) + independent list B (seed+1, no shared bit)
python3 gen_vectors.py --msk $T/r119d_test.msk --ebd $TMP/t.ebd --bit $T/r119d_test.bit --n 160 --seed 20261124 --tag r119d_test --avoid-essential --second --outdir $TMP
cp $TMP/campaign_vectors_r119d_test.tcl $TMP/campaign_vectors_r119d_testB.tcl $L/
python3 gen_vectors.py --msk $P/r119d_prod.msk --ebd $TMP/p.ebd --bit $P/r119d_prod.bit --n 160 --seed 20261124 --tag r119d_prod --avoid-essential --outdir $L
python3 selfupset_ebd.py --build $T --n 3000 --seed 20261124 --out $L/selfupset_targets_r119d_test.out
python3 gen_replay.py 2 --retarget replay_events_S2.tcl --msk $T/r119d_test.msk --ebd $TMP/t.ebd --bit $T/r119d_test.bit --seed 20261123 --out $L/replay_events_S2_pne_r119d_test.tcl
python3 gen_replay.py 2 --audit $L/replay_events_S2_pne_r119d_test.tcl --msk $T/r119d_test.msk --ebd $TMP/t.ebd --bit $T/r119d_test.bit > $L/replay_audit_r119d_test.txt 2>&1
python3 r117b_events.py --build $T --seed 7 --S 2 --out $L/capacity_events_r119d_test.tcl
python3 wd_targets.py --build $T --n 320 > $L/wd_candidates_r119d_test.txt 2> $L/wd_candidates_r119d_test.err
rm -rf $TMP
cd $L && sha256sum * > SHA256SUMS && ls -la
