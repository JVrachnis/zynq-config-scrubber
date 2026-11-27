#!/bin/bash
cd /tmp/injsim
R=/home/jvra/Unipi/fpgaMaster/rtl
FLAGS="--std=08 -fsynopsys -frelaxed --work=work --workdir=/tmp/injsim/work -P/tmp/injsim/unisim"
mkdir -p /tmp/injsim/work
set -e
echo "== analyze packages =="
ghdl -a $FLAGS $R/v1.8/log2_pkg.vhd
ghdl -a $FLAGS $R/v1.8/icape_common.vhd
ghdl -a $FLAGS $R/v1.8/scrubber_ip_pkg.vhd
echo "== analyze DUTs =="
ghdl -a $FLAGS $R/modules/icap_controller/icap_controller.vhd
ghdl -a $FLAGS $R/modules/fault_injection/fault_Injection.vhd
echo "== analyze TB =="
ghdl -a $FLAGS /tmp/injsim/injsim_tb.vhd
echo "== elaborate =="
ghdl -e $FLAGS injsim_tb
echo "== run =="
ghdl -r $FLAGS injsim_tb --stop-time=35us 2>&1 | grep -E "WRB pos|SIM COMPLETE|error|assert" | head -260
