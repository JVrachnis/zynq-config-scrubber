# gpm_iso.tcl - out-of-context synthesis of golden_parity_mem alone (BANK.md).
#   cd <scratch>; nice -n 19 vivado -mode batch -source <this> -tclargs <rtl dir> [S]
# Prints the RAMB18 count and select widths, and writes netlist_S<S>.vhd (funcsim)
# for run_netlist.sh. With the pre-1.20b RTL: 32 RAMB18 (S2) / 64 (S4) and a 3-bit
# col_mem_wr_sel; with the table fix: 48 / 96 and 4 bits.
set_param general.maxThreads 2
set R [lindex $argv 0]
set S [expr {[llength $argv] > 1 ? [lindex $argv 1] : 2}]
read_vhdl $R/v1.8/log2_pkg.vhd
read_vhdl -vhdl2008 $R/modules/mem_blocks/pchk_dualportmem.vhd
read_vhdl $R/modules/golden_parity_mem/golden_parity_mem.vhd
# elaborated view first: the width of the quotient net is where the bug shows
synth_design -rtl -top golden_parity_mem -part xc7z010clg400-1 -mode out_of_context -generic subgroups_per_group=$S
puts "GPMISO rtl: mems=[llength [get_cells -hier *col_mems]] quotient_nets=[lsort -dictionary [get_nets -quiet col_mem_wr_sel0*]]"
close_design
synth_design -top golden_parity_mem -part xc7z010clg400-1 -mode out_of_context -generic subgroups_per_group=$S -shreg_min_size 999
puts "GPMISO S$S RAMB18=[llength [get_cells -hier -filter {REF_NAME==RAMB18E1}]] LUTcells=[llength [get_cells -hier -filter {REF_NAME=~LUT*}]] FF=[llength [get_cells -hier -filter {REF_NAME=~FD*}]] wrsel_bits=[llength [get_cells -quiet col_mem_wr_sel_reg*]]"
write_vhdl -force -mode funcsim netlist_S$S.vhd
