#!/usr/bin/env bash
# sem_drive.sh <tag> <semlist.tcl> <vec|events> <FIRST> <LAST> [block=25]   (env HBIT = SEM bitstream; NOT RUN YET)
# Blocks of <block> rows: sem_campaign.tcl runs until the block ends or a row needs adjudication (UNC / MISSED /
# HUNG / NOTPLANTED / VOID); then sem_rb.sh clean (with that row's bits as PLANTED), reprogram, continue after it.
# After every block: sem_rb.sh clean. A DIRTY block readback is bisected: its rows are re-run one per readback
# (sem_rb.sh event) so every residue is attributed to a row (block rows may share frames: sem_lists.py reports it).
set -u
H=$(cd "$(dirname "$0")/.." && pwd); VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
tag=$1; lf=$2; form=$3; first=$4; last=$5; blk=${6:-25}
: "${HBIT:?}"; export HBIT
export HOUT=${HOUT:-$H/campaign/$(date +%F)_$tag}; mkdir -p $HOUT
L=$HOUT/drive_$tag.log; prog=1; i=$first
if [ -n "${HLOCK_OWNER:-}" ] && [ "$(cat /tmp/board.lock 2>/dev/null)" = "$HLOCK_OWNER" ]; then :   # lock held by the caller
else
  [ -e /tmp/board.lock ] && { echo "board locked by $(cat /tmp/board.lock)"; exit 1; }
  export HLOCK_OWNER=sem_$tag; echo $HLOCK_OWNER > /tmp/board.lock
  trap 'rm -f /tmp/board.lock' EXIT
fi
echo "# sem_drive $* $(date '+%F %T') bit_sha=$(sha256sum $HBIT | cut -c1-16) load=$(cut -d' ' -f1-3 /proc/loadavg)" >> $L
while [ $i -le $last ]; do
  end=$(( i + blk - 1 )); [ $end -gt $last ] && end=$last
  out=$HOUT/c_${tag}_${i}.log
  pkill -x xsdb; timeout 3600 $VIV/xsdb $H/harness/sem_campaign.tcl $lf $form $i $end $tag $prog >> $out 2>&1; prog=0
  grep -a '^SEMROW' $out >> $HOUT/rows_$tag.csv
  stop=$(grep -a '^STOP_FOR_RB' $out | awk '{print $2}')
  if [ -n "$stop" ]; then
    exp=$(grep -a '^EXPECT_ROW' $out | tail -1 | cut -d' ' -f3-)
    PLANTED="$exp" $H/harness/sem_rb.sh rb_${tag}_row$stop - clean >> $L 2>&1
    echo "row $stop adjudicated rc=$? ($(grep -a '^ADJ' $HOUT/rb_${tag}_row$stop.log | tail -1))" >> $L
    prog=1; i=$(( stop + 1 )); continue        # reprogram: SEM state after UNC/HUNG is not relied on
  fi
  $H/harness/sem_rb.sh rb_${tag}_blk$i - clean >> $L 2>&1; rc=$?
  echo "block $i-$end readback rc=$rc" >> $L
  prog=1                                       # F0: SEM does not survive the JTAG readback -> re-program
  if [ $rc -eq 1 ]; then
    echo "block $i-$end DIRTY: bisect row by row" >> $L
    for r in $(seq $i $end); do
      bits=$(python3 - "$lf" "$form" "$r" <<'EOF'
import re, sys
txt = open(sys.argv[1]).read(); r = int(sys.argv[3])
key = "VEC" if sys.argv[2] == "vec" else "EVENTS"
body = re.search(r"set %s \{\n(.*?)\n\}" % key, txt, re.S).group(1).splitlines()
line = body[r - 1]
if key == "VEC": t = line.strip().strip("{}").split(); print(t[0], t[1], t[2])
else: print(" ".join(" ".join(x) for x in re.findall(r"\{(0x[0-9A-Fa-f]+) (\d+) (0x[0-9A-Fa-f]+)\}", line)))
EOF
)
      $H/harness/sem_rb.sh rb_${tag}_bis$r "$HBIT" event $bits >> $L 2>&1; echo "bisect row $r rc=$?" >> $L
    done
    prog=1
  fi
  i=$(( end + 1 ))
done
echo "# done $(date '+%F %T')" >> $L
