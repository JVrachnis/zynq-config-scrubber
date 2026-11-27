# r117_timeline.tcl [SECS]  - sample init / wd_fires / scan state / raw counter from the moment
# the board comes up (env HBIT). Diagnosis aid for the first-light failure of r117_test.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header r117_timeline {*}$argv
set SECS [expr {[llength $argv] ? [lindex $argv 0] : 9}]
proc board_up_fast {} { global BIT; select_arm; fpga $BIT; ps7_init; ps7_post_config
  ::_mwr -force 0xF8007000 0x4600E07F
  ::_mwr -force 0x43C0000C 0x1; after 4; ::_mwr -force 0x43C0000C 0x7; after 60; ::_mwr -force 0x43C0000C 0x1 }
board_up_fast
set t0 [clock milliseconds]; set r0 [raw_now]; set f0 [frames_now]; set prev ""
while {[clock milliseconds] - $t0 < $SECS * 1000} {
  set t [expr {[clock milliseconds] - $t0}]
  set l [live]; set s [stat]; set c [capf]; set r [raw_now]; set f [frames_now]
  set key "[expr {$l & 7}]/[expr {($s>>16)&1}]/[expr {($l>>12)&3}]/[expr {($l>>7)&3}]/[expr {$r != $r0}]/[expr {($c>>19)&0x1F}]"
  if {$key ne $prev} { puts [format "t=%5d ms wd=%d init=%d scan=%d pc=%d/%d raw+%d frames+%d rec=0x%02X capfar=%06X capf=0x%08X {%s}" $t [expr {$l&7}] [expr {($s>>16)&1}] [expr {($l>>12)&3}] [expr {($l>>7)&1}] [expr {($l>>8)&1}] [d32 $r $r0] [d32 $f $f0] [expr {($c>>19)&0x1F}] [capfar] $c [livestr $l]]; set prev $key }
  set r0 $r; set f0 $f
  after 20 }
puts "end: [livestr [live]] rec=[recword] [guardstr]"
