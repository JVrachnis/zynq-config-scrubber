# r117_idle.tcl SECS [attach]     env HBIT = bitstream            (Rev. 1.17 first light)
# Idle watch: no injector activity. Samples CAPFLAGS (self_fault, veto sticky/count, re-count
# aborts, buffer abort, recovery word [23:19]) and the live word (wd_fires mod 8, skip) once a
# second; prints every change and a summary. Verdict IDLE_QUIET iff nothing moved, the scan is
# alive at both ends and the raw ECC counter did not move.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header r117_idle {*}$argv
set SECS [expr {[llength $argv] ? [lindex $argv 0] : 60}]
if {[llength $argv] > 1 && [lindex $argv 1] eq "attach"} { puts "attach: CTRL found [format 0x%X [vl_attach]]" } else { board_up; after 2500 }
set ax [axi_sane]; set sc0 [scan_rate 30]; set r0 [raw_now]; set f0 [frames_now]
set c0 [capf]; set l0 [live]; set pcfirst [expr {($c0>>15)&0xF}]; set pcmoves 0
puts [format "t=0 capf=0x%08X %s rec=%s live=0x%08X {%s} scan=%d axi={%s}" $c0 [guardstr $c0] [recword] $l0 [livestr $l0] $sc0 $ax]
set nchg 0; set t0 [clock milliseconds]; set n 0
set gmask 0x00F87FF8   ;# 2026-11-27 board2: 0x14[18:15] = Rev. 1.18 pass_count (sweep counter) excluded; sf, veto sticky/count, re-count, fbuf, zero bits, recovery word (not capture flags / pcalc)
while {[clock milliseconds] - $t0 < $SECS * 1000} {
  after 1000; incr n
  set c [capf]; set l [live]; if {(($c>>15)&0xF) != $pcfirst} { incr pcmoves }; set pcfirst [expr {($c>>15)&0xF}]
  if {(($c ^ $c0) & $gmask) || (($l ^ $l0) & 0xF)} { incr nchg
    puts [format "CHANGE t=%.1f capf=0x%08X %s rec=%s live=0x%08X {%s}" [expr {([clock milliseconds]-$t0)/1000.0}] $c [guardstr $c] [recword] $l [livestr $l]]
    set c0 $c; set l0 $l }
  if {$n % 60 == 0} { puts [format "t=%d capf=0x%08X live=0x%08X scan=%d raw_d=%d" $n $c $l [scan_rate 30] [d32 [raw_now] $r0]] } }
set sc1 [scan_rate 30]; set rd [d32 [raw_now] $r0]; set c [capf]; set l [live]
puts [format "end capf=0x%08X %s rec=%s live=0x%08X {%s} scan=%d raw_d=%d frames_d=%d axi={%s}" $c [guardstr $c] [recword] $l [livestr $l] $sc1 $rd [d32 [frames_now] $f0] [axi_sane]]
set g [vetoinfo $c]
set ok [expr {$pcmoves > 0 && $nchg == 0 && [dict get $g sf] == 0 && [dict get $g veto] == 0 && [dict get $g vsticky] == 0 && [dict get $g recount] == 0 && [dict get $g fbuf] == 0
  && ($l & 7) == 0 && $rd == 0 && $sc0 >= $::VL(scan_min) && $sc1 >= $::VL(scan_min)}]
puts "=== R117_IDLE pc_moves=$pcmoves secs=$SECS samples=$n changes=$nchg wd_fires=[expr {$l & 7}] raw_d=$rd verdict=[expr {$ok ? {IDLE_QUIET} : {IDLE_NOT_QUIET}}] ==="
