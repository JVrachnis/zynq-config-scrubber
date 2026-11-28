set_param general.maxThreads 2
open_checkpoint /home/jvra/Unipi/fpgaMaster-r120/builds/r120_prod_7ca2450+dirty/r120_prod_routed.dcp
set s scrubber_injection_i/scrubber_wrapper_0/inst/scrubber
set g $s/golden_par_mem
proc drv {pin} {
  set n [get_nets -quiet -of [get_pins $pin]]
  set d [get_pins -quiet -leaf -of $n -filter {DIRECTION==OUT}]
  return $d
}
proc back {pin depth} {
  if {$depth > 6} return
  set d [drv $pin]
  if {$d eq ""} { puts "[string repeat {  } $depth]$pin <- (none)"; return }
  set c [get_cells -of $d]; set r [get_property REF_NAME $c]
  puts "[string repeat {  } $depth]$pin <- $d ($r)"
  if {[string match FD* $r]} { back $c/D [expr {$depth+1}] }
}
foreach p [lsort -dictionary [get_pins $g/pmem_group_*_addr*]] { back $p 0 }
puts "WRSEL D-cones:"
foreach b {0 1 2} {
  set c [get_cells $g/col_mem_wr_sel_reg[$b]]
  set lut [get_cells -of [drv $c/D]]
  puts "col_mem_wr_sel[$b] D <- $lut [get_property REF_NAME $lut] INIT=[get_property -quiet INIT $lut]"
  foreach ip [get_pins -of $lut -filter {DIRECTION==IN}] { puts "    $ip <- [drv $ip]" }
}
puts "PROBE2 DONE"
