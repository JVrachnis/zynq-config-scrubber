#!/bin/bash
# Unit bench of golden_parity_mem bank addressing (BANK.md). Usage: ./run.sh [SUBG]
cd "$(dirname "$0")"
R=../../rtl
FLAGS="--std=08 -fsynopsys -frelaxed --work=work --workdir=work"
mkdir -p work
set -e
ghdl -a $FLAGS $R/v1.8/log2_pkg.vhd $R/v1.8/icape_common.vhd $R/v1.8/scrubber_ip_pkg.vhd
ghdl -a $FLAGS $R/modules/mem_blocks/pchk_dualportmem.vhd $R/modules/golden_parity_mem/golden_parity_mem.vhd
ghdl -a $FLAGS gpm_bank_tb.vhd
ghdl -e $FLAGS gpm_bank_tb
set +e
ghdl -r $FLAGS gpm_bank_tb -gSUBG_G=${1:-2} > work/gpm_bank_tb.log 2>&1
rc=$?
grep -a "FAIL\|PAIR test\|GPM BANK" work/gpm_bank_tb.log | sed -E 's/^.*\((report|assertion) [a-z]+\): //' | head -40
exit $rc
