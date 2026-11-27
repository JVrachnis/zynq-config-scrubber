# multi.tcl [reps] - plant N upsets (one hand-off each, HOLD kept), release, verify.
# On the lib.tcl verdict layer (2026-11-23): landing of every frame by readback, restore
# of every frame by readback, scan-alive and raw-counter-quiet at the end (vl_event).
# Frames are in distinct columns; pass your own list as env MULTI_FRAMES.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header multi {*}$argv
board_up
after 2500
set REPS [expr {[llength $argv] ? [lindex $argv 0] : 1}]
set all {0x401A84 0x401B84 0x001B04 0x401A87 0x000D90 0x001606 0x400D12 0x401220}
if {[info exists ::env(MULTI_FRAMES)]} { set all $::env(MULTI_FRAMES) }
vl_event_header
array set T {}
for {set r 0} {$r < $REPS} {incr r} {
  foreach N {1 2 3 4 8} { if {$N > [llength $all]} continue
    set ups {}; set w 20; foreach F [lrange $all 0 [expr {$N-1}]] { lappend ups [list $F $w 0x8]; incr w 7 }
    foreach land {rb raw} {
      set d [vl_event $ups -land $land]; vl_event_row "multi_N${N}_$land" $N $d; vl_tally T $d; vl_recover_if $d } } }
vl_summary multi T
puts "final: [recword]"
