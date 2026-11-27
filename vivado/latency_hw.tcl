# latency_hw.tcl [N] [vecfile] - detection latency from the HARDWARE counters, decomposed.
# For each of N vectors (kind single/colend, non-essential when the list says so):
#   A  plain injection   hw_det_us  = Start -> capture. INCLUDES the host's hold of the ICAP
#                                     request (inject sleeps 30 ms after Start), so it reads
#                                     ~33-44 ms whatever the scrubber does.
#   B  timed injection   hw_scan_us = request released -> capture: the release and the restart
#                                     of the counter are ONE register write (inject_timed).
#                                     This is the scrubber's own time to reach and flag the frame.
#   both                 hw_cor_us  = capture -> correction-done (4 us steps)
#                        jtag_first_ms_ub = host poll figure: an UPPER BOUND with a 4-6 ms
#                                     floor - it is NOT a latency and is printed only to show that.
# Also: pass period from frames_ctr / us_timer (two hardware counters).
# Decomposition printed at the end:  hw_det_us(A) - hw_scan_us(B) = host hold time.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
set N    [expr {[llength $argv] > 0 ? [lindex $argv 0] : 60}]
set VECF [expr {[llength $argv] > 1 ? [lindex $argv 1] : "/home/jvra/Unipi/fpgaMaster/vivado/campaign_vectors_reachable.tcl"}]
vl_header latency_hw {*}$argv
vl_load_vectors $VECF
board_up
after 2500
set u0 [us_now]; set f0 [frames_now]; after 1000; set u1 [us_now]; set f1 [frames_now]
set fps [expr {double([d32 $f1 $f0]) / [d32 $u1 $u0]}]
set PASS_US [expr {$::VL(frames_per_pass) / $fps}]
puts [format "PASS frames_ctr/us_timer = %.4f frames/us  ->  one pass of %d frames = %.1f us" $fps $::VL(frames_per_pass) $PASS_US]
puts "LAT,idx,far,word,mask,class,A_verdict,A_hw_det_us,A_jtag_first_ms_ub,A_hw_cor_us,A_raw_d,A_ecdone_d,B_verdict,B_hw_scan_us,B_hw_cor_us,B_raw_d,B_ecdone_d"
proc stats {L} { if {![llength $L]} { return "n=0" }; set s [lsort -integer $L]; set n [llength $s]
  return [format "n=%d min=%d p25=%d median=%d p75=%d max=%d" $n [lindex $s 0] [lindex $s [expr {$n/4}]] [lindex $s [expr {$n/2}]] [lindex $s [expr {3*$n/4}]] [lindex $s end]] }
set i 0; set A {}; set B {}; set J {}; set CA {}; set CB {}; array set T {}
foreach v $VEC {
  lassign $v F W MSK kind cap cls ess
  if {$kind ni {single colend ""}} continue
  if {$ess eq "1"} continue
  if {$i >= $N} break
  incr i
  set a [vl_single [expr {$F}] $W [expr {$MSK}] -cap $cap]
  set b [vl_single [expr {$F}] $W [expr {$MSK}] -cap $cap -timed 1]
  puts "LAT,$i,$F,$W,$MSK,$cls,[dict get $a verdict],[dict get $a hw_det_us],[dict get $a jtag_first_ms_ub],[dict get $a hw_cor_us],[dict get $a raw_d],[dict get $a ecdone_d],[dict get $b verdict],[dict get $b hw_scan_us],[dict get $b hw_cor_us],[dict get $b raw_d],[dict get $b ecdone_d]"
  vl_tally T $a; vl_tally T $b
  if {[dict get $a verdict] eq "PASS"} { lappend A [dict get $a hw_det_us]; lappend J [dict get $a jtag_first_ms_ub]; lappend CA [dict get $a hw_cor_us] }
  if {[dict get $b verdict] eq "PASS" && [dict get $b hw_scan_us] ne "-"} { lappend B [dict get $b hw_scan_us]; lappend CB [dict get $b hw_cor_us] }
  if {$::VL(timed_rej) != 1 && [dict get $b rej] == 0} { puts "# ABORT: no guard on this bitstream (timed_rej=$::VL(timed_rej))"; break }
  if {[vl_recover_if $a] == 0} { vl_recover_if $b }
}
vl_summary latency_hw T
puts [format "pass period (hardware)                        : %.1f us" $PASS_US]
puts "B hw_scan_us  request-release -> capture (us)  : [stats $B]     <- the detection latency of the scrubber after an injection"
puts "A hw_det_us   Start -> capture, incl. host hold: [stats $A]     <- NOT a latency of the design"
puts "A jtag_first_ms_ub host poll (ms, upper bound) : [stats $J]     <- poll floor, NOT a latency"
puts "hw_cor_us     capture -> correction done (us)  : [stats [concat $CA $CB]]"
if {[llength $A] && [llength $B]} { set ma [lindex [lsort -integer $A] [expr {[llength $A]/2}]]; set mb [lindex [lsort -integer $B] [expr {[llength $B]/2}]]
  puts "decomposition: median A - median B = [expr {$ma - $mb}] us of host hold inside the old 'hardware' figure" }
puts "final: [recword] [livestr [live]]"
