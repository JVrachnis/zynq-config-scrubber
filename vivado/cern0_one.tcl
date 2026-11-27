# plant CERN_0 under HOLD (no readbacks), wait for the ILA to be armed, release, judge
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
select_arm
ctrl 0x1; after 500
proc freeze_held {} { ctrl 0xC1; if {![wait_free 500]} { return 0 }; ctrl 0x8C1; after 20; return 1 }
set ups {{0x400988 50 0x4} {0x400989 50 0x2} {0x40099A 92 0x08000000} {0x40099B 92 0x08000000}}
drain; ctrl 0x41; after 40
foreach u $ups { freeze_held; inject 0x8C1 [lindex $u 0] [lindex $u 1] [lindex $u 2]; ctrl 0x41; after 40 }
for {set i 0} {$i < 600} {incr i} { if {[file exists /tmp/ila_armed]} break; after 100 }
file delete /tmp/ila_armed
drain; ctrl 0x1
set t0 [clock milliseconds]; array set last {}; foreach u $ups { set last([lindex $u 0]) -1 }; set skipped 0
while {[clock milliseconds]-$t0 < 6000} {
  if {[capf]&2} { set c [capfar]; foreach u $ups { if {$c == [lindex $u 0]+2} { set last([lindex $u 0]) [expr {[clock milliseconds]-$t0}] } }; cc }
  if {([live]>>3)&1} { set skipped 1 }
  after 10 }
set dirty {}; foreach u $ups { if {$last([lindex $u 0]) > 3500} { lappend dirty [format %06X [lindex $u 0]] } }
set out "dirty=$dirty skipped=$skipped"
set fh [open /tmp/rmw_result w]; puts $fh $out; close $fh
puts "RESULT $out"
foreach u $ups { if {$last([lindex $u 0]) > 3500 || $skipped} { inject 0x1 [lindex $u 0] [lindex $u 1] [lindex $u 2]; after 150 } }
set t1 [clock milliseconds]; while {[clock milliseconds]-$t1 < 7000} { if {!(([live]>>3)&1)} break; after 50 }
