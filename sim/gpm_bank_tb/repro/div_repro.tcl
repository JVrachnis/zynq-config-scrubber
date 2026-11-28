# div_repro.tcl - synthesise div_repro.vhd for each VARIANT; report the elaborated quotient
# nets, the synthesised flip-flops, and write a funcsim netlist per variant for the
# exhaustive GHDL check (div_repro_check.sh).
#   vivado -mode batch -source div_repro.tcl -tclargs <dir of div_repro.vhd>
set_param general.maxThreads 2
set D [lindex $argv 0]
foreach v {0 1 2 3 4 5 6 7 8 9 10 11} {
  read_vhdl $D/div_repro.vhd
  synth_design -rtl -top div_repro -part xc7z010clg400-1 -mode out_of_context -generic VARIANT=$v
  puts "DIVREPRO V$v rtl nets: [lsort -dictionary [get_nets -quiet -hier -regexp {.*q1[15]0.*|.*r(4|15)0.*}]]"
  close_design
  read_vhdl $D/div_repro.vhd
  synth_design -top div_repro -part xc7z010clg400-1 -mode out_of_context -generic VARIANT=$v
  set regs [lsort -dictionary [get_cells -quiet -hier -filter {REF_NAME=~FD*}]]
  puts "DIVREPRO V$v synth: [llength $regs] FFs: $regs"
  write_vhdl -force -mode funcsim $D/div_repro_V${v}_nl.vhd
  close_design
}
puts "DIVREPRO DONE"
