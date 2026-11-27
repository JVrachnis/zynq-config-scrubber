# sup_known.tcl REPS [window_ms] far word bit [far word bit ...]
# Supervisor trial (lib.tcl vl_sup_trial) on KNOWN bits, REPS times each, fresh board before
# every trial, with a sham trial (mask 0, same frame) after every 4th injection.
# 2026-11-23: window default 6000 ms (September: 4000 ms, which censored alarms seen as
# late as 4.6 s); verdict classes and row format from the verdict layer; alive bits are
# read back (ALIVE_HEALED / ALIVE_UNHEALED); a trial with a failed pre-canary is VOID.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header sup_known {*}$argv
set REPS [lindex $argv 0]; set k 1; set WIN 6000
if {([llength $argv] - 1) % 3 == 1} { set WIN [lindex $argv 1]; set k 2 }
set VECS {}
for {} {$k + 2 < [llength $argv] + 1} {incr k 3} { lappend VECS [lrange $argv $k [expr {$k+2}]] }
puts "vectors: $VECS  x$REPS  window=$WIN ms"
board_up
after 2500
vl_sup_header
set n 0; array set T {}; array set A {}
foreach v $VECS { lassign $v far w b
  for {set r 0} {$r < $REPS} {incr r} {
    foreach arm [expr {$r % 4 == 3 ? {inj sham} : {inj}}] {
      if {$n > 0 && !$::VL(reprog)} { board_up; after 2500 }
      set d [vl_sup_trial $far $w $b -arm $arm -window $WIN]
      dict set d far $far; dict set d word $w; dict set d bit $b; dict set d kind [expr {$arm eq "inj" ? "known" : "sham"}]
      set rec -; set vd [dict get $d verdict]
      if {$vd ni {ALIVE_HEALED SHAM_OK NOTLANDED REFUSED}} { set rec [vl_sup_recover] }
      dict set d recover_ms $rec
      incr n; vl_sup_row $n $d; vl_tally T $d
      set key "$far/$w/$b/$arm:$vd"; if {![info exists A($key)]} { set A($key) 0 }; incr A($key) } } }
vl_summary "SUPERVISED-KNOWN window=$WIN" T
foreach k [lsort [array names A]] { puts "  $k = $A($k)" }
puts "trials run: $n (counted)"
