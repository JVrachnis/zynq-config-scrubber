# r118_probe.tcl far word bit [wait_ms 1500]     env HBIT = bitstream      (Rev. 1.18 first light, 2026-11-25)
# One plain flip on a fresh board, then: is the scan REALLY stopped, or only the host's frame counter (debug word 2)?
# Prints the frame counter rate, a heartbeat sample (24 fast reads of the sweep counter), the canary (is the scrubber
# still detecting and correcting?), the flipped frame against its image before, the raw counter, wdinfo.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header r118_probe {*}$argv
lassign $argv F W B; set F [expr {$F}]; set WAIT [expr {[llength $argv] > 3 ? [lindex $argv 3] : 1500}]
proc hb {} { array set V {}; set t [clock milliseconds]; for {set i 0} {$i < 24} {incr i} { set V([sweeps]) 1 }
  return "[array size V]/24@[expr {[clock milliseconds] - $t}]ms" }
board_up; after 2500
set img0 [readframe $F]; drain
puts "pre:  frames60=[scan_rate 60] hb=[hb] canary=[canary_ok] raw_static=[raw_static 150] [wdinfo]"
set r0 [raw_now]
inject 0x1 $F $W [expr {1 << $B}]; after $WAIT
puts "post: raw+[d32 [raw_now] $r0] frames60=[scan_rate 60] hb=[hb] [wdinfo]"
set c1 [canary_ok]; set c2 [canary_ok]
set d [framediff $img0 [readframe $F]]; drain
puts "post: canary=$c1/$c2 frame_diff_vs_before={$d} raw_static=[raw_static 150] frames60=[scan_rate 60] hb=[hb] axi={[axi_sane]} [guardstr] [wdinfo]"
after 4000
puts "+4 s: frames60=[scan_rate 60] hb=[hb] canary=[canary_ok] raw_static=[raw_static 150] [wdinfo]"
puts "=== R118_PROBE far=[format 0x%06X $F] w$W b$B done ==="
