set_param general.maxThreads 2
open_checkpoint /home/jvra/Unipi/fpgaMaster-r120/builds/r120_prod_7ca2450+dirty/r120_prod_routed.dcp
set g scrubber_injection_i/scrubber_wrapper_0/inst/scrubber/golden_par_mem
puts "PINS: [lsort [get_pins $g/*addr*]]"
foreach p [lsort [get_pins $g/group_*_addr*]] {
  set n [get_nets -quiet -of $p]
  set d [get_pins -quiet -leaf -of $n -filter {DIRECTION==OUT}]
  puts "PIN $p net=$n drv=$d ([get_property -quiet REF_NAME [get_cells -quiet -of $d]])"
}
puts "REGS:"
foreach c [lsort [get_cells -hier -filter "NAME=~$g/* && IS_SEQUENTIAL && REF_NAME=~FD*"]] {
  set nm [string range $c [string length $g/] end]
  if {[string match *sel* $nm] || [string match *offset* $nm] || [string match *mem_write* $nm]} { puts "  REG $nm" }
}
puts "RAMB WE nets (bank 0..7 bottom sub0):"
foreach j {0 1 2 3 4 5 6 7} {
  set r [get_cells $g/subgroup_mems_g[0].bot_mems_g[0].row_mems_g[$j].col_mems/mem_array_reg]
  set we [get_pins $r/WEA[0]]
  set d [get_pins -leaf -of [get_nets -of $we] -filter {DIRECTION==OUT}]
  puts "  bank $j WEA0 <- $d"
}
puts "PROBE DONE"
