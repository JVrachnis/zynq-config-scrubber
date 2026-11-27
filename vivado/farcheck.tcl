# What FAR does the scrubber actually report for an injection in each half?
# The "+2" capture offset was calibrated on bottom-half frames; check it holds
# for FAR bit22 = 1 before treating a non-match as "the injection did not land".
connect
targets -set -filter {name =~ "ARM*#0"}
source /home/jvra/Unipi/fpgaMaster/vivado/scrubber2025/scrubber2025.gen/sources_1/bd/scrubber_injection/ip/scrubber_injection_processing_system7_0_0/ps7_init.tcl
fpga /home/jvra/Unipi/fpgaMaster/bitstream/scrubber_injection_wrapper.bit
ps7_init; ps7_post_config
mwr -force 0xF8007000 0x4600E07F
mwr -force 0x43C0000C 0x1; after 4; mwr -force 0x43C0000C 0x7; after 60; mwr -force 0x43C0000C 0x1
after 1500
proc stat {} { return [mrd -force -value 0x43C00010] }
proc free {} { return [expr {([stat]>>4)&1}] }
proc cc {} { mwr -force 0x43C0000C 0x11; after 3; mwr -force 0x43C0000C 0x1 }
proc drain {} { for {set i 0} {$i<40} {incr i} { if {[mrd -force -value 0x43C00014]&2} { cc } else { break } } }
proc wf {ms} { set t [clock milliseconds]
  while {[clock milliseconds]-$t < $ms} { if {[free]} { return 1 }; after 5 }; return 0 }
proc freeze {} { mwr -force 0x43C0000C 0x81; wf 500; mwr -force 0x43C0000C 0x881; after 30 }
proc thaw {} { mwr -force 0x43C0000C 0x1; after 120 }
proc inject {far word mask} {
  mwr -force 0x43C00000 $far; mwr -force 0x43C00004 $word; mwr -force 0x43C00008 $mask
  mwr -force 0x43C0000C 0x881; after 4
  mwr -force 0x43C0000C 0x887; after 60
  mwr -force 0x43C0000C 0x881; after 40 }
# collect EVERY captured FAR for 2 s, do not filter
proc collect {ms} { set t [clock milliseconds]; set L {}
  while {[clock milliseconds]-$t < $ms} {
    if {[mrd -force -value 0x43C00014]&2} {
      lappend L [format 0x%06X [expr {[mrd -force -value 0x43C00018]&0xFFFFFF}]]; cc }
    after 10 }
  return $L }

puts "=== background captures with no injection (2 s) ==="
drain
puts "  [collect 2000]"

foreach v {{0x001603 32 0x40000000} {0x400398 87 0x00008080}
           {0x40110C 30 0x00000400} {0x40109C 55 0x00200000}} {
  set F [lindex $v 0]; set W [lindex $v 1]; set M [lindex $v 2]
  drain
  puts ""
  puts "=== inject FAR=$F word=$W mask=$M (expected capture [format 0x%06X [expr {$F+2}]]) ==="
  freeze; inject $F $W $M; thaw
  puts "  captured: [collect 2500]"
  drain
  freeze; inject $F $W $M; thaw; after 300; drain
}
