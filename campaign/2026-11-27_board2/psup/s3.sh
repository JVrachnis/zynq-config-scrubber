#!/bin/bash
# s3.sh <part> <tag> [args]   one PS-supervisor bring-up step + JTAG readback attach (PS in hold) + rb_compare
#   parts: boot DRY IDLE | fatal FAR WORD BIT | corr      UART logger must already run (uart.log)
export HLOCK_OWNER=claude-board2
D=/home/jvra/Unipi/fpgaMaster-int/campaign/2026-11-27_board2/psup; ROOT=/home/jvra/Unipi/fpgaMaster-int
A=/home/jvra/Unipi/thesis-extras/board-prep/A_ps_supervisor
export HOUT=$D RBE_PLANT=plain; BIT=$ROOT/bitstream/r119d_test.bit; MSK=$(ls $ROOT/builds/r119d_test_*/r119d_test.msk | tail -1)
export R119_CANARY="0x401B01 48 15"
part=$1; tag=$2; shift 2
cd $D
HBIT=$BIT TMO=${TMO:-900} $ROOT/vivado/hrun.sh ${tag} xsdb $D/bring.tcl $part $A/r119d_test.pcap.bin $A/sup.elf "$@"; echo "$tag rc=$?"
grep -aq "HOLD for rb: ok=1" $D/$tag.log || { echo "$tag: PS not in hold - no readback"; exit 3; }
unset R119_CANARY
$ROOT/vivado/rb_cycle.sh ${tag}_rb - release; echo "rb_cycle rc=$?"
( cd $ROOT/vivado && python3 rb_compare.py $D/${tag}_rb.bin --bit $BIT --msk $MSK --expect-clean --list 40 ) > $D/${tag}_rb_compare.txt 2>&1
rc=$?; echo "rb_compare rc=$rc" >> $D/${tag}_rb_compare.txt; tail -3 $D/${tag}_rb_compare.txt; echo "${tag}_DONE rc=$rc"
