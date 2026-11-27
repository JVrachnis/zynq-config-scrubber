# pins_idle.tcl SECS [attach]    env HBIT    - idle watch from the PS side: once a second the pins-only decision
# (pins_check), the GPIO edge latch since the last second, the TTC0 count; SELF_FAULT pin; and, for the record, the
# AXI side (wd fires, wd_unrecoverable, self_fault, raw ECC counter). Level statistics before and after.
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header pins_idle {*}$argv
set SECS [lindex $argv 0]
if {[lindex $argv 1] eq "attach"} { puts "attach: CTRL found [format 0x%X [vl_attach]]" } else { board_up; after 2500 }
puts "PINS_INIT [pins_init]"; after 30
set ax [axi_sane]; set sc0 [scan_rate 30]; set r0 [raw_now]; set c0 [capf]; set l0 [live]
puts [format "t=0 capf=0x%08X %s live=0x%08X scan=%d axi={%s} %s" $c0 [guardstr $c0] $l0 $sc0 $ax [wdinfo]]
set N1 0; set NS 0; set TR 0
proc stat5 {tag} { global N1 NS TR; for {set k 0} {$k < 5} {incr k} { set s [pins_sample 2000]; incr N1 [dict get $s hb1]; incr NS 2000; incr TR [dict get $s trans]
  puts "SAMPLE $tag$k {$s} frac1=[format %.4f [expr {[dict get $s hb1] / 2000.0}]] ms_per_read=[format %.3f [expr {[dict get $s ms] / 2000.0}]]" } }
stat5 a
set t0 [clock milliseconds]; set n 0; set nal 0; set nsf 0; set ne0 0; set rmin 1e9; set rmax 0; set tt [pins_ttc]; set tl $t0; pins_edge_get; set maxreads 0; set maxms 0
while {[clock milliseconds] - $t0 < $SECS * 1000} {
  after 1000; incr n
  lassign [pins_check] al a sf; lassign $::PINS(last) - rd ms -; if {$rd > $maxreads} { set maxreads $rd }; if {$ms > $maxms} { set maxms $ms }
  set e [pins_edge_get]; set now [clock milliseconds]; set tc [pins_ttc]; set rate [expr {(($tc - $tt) & 0xFFFF) * 1000.0 / ($now - $tl)}]; set tt $tc; set tl $now
  if {$al ne ""} { incr nal; puts "PIN ALARM t=$n: $al ($::PINS(last))" }; if {$sf} { incr nsf }; if {!$e} { incr ne0; puts "EDGE LATCH EMPTY t=$n" }
  if {$rate < $rmin} { set rmin $rate }; if {$rate > $rmax} { set rmax $rate }
  if {$n % 30 == 0} { set c [capf]; set l [live]; puts [format "t=%d pins=%d alarms=%d sf_pin=%d edge0=%d ttc_rate=%.1f/s (min %.1f max %.1f) | capf=0x%08X live=0x%08X scan=%d raw_d=%d %s load=%s" $n [pins_raw] $nal $nsf $ne0 $rate $rmin $rmax $c $l [scan_rate 30] [d32 [raw_now] $r0] [wdinfo] [lindex [exec cat /proc/loadavg] 0]] } }
stat5 b
set c [capf]; set l [live]; set rd [d32 [raw_now] $r0]; set sc1 [scan_rate 30]; set f [expr {double($N1) / $NS}]
set ok [expr {$nal == 0 && $nsf == 0 && $ne0 == 0 && $rmin >= 135 && $rmax <= 160 && $f >= 0.45 && $f <= 0.55 && ($l & 7) == 0 && [wdunrec $c] == 0 && !(($c >> 3) & 1) && $rd == 0 && $sc0 >= $::VL(scan_min) && $sc1 >= $::VL(scan_min)}]
puts "=== PINS_IDLE secs=$SECS checks=$n pin_alarms=$nal sf_pin_reads=$nsf edge_latch_empty=$ne0 ttc_rate_min=[format %.1f $rmin] max=[format %.1f $rmax] /s alive_max_reads=$maxreads alive_max_ms=$maxms samples=$NS frac1=[format %.4f $f] transitions=$TR | wd_fires=[expr {$l & 7}] unrec=[wdunrec $c] sf=[expr {($c >> 3) & 1}] raw_d=$rd scan=$sc0/$sc1 axi={[axi_sane]} verdict=[expr {$ok ? {PINS_IDLE_OK} : {PINS_IDLE_NOT_OK}}] ==="
