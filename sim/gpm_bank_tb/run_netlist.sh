#!/bin/bash
# Gate-level run of gpm_bank_tb against a Vivado funcsim netlist of golden_parity_mem
# (OOC synth, S2). This is the only bench that sees the Vivado divider-width bug:
# the RTL itself simulates correctly. See BANK.md.
#   ./run_netlist.sh <netlist.vhd> <unisim_workdir>
# netlist: write_vhdl -mode funcsim after synth_design -top golden_parity_mem
#          -generic subgroups_per_group=2 (gpm_iso.tcl)
# unisim : GHDL-compiled Vivado unisim sources (unisim_VPKG, unisim_VCOMP and the
#          primitives RAMB18E1 FD* LUT1-6 MUXF7/8 CARRY4 VCC GND) in library unisim
set -u
cd "$(dirname "$0")"
NL=$(readlink -f "$1"); US=$(readlink -f "$2")
R=../../rtl
W=work_nl; mkdir -p $W
FLAGS="--std=08 -fsynopsys -frelaxed --work=work --workdir=$W -P$US"
# the netlist entity has no generics and no port defaults: drop the generic map,
# tie the simulation-only hook ports to zero
sed -e '/generic map (cols_per_row/,/frames_per_mem => frames_per_mem_c)/d' \
    -e 's/word_rd_valid => rd_valid, word_rd_data => rd_data, word_rd_perr => rd_perr);/word_rd_valid => rd_valid, word_rd_data => rd_data, word_rd_perr => rd_perr,\n      sim_corrupt_pulse => '"'"'0'"'"', sim_corrupt_addr => (others => '"'"'0'"'"'), sim_corrupt_mask => (others => '"'"'0'"'"'));/' \
    gpm_bank_tb.vhd > $W/gpm_bank_tb_nl.vhd
set -e
ghdl -a $FLAGS $R/v1.8/log2_pkg.vhd $R/v1.8/icape_common.vhd $R/v1.8/scrubber_ip_pkg.vhd
ghdl -a $FLAGS "$NL"
ghdl -a $FLAGS $W/gpm_bank_tb_nl.vhd
ghdl -e $FLAGS gpm_bank_tb
set +e
ghdl -r $FLAGS gpm_bank_tb -gSUBG_G=${SUBG:-2} --ieee-asserts=disable > $W/gpm_bank_tb_nl.log 2>&1
rc=$?
grep -a "FAIL\|PAIR test\|GPM BANK" $W/gpm_bank_tb_nl.log | sed -E 's/^.*\((report|assertion) [a-z]+\): //' | head -${TAIL:-12}
grep -ac "FAIL sub" $W/gpm_bank_tb_nl.log | sed 's/^/failed slot checks: /'
exit $rc
