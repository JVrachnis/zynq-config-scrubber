# syndiag.tcl FAR WORD BIT REPS   env HBIT - canary OFF. The canary's bit planted by the HOST injector under HOLD:
# the scan's syndrome from the capture latch; then HOLD released and every FRAME_ECC event captured as fast as JTAG
# allows (ack without delay) - which syndromes does the frame show while the scrubber corrects it?
# Expected canary syndrome = 1 & (word + 25/26/27) & bit (scrubber_canary exp_hi).
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
vl_header syndiag {*}$argv
lassign $argv F W B REPS
set wo [expr {$W <= 6 ? $W + 25 : ($W <= 37 ? $W + 26 : $W + 27)}]
set exp [expr {0x1000 | ($wo << 5) | $B}]
puts [format "EXPECTED syndrome 0x%04X (word code %d)" $exp $wo]
board_up; after 2500
proc ack {} { set b $::CTRLBASE; mwr -force 0x43C0000C [expr {$b | 0x10}]; mwr -force 0x43C0000C $b }
for {set r 1} {$r <= $REPS} {incr r} {
  drain; ctrl 0x41; after 30; drain
  inject 0x41 $F $W [expr {1 << $B}]; after 60
  set c [capf]; set cf [capfar]; set sy [expr {[mrd -force -value 0x43C0001C] & 0x1FFF}]
  puts [format "SD %d HELD capf=0x%08X capfar=0x%06X syn=0x%04X %s" $r $c $cf $sy [expr {$sy == $exp ? "= expected" : "!= expected"}]]
  ack; ctrl 0x1; set t0 [clock microseconds]; set ev {}
  for {set i 0} {$i < 400} {incr i} {
    set c [capf]
    if {$c & 2} { set cf [capfar]; set sy [expr {[mrd -force -value 0x43C0001C] & 0x1FFF}]
      lappend ev [format "t_us=%d far=0x%06X syn=0x%04X flags=%d%s" [expr {[clock microseconds] - $t0}] $cf $sy [expr {$c & 7}] [expr {$sy == $exp ? "" : "(!)"}]]; ack }
  }
  puts "SD $r RELEASED events: [join $ev { | }]"
  after 200; puts "SD $r after: [frames_now] raw_static=[raw_static 100] [wdinfo]"
}
puts "SD_DONE"
