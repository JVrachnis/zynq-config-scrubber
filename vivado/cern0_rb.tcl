connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
board_up
after 3000
proc freeze_held {} { ctrl 0xC1; if {![wait_free 500]} { return 0 }; ctrl 0x8C1; after 20; return 1 }
set ups {{0x400988 50 0x4} {0x400989 50 0x2} {0x40099A 92 0x08000000} {0x40099B 92 0x08000000}}
# baseline
array set base {}
foreach u $ups { set F [lindex $u 0]; freeze; set base($F) [readframe $F 0x881]; thaw; after 50 }
puts "baseline read. planting under HOLD..."
drain; ctrl 0x41; after 40
foreach u $ups { freeze_held; inject 0x8C1 [lindex $u 0] [lindex $u 1] [lindex $u 2]; ctrl 0x41; after 40 }
puts "--- planted (still held): diff vs baseline"
foreach u $ups { set F [lindex $u 0]; ctrl 0xC1; wait_free 500; ctrl 0x8C1; set r [readframe $F 0x8C1]; ctrl 0x41; after 40
  puts [format "  %-9s %s" $F [framediff $base($F) $r]] }
drain; ctrl 0x1
puts "--- released; captures over 4 s:"
set t0 [clock milliseconds]; set caps {}
while {[clock milliseconds]-$t0 < 4000} { if {[capf]&2} { lappend caps [format "%d:%06X" [expr {[clock milliseconds]-$t0}] [capfar]]; cc }; after 8 }
puts "  $caps"
puts "  [livestr [live]]"
puts "--- after 4 s: diff vs baseline"
foreach u $ups { set F [lindex $u 0]; freeze; set r [readframe $F 0x881]; thaw; after 50
  puts [format "  %-9s %s" $F [framediff $base($F) $r]] }
# let the skip expire and look again
set t1 [clock milliseconds]; while {[clock milliseconds]-$t1 < 7000} { if {!(([live]>>3)&1)} break; after 50 }
after 500
puts "--- after skip expiry: diff vs baseline"
foreach u $ups { set F [lindex $u 0]; freeze; set r [readframe $F 0x881]; thaw; after 50
  puts [format "  %-9s %s" $F [framediff $base($F) $r]] }
puts "[livestr [live]]"
