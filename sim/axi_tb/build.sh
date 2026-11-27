#!/bin/bash
# sim/axi_tb/build.sh (Rev. 1.19b): canary AXI wiring bench, see canary_axi_tb.vhd.
# The Rev. 1.18 slave (git a1442b7) is the reference, compiled into library r118.
set -e
cd "$(dirname "$0")"
R=../../rtl
REF=${REF:-a1442b7}
mkdir -p work r118 old
FLAGS="--std=08 -fsynopsys -frelaxed --workdir=work -Pr118 -P../injector_tb/unisim"
mkdir -p ../injector_tb/unisim
ghdl -a --std=08 -fsynopsys --work=unisim --workdir=../injector_tb/unisim ../injector_tb/unisim_stub.vhd
for f in v1.8/log2_pkg.vhd v1.8/icape_common.vhd v1.8/device_geometry_pkg.vhd \
         modules/fault_injection/fault_Injection.vhd modules/fault_injection/fault_Injection_axi_interface.vhd; do
  mkdir -p old/$(dirname $f); git show $REF:rtl/$f > old/$f
  ghdl -a --std=08 -fsynopsys -frelaxed --work=r118 --workdir=r118 -P../injector_tb/unisim old/$f
done
ghdl -a $FLAGS --work=work $R/v1.8/log2_pkg.vhd $R/v1.8/icape_common.vhd $R/v1.8/device_geometry_pkg.vhd
ghdl -a $FLAGS --work=work $R/modules/fault_injection/fault_Injection.vhd $R/modules/canary/scrubber_canary.vhd
ghdl -a $FLAGS --work=work $R/modules/fault_injection/fault_Injection_axi_interface.vhd
ghdl -a $FLAGS --work=work canary_axi_tb.vhd
ghdl -e $FLAGS --work=work canary_axi_tb
set +e
ghdl -r $FLAGS --work=work canary_axi_tb --stop-time=${STOP:-100ms} > work/canary_axi_tb.log 2>&1
rc=$?
grep -avE "metavalue|NUMERIC|assertion warning|std_logic_arith" work/canary_axi_tb.log | grep -aE "FAIL|done|SUMMARY|PASSED|pre-emptions|error" | head -60
exit $rc
