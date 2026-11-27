#!/bin/bash
# run_coverage.sh - line coverage of the RTL under the UNMODIFIED sim/core_tb
# (GHDL gcc backend + gcov). Works on a scratch copy; prints per-file line
# coverage and leaves the .gcov files in $D.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
D="${SCRATCH:-/tmp/claude-1000/rtl_audit/runs}/cov"
rm -rf "$D"; mkdir -p "$D/work" "$D/unisim"
cp -r "$REPO/rtl" "$D/rtl"; cp "$REPO/sim/core_tb/core_tb.vhd" "$REPO/sim/injector_tb/unisim_stub.vhd" "$D/"
cd "$D"; R=rtl
COV="-Wc,-fprofile-arcs -Wc,-ftest-coverage"
FLAGS="--std=08 -fsynopsys -frelaxed --work=work --workdir=work -Punisim"
ghdl -a --std=08 -fsynopsys --work=unisim --workdir=unisim unisim_stub.vhd
for f in $R/v1.8/log2_pkg.vhd $R/v1.8/icape_common.vhd $R/v1.8/scrubber_ip_pkg.vhd $R/v1.8/device_geometry_pkg.vhd \
    $R/modules/mem_blocks/dualportmem.vhd $R/modules/mem_blocks/pchk_dualportmem.vhd $R/modules/mem_blocks/fwft_fifo.vhd \
    $R/modules/icap_controller/icap_controller.vhd $R/modules/icap_arbiter/icap_arbiter.vhd \
    $R/modules/golden_parity_mem/golden_parity_mem.vhd $R/modules/calc_parity_mem/calc_parity_mem.vhd \
    $R/modules/parity_calculator/parity_calculator.vhd $R/modules/syndrome_handler/syndrome_handler.vhd \
    $R/modules/edc_algorithm/calc_mem_read_arbiter.vhd $R/modules/edc_algorithm/algorithm_icap_if.vhd \
    $R/modules/edc_algorithm/algorithm_state_machine.vhd $R/modules/edc_algorithm/edc_algorithm.vhd \
    $R/modules/fault_injection/fault_Injection.vhd $R/v1.8/scrubber_ip.vhd; do
  ghdl -a $FLAGS $COV $f 2>/dev/null
done
ghdl -a $FLAGS core_tb.vhd 2>/dev/null
ghdl -e $FLAGS -Wl,-lgcov -Wl,--coverage core_tb 2>/dev/null
ghdl -r $FLAGS core_tb --stop-time=${STOP:-60ms} 2>&1 | grep -aE "ALL CHECKS PASSED|failure" | head -3
for g in work/*.gcda; do
  gcov -o work "$g" 2>/dev/null | grep -A1 "^File '.*rtl/" | paste - - | sed -E "s/File '//; s/'\s+Lines executed:/ : /" || true
done | sort -u
