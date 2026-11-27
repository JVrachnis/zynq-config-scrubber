#!/usr/bin/env bash
# psup.sh <outdir> [build]   - PS-supervisor block loop (clone of pd_sup.sh conventions; run ONLY when the board is free).
# Uses the repo's hrun.sh / rb_cycle.sh / rb_compare.py exactly as fl.sh does (HOUT = <outdir>).
#   P0  uart logger in the background (UART -> <outdir>/uart.log)
#   P1  block 1: psup_trial.tcl ... boot   (the ONLY host programming of the session)
#   P2  every block that ends: JTAG readback ATTACH ("-") with the PS in hold -> <outdir>/PS_rb_b<k>_compare.txt
#   P3  next block: attach (no programming), resume at the last PST index
# env: N (140) WIN (6000) SEED (20261127) POLICY (0; 2 = dry run) PS_BUDGET (s, 2400) TTY (/dev/ttyUSB1)
set -u
OUT=$(cd "$1" && pwd); B=${2:-r119d_test}; HERE=$(cd "$(dirname "$0")" && pwd); A=$(cd "$HERE/.." && pwd)
ROOT=/home/jvra/Unipi/fpgaMaster-int; LIST=$OUT/selfupset_targets_$B.out
N=${N:-140}; WIN=${WIN:-6000}; SEED=${SEED:-20261127}; POL=${POLICY:-0}; TTY=${TTY:-/dev/ttyUSB1}
IMG=$A/$B.pcap.bin; ELF=$A/sup.elf
[ -f "$LIST" ] || { echo "need $LIST (copy lists/selfupset_targets_$B.out of the build's session)"; exit 1; }
[ -f "$IMG.crc" ] || python3 -I "$A/bit2pcap.py" "$ROOT/bitstream/$B.bit" "$IMG"
grep -q "bit_sha256=$(sha256sum $ROOT/bitstream/$B.bit | cut -d' ' -f1)" "$IMG.crc" || { echo "PCAP image is not from bitstream/$B.bit"; exit 1; }
# fl.sh conventions (campaign/2026-11-26_r119d/fl.sh), inlined so that logs land in $OUT and ROOT is the repo
export HOUT=$OUT RBE_PLANT=plain; BIT=$ROOT/bitstream/$B.bit; MSK=$(ls $ROOT/builds/${B}_*/$B.msk | tail -1)
run() { local name=$1; shift; HBIT=$BIT "$ROOT/vivado/hrun.sh" "$name" xsdb "$@"; }
rb()  { "$ROOT/vivado/rb_cycle.sh" "$1" - release
        (cd "$ROOT/vivado" && python3 rb_compare.py "$OUT/$1.bin" --bit "$BIT" --msk "$MSK" --expect-clean --list 40) > "$OUT/${1}_compare.txt" 2>&1
        local rc=$?; echo "rb_compare rc=$rc" >> "$OUT/${1}_compare.txt"; return $rc; }
python3 -I "$HERE/uart_log.py" "$TTY" "$OUT/uart.log" & ULOG=$!; trap 'kill $ULOG 2>/dev/null' EXIT
DEADLINE=$(( $(date +%s) + ${PS_BUDGET:-2400} )); mode=boot
last_idx() { cat $OUT/PS_sup_b*.log 2>/dev/null | grep -a "^PST,[0-9]" | cut -d, -f2 | sort -n | tail -1; }
echo "PS start $(date '+%F %T') $(uptime)"
while :; do
  n=$(last_idx); n=${n:-0}
  [ "$n" -ge "$N" ] && break; [ "$(date +%s)" -ge "$DEADLINE" ] && { echo "budget reached at $n"; break; }
  [ -e $OUT/STOP ] && break
  k=$(( $(ls $OUT/PS_sup_b*.log 2>/dev/null | wc -l) + 1 )); name=$(printf "PS_sup_b%03d" $k)
  R119_CANARY="${R119_CANARY:-}" TMO=4000 run $name "$HERE/psup_trial.tcl" $N "$LIST" $WIN $SEED $n $mode "$IMG" "$ELF" $POL
  echo "$name rc=$? ($(grep -a '^BLOCK' $OUT/$name.log | tail -1)) load $(cut -d' ' -f1 /proc/loadavg)"
  mode=attach
  stop=$(grep -a "^BLOCK" $OUT/$name.log | tail -1 | sed 's/.*stop=//')
  case "$stop" in PS_NOT_RUNNING|PS_HUNG) echo "PS not running - stop (host recovery would void the claim)"; break ;; esac
  # board2 fix: never take a JTAG readback with the PS armed (the freeze stops the heartbeat -> PS reloads the PL
  # under the readback; seen 12:06: two HB alarms, first PCAP try rc=6, rb_compare rc=2)
  grep -aq "HOLD for the readback: hold_ack=1" $OUT/$name.log || { echo "$name: PS not in hold - no readback, stop"; break; }
  rbn=$(printf "PS_rb_b%03d" $k); rb $rbn > /dev/null 2>&1; rc=$?
  echo "$rbn after $stop: rc=$rc $(grep -a 'under .msk\|differing' $OUT/${rbn}_compare.txt | tail -1)"
  [ $rc -eq 0 ] && rm -f $OUT/$rbn.bin $OUT/$rbn.rbd
  n2=$(last_idx); [ "${n2:-0}" -le "$n" ] && { echo "no progress at $n"; break; }
done
python3 -I "$HERE/uart_log.py" --summary "$OUT/uart.log"
echo "PS done $(date '+%F %T'): $(last_idx) of $N"
