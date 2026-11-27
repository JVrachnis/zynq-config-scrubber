#!/bin/bash
cd "$(dirname "$0")"
R=../../rtl
FLAGS="--std=08 -fsynopsys -frelaxed --work=work --workdir=work -P../injector_tb/unisim"
mkdir -p work ../injector_tb/unisim
set -e
ghdl -a --std=08 -fsynopsys --work=unisim --workdir=../injector_tb/unisim ../injector_tb/unisim_stub.vhd
ghdl -a $FLAGS $R/v1.8/log2_pkg.vhd $R/v1.8/icape_common.vhd $R/v1.8/scrubber_ip_pkg.vhd $R/v1.8/device_geometry_pkg.vhd
ghdl -a $FLAGS $R/modules/mem_blocks/dualportmem.vhd $R/modules/mem_blocks/pchk_dualportmem.vhd $R/modules/mem_blocks/fwft_fifo.vhd
ghdl -a $FLAGS $R/modules/icap_controller/icap_controller.vhd
ghdl -a $FLAGS $R/modules/icap_arbiter/icap_arbiter.vhd 2>/dev/null || ghdl -a $FLAGS $R/history/v1.1/icap_arbiter/icap_arbiter.vhd
ghdl -a $FLAGS $R/modules/golden_parity_mem/golden_parity_mem.vhd
ghdl -a $FLAGS $R/modules/calc_parity_mem/calc_parity_mem.vhd
ghdl -a $FLAGS $R/modules/parity_calculator/parity_calculator.vhd
ghdl -a $FLAGS $R/modules/syndrome_handler/syndrome_handler.vhd
ghdl -a $FLAGS $R/modules/edc_algorithm/calc_mem_read_arbiter.vhd
ghdl -a $FLAGS $R/modules/edc_algorithm/algorithm_icap_if.vhd
ghdl -a $FLAGS $R/modules/edc_algorithm/algorithm_state_machine.vhd
ghdl -a $FLAGS $R/modules/edc_algorithm/edc_algorithm.vhd
ghdl -a $FLAGS $R/modules/fault_injection/fault_Injection.vhd
ghdl -a $FLAGS $R/modules/canary/scrubber_canary.vhd   # Rev. 1.19
ghdl -a $FLAGS $R/v1.8/scrubber_ip.vhd
ghdl -a $FLAGS core_tb.vhd
ghdl -e $FLAGS core_tb
# GEN: optional top-level generic override, e.g. GEN=-gHIT_STORM_G=0
# Rev. 1.19: the default time limit is a cap only (the bench stops its clock when done);
# 400 ms covers sections 1..13 plus the canary section 14 (GEN="-gSECTION_G=14 -gCAN_SUB_G=n"
# runs one canary check, -gCAN_DEFEAT_G=m removes one canary mechanism: see CANARY_NOTES.md)
# Rev. 1.17: full log kept in work/core_tb.log; the exit status is the simulator's
# (non-zero on any failed check). The scan-range lines come first: the second
# one is the PRODUCTION end address (0x401BA9) as resolved by scrubber_ip.
set +e
ghdl -r $FLAGS core_tb $GEN --stop-time=${STOP:-400ms} > work/core_tb.log 2>&1
rc=$?
grep -a "IPDBG scan range" work/core_tb.log | sed -E 's/^.*\(report note\): //' | sort -u
grep -avE "metavalue|NUMERIC|assertion warning|std_logic_arith" work/core_tb.log | tail -${TAIL:-40}
exit $rc
