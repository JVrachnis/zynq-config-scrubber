# r117b_rowend_cap.tcl <far,word,mask>...   (env HBIT)   Rev. 1.17b ground truth.
# What FAR / flags / syndrome does FRAME_ECCE2 present at the SYNDROMEVALID pulse of a flagged
# frame near a column end / row end?  Under HOLD_CORRECTION (nothing is corrected): plant one
# bit, read every capture for 400 ms (unfiltered AXI capture: FAR at the pulse, flags, syndrome),
# then remove the bit with the same injector XOR (still under HOLD) and check the raw counter.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header r117b_rowend_cap {*}$argv
board_up; after 2500
puts "pre: axi={[axi_sane]} scan=[scan_rate 40] raw_static=[raw_static 100] [recword] live: [livestr [live]]"
# idle: does anything (pad frame, dummy frame) raise a capture on a clean device?
drain; set r0 [raw_now]; set f0 [frames_now]; set idle {}
set t [clock milliseconds]
while {[clock milliseconds]-$t < 3000} { if {[capf]&2} { lappend idle [format %06X [capfar]]; cc }; after 10 }
puts "IDLE 3 s clean device: captures={$idle} raw+[d32 [raw_now] $r0] frames+[d32 [frames_now] $f0]"
foreach v $argv { lassign [split $v ,] F W M; set F [expr {$F}]
  drain; ctrl 0x41; after 40
  set r0 [raw_now]; inject 0x41 $F $W $M; set rj [rejflags]
  array unset seen; set order {}
  set t [clock milliseconds]
  while {[clock milliseconds]-$t < 400} {
    set c [capf]
    if {$c & 2} { set k [format "far=0x%06X syn=0x%04X capflags=0x%X" [capfar] [expr {[mrd -force -value 0x43C0001C] & 0x1FFF}] [expr {$c & 0x7}]]
      if {![info exists seen($k)]} { set seen($k) 0; lappend order $k }; incr seen($k); cc }
    after 6 }
  set dr [d32 [raw_now] $r0]
  set txt {}; foreach k $order { lappend txt "$k x$seen($k)" }
  inject 0x41 $F $W $M; after 100; drain
  set cl [raw_static 100]
  ctrl 0x1; after 200
  puts [format "ROWEND far=0x%06X w%d m%s rej=%d raw+%d : {%s}  restored_clean=%d" $F $W $M $rj $dr [join $txt " | "] $cl]
  if {!$cl || ![raw_static 100]} { puts "   not clean - reprogramming"; board_up; after 2500 } }
puts "post: axi={[axi_sane]} scan=[scan_rate 40] raw_static=[raw_static 100] [recword] live: [livestr [live]]"
