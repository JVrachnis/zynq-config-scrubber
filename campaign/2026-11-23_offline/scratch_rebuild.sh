#!/usr/bin/env bash
# *** PROPOSAL ONLY - NEVER EXECUTED (refused by the permission system on 2026-11-23). ***
# Needs approval from whoever owns the Vivado builds; dump_build.tcl = dump_checkpoint.tcl with DUMPDIR/DCP from env.
# scratch_rebuild.sh <prod|test>
# Re-creates the routed checkpoint of a night build WITHOUT touching the repo or the Vivado project:
#   - RTL from `git archive HEAD` and a COPY of vivado/scrubber2025, both under /tmp/offline_1123/repo
#   - same generic edits / XDC debug-strip as vivado/build_night.sh, applied to the copy only
#   - the result is accepted only if the bitstream body is byte-identical to bitstream/night_<name>.bit
# Then dumps nets/pips/cells and writes .ll/.ebd/.msk to /tmp/offline_1123/<name>/.
set -u
name=$1
SRC=/home/jvra/Unipi/fpgaMaster; R=/tmp/offline_1123/repo; VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
OUT=/tmp/offline_1123/$name; mkdir -p $OUT
WR=$R/rtl/v1.8/scrubber_wrapper.vhd
RUN=$R/vivado/scrubber2025/scrubber2025.runs/impl_1
case $name in
  prod) sed -i 's/\t\tTEST_MODE_G\t\t: boolean\t:= true/\t\tTEST_MODE_G\t\t: boolean\t:= false/' $WR ;;
  test) sed -i 's/\t\tTEST_MODE_G\t\t: boolean\t:= false/\t\tTEST_MODE_G\t\t: boolean\t:= true/' $WR ;;
esac
grep -n 'TEST_MODE_G.*boolean' $WR
sed "s#/home/jvra/Unipi/fpgaMaster/vivado/scrubber2025#$R/vivado/scrubber2025#" $SRC/vivado/rebuild_force.tcl > $OUT/rebuild.tcl
( cd $R/vivado && $VIV/vivado -mode batch -source $OUT/rebuild.tcl -nojournal -log $OUT/build.log > /dev/null 2>&1 )
if ! grep -q "write_bitstream Complete" $OUT/build.log $RUN/runme.log 2>/dev/null; then echo "$name: BUILD FAILED"; exit 1; fi
if cmp -s <(tail -c 2083000 $RUN/scrubber_injection_wrapper.bit) <(tail -c 2083000 $SRC/bitstream/night_$name.bit); then
  echo "$name: bitstream body IDENTICAL to night_$name.bit"
else echo "$name: bitstream DIFFERS from night_$name.bit - checkpoint NOT valid for the night build"; fi
cp $RUN/scrubber_injection_wrapper_routed.dcp /tmp/offline_1123/${name}_routed.dcp
( cd $OUT && DUMPDIR=$OUT DCP=/tmp/offline_1123/${name}_routed.dcp $VIV/vivado -mode batch -source $SRC/campaign/2026-11-23_offline/dump_build.tcl -nojournal -log $OUT/dump.log > /dev/null 2>&1 )
ls -la $OUT; echo "SCRATCH $name DONE $(date +%H:%M)"
