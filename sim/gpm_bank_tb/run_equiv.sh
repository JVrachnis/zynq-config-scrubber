#!/bin/bash
# Rev. 1.20c lockstep equivalence: reference golden_parity_mem (git REF, default 92b1c85 =
# Rev. 1.20b + bank fix) vs the working-tree RTL. Usage: ./run_equiv.sh [SUBG] [CYCLES] [SEED] [REF]
cd "$(dirname "$0")"
R=${RTL:-../../rtl}; REF=${4:-92b1c85}; W=work_eq; rm -rf $W; mkdir -p $W
FLAGS="--std=08 -fsynopsys -frelaxed --work=work --workdir=$W"
git show $REF:rtl/modules/mem_blocks/pchk_dualportmem.vhd | sed -e 's/pchk_dualportmem/pchk_dualportmem_ref/g' -e 's/pchk_mem_pkg/pchk_mem_pkg_ref/g' > $W/pchk_ref.vhd
git show $REF:rtl/modules/golden_parity_mem/golden_parity_mem.vhd | sed -e 's/golden_parity_mem/golden_parity_mem_ref/g' -e 's/pchk_dualportmem/pchk_dualportmem_ref/g' -e 's/pchk_mem_pkg/pchk_mem_pkg_ref/g' > $W/gpm_ref.vhd
set -e
ghdl -a $FLAGS $R/v1.8/log2_pkg.vhd $R/v1.8/icape_common.vhd $R/v1.8/scrubber_ip_pkg.vhd
ghdl -a $FLAGS $W/pchk_ref.vhd $W/gpm_ref.vhd
ghdl -a $FLAGS $R/modules/mem_blocks/pchk_dualportmem.vhd $R/modules/golden_parity_mem/golden_parity_mem.vhd
ghdl -a $FLAGS gpm_equiv_tb.vhd
ghdl -e $FLAGS gpm_equiv_tb
set +e
ghdl -r $FLAGS gpm_equiv_tb -gSUBG_G=${1:-2} -gCYCLES_G=${2:-400000} -gSEED_G=${3:-1} > $W/equiv_S${1:-2}.log 2>&1
rc=$?
grep -a "MISMATCH\|GPM EQUIV" $W/equiv_S${1:-2}.log | sed -E 's/^.*\((report|assertion) [a-z]+\): //' | head -14
exit $rc
