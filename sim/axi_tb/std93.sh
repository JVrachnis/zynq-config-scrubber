#!/bin/bash
# Rev. 1.19b - VHDL-93 analysis (ghdl --std=93 -fsynopsys -fexplicit, as
# Vivado reads these files) of every RTL file the canary touches, for this
# tree and for Rev. 1.18 (git a1442b7): errors per file, so that inherited
# errors are told apart from new ones. Usage: ./std93.sh [REF]
HERE="$(cd "$(dirname "$0")" && pwd)"; cd "$HERE/../.."
REF=${1:-a1442b7}
FILES="v1.8/log2_pkg.vhd v1.8/icape_common.vhd v1.8/scrubber_ip_pkg.vhd v1.8/device_geometry_pkg.vhd
 modules/mem_blocks/dualportmem.vhd modules/mem_blocks/pchk_dualportmem.vhd modules/mem_blocks/fwft_fifo.vhd
 modules/icap_controller/icap_controller.vhd modules/icap_arbiter/icap_arbiter.vhd
 modules/golden_parity_mem/golden_parity_mem.vhd modules/calc_parity_mem/calc_parity_mem.vhd
 modules/parity_calculator/parity_calculator.vhd modules/syndrome_handler/syndrome_handler.vhd
 modules/edc_algorithm/calc_mem_read_arbiter.vhd modules/edc_algorithm/algorithm_icap_if.vhd
 modules/edc_algorithm/algorithm_state_machine.vhd modules/edc_algorithm/edc_algorithm.vhd
 modules/fault_injection/fault_Injection.vhd modules/canary/scrubber_canary.vhd
 modules/fault_injection/fault_Injection_axi_interface.vhd v1.8/scrubber_ip.vhd v1.8/scrubber_wrapper.vhd"
for side in new old; do
  D=$(mktemp -d); S=$(mktemp -d)
  ghdl -a --std=93 -fsynopsys --work=unisim --workdir=$D sim/injector_tb/unisim_stub.vhd >/dev/null 2>&1
  for f in $FILES; do
    if [ $side = new ]; then src=rtl/$f; else
      mkdir -p $S/$(dirname $f); git show $REF:rtl/$f > $S/$f 2>/dev/null || { echo "$side $f: (absent)"; continue; }; src=$S/$f; fi
    n=$(ghdl -a --std=93 -fsynopsys -fexplicit --workdir=$D -P$D $src 2>&1 | grep -c ':error:')
    [ "$n" != 0 ] && echo "$side $f: $n error line(s)"; [ "$n" != 0 ] && ghdl -a --std=93 -fsynopsys -fexplicit --workdir=$D -P$D $src 2>&1 | grep ':error:' | head -${SHOW:-4} | sed 's/^/    /'
  done
  echo "$side: done"
  rm -rf $D $S
done
