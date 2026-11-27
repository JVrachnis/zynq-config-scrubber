connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
board_up
after 3000
proc freeze_held {} { ctrl 0xC1; if {![wait_free 500]} { return 0 }; ctrl 0x8C1; after 20; return 1 }
proc trial {name ups} {
  drain; ctrl 0x41; after 40
  foreach u $ups { freeze_held; inject 0x8C1 [lindex $u 0] [lindex $u 1] [lindex $u 2]; ctrl 0x41; after 40 }
  drain; ctrl 0x1
  set t0 [clock milliseconds]; array unset last; foreach u $ups { set last([lindex $u 0]) -1 }
  set sh 0; set ns 0; set skipped 0; set alg 0
  while {[clock milliseconds]-$t0 < 4000} {
    set t [expr {[clock milliseconds]-$t0}]
    if {[capf]&2} { set c [capfar]; foreach u $ups { if {$c == [lindex $u 0]+2} { set last([lindex $u 0]) $t } }; cc }
    set lv [live]; incr ns; incr sh [expr {($lv>>4)&1}]; incr alg [expr {($lv>>5)&1}]; if {($lv>>3)&1} { set skipped 1 }
    after 10 }
  set dirty {}; foreach u $ups { if {$last([lindex $u 0]) > 2500} { lappend dirty [format %06X [lindex $u 0]] } }
  puts [format "%-36s dirty=%-14s busy=%3.0f%% alg_samples=%d skipped=%d" $name $dirty [expr {100.0*$sh/$ns}] $alg $skipped]
  foreach u $ups { if {$last([lindex $u 0]) > 2500 || $skipped} { inject 0x1 [lindex $u 0] [lindex $u 1] [lindex $u 2]; after 150 } }
  set t1 [clock milliseconds]; while {[clock milliseconds]-$t1 < 7000} { if {!(([live]>>3)&1)} break; after 50 }
  after 300; drain }
trial "a: w50 minors 8,9 (col19)"     {{0x400988 50 0x4} {0x400989 50 0x2}}
trial "b: w92 minors 26,27 (col19)"   {{0x40099A 92 0x08000000} {0x40099B 92 0x08000000}}
trial "c: all four (CERN_0)"          {{0x400988 50 0x4} {0x400989 50 0x2} {0x40099A 92 0x08000000} {0x40099B 92 0x08000000}}
trial "d: same four, col 44 top"      {{0x001608 50 0x4} {0x001609 50 0x2} {0x00161A 92 0x08000000} {0x00161B 92 0x08000000}}
trial "e: w50 minor 8 alone (col19)"  {{0x400988 50 0x4}}
trial "f: w92 minor 26 alone (col19)" {{0x40099A 92 0x08000000}}
trial "g: w50 m8 + w92 m26 (subgr 0)" {{0x400988 50 0x4} {0x40099A 92 0x08000000}}
puts "final: [livestr [live]]"
