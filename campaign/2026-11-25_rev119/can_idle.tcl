# can_idle.tcl SECS FAR WORD BIT [attach] [keep]   env HBIT   - fabric canary ON at idle (Rev. 1.19c, item 4)
# Target + enable, then every 10 s: passes, misses (consecutive / total), last verdict, fail, latency, pins (SELF_FAULT,
# heartbeat alive), wd fires / unrec, raw ECC counter vs the canary's own raw counter. "keep" leaves it ON at the end.
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header can_idle {*}$argv
lassign $argv SECS FAR WORD CBIT MODE KEEP
if {$MODE eq "attach"} { puts "attach: CTRL found [format 0x%X [vl_attach]]" } else { board_up; after 2500 }
puts "PINS_INIT [pins_init]"; after 30
puts "TARGET [canary target $FAR $WORD $CBIT]"
set r0 [raw_now]; set cr0 [canary raw]; set f0 [expr {[live] & 7}]
canary on; set t0 [clock milliseconds]; set bad 0; set nhb 0; set nsf 0
while {[set t [expr {[clock milliseconds] - $t0}]] < $SECS * 1000} {
  after 10000
  set d [canary_status]; lassign [pins_check] al a sf
  if {$sf} { incr nsf }; if {!$a} { incr nhb }
  set rd [d32 [raw_now] $r0]; set cd [expr {([canary raw] - $cr0) & 0xFFFF}]
  puts [format "CI t=%6d passes=%d misses=%d miss_total=%d last=%s fail=%d lat_us=%d qsw=%d nc=%d pre=%d pin_sf=%d hb_alive=%d raw_d=%d can_raw_d=%d %s" \
    [expr {[clock milliseconds] - $t0}] [dict get $d passes] [dict get $d misses] [dict get $d miss_total] [dict get $d last] \
    [dict get $d fail] [dict get $d lat_us] [dict get $d qsw] [dict get $d not_counted] [dict get $d preempted] $sf $a $rd $cd [wdinfo]]
  if {[dict get $d fail] || [dict get $d miss_total] || $sf} { incr bad; puts [format "CI_ALARM p0=0x%08X p1=0x%08X p2=0x%08X p3=0x%08X capf=0x%08X live=0x%08X" [canpage 0] [canpage 1] [canpage 2] [canpage 3] [capf] [live]] }
}
set d [canary_status]; set rd [d32 [raw_now] $r0]; set cd [expr {([canary raw] - $cr0) & 0xFFFF}]
if {$KEEP ne "keep"} { puts "OFF rest=[canary off] [canary_status]" }
puts [format "CIRES secs=%d passes=%d misses_total=%d fail=%d last=%s alarms=%d hb_dead_checks=%d sf_checks=%d fires_d=%d raw_d=%d can_raw_d=%d %s load=%s" \
  $SECS [dict get $d passes] [dict get $d miss_total] [dict get $d fail] [dict get $d last] $bad $nhb $nsf \
  [expr {(([live] & 7) - $f0) & 7}] $rd $cd [wdinfo] [lindex [exec cat /proc/loadavg] 0]]
