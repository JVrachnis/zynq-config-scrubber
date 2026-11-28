#!/bin/bash
# Build the GHDL unisim library needed by run_netlist.sh (Rev. 1.20c).
#   ./build_unisim.sh [outdir]   (default: ./unisim_lib, git-ignored via *.cf / *.o)
set -e
cd "$(dirname "$0")"
OUT=$(readlink -f "${1:-unisim_lib}"); mkdir -p "$OUT"
V=${VIVADO_ROOT:-/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado}
U=$V/data/vhdl/src/unisims
F="--std=08 -fsynopsys -frelaxed --work=unisim --workdir=$OUT"
ghdl -a $F $U/unisim_VPKG.vhd $U/unisim_VCOMP.vhd
for p in RAMB18E1 RAMB36E1 FDRE FDSE FDCE FDPE LUT1 LUT2 LUT3 LUT4 LUT5 LUT6 LUT6_2 MUXF7 MUXF8 CARRY4 SRL16E VCC GND; do
  [ -f $U/primitive/$p.vhd ] && ghdl -a $F $U/primitive/$p.vhd
done
echo "unisim library in $OUT"
