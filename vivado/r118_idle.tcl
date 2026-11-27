# r118_idle.tcl SECS [attach]     env HBIT = bitstream            (Rev. 1.18 first light; r117_idle.tcl +
# wd_unrecoverable (0x14 b14) in the change mask, the sweep counter (0x14 18:15, b15 = HEARTBEAT pin) OUT of it:
# it must MOVE. Per sample: sweeps value; summary: distinct values, samples that differ from the one before,
# heartbeat bit seen 0 / 1. The 4-bit counter wraps every ~53 ms: a 1 Hz sample is a random phase, so 'advancing'
# is judged on the distribution (>= 8 distinct values, both heartbeat levels, >= 80 % of samples differ).
# Idle watch: no injector activity. Samples CAPFLAGS (self_fault, veto sticky/count, re-count
# aborts, buffer abort, recovery word [23:19]) and the live word (wd_fires mod 8, skip) once a
# second; prints every change and a summary. Verdict IDLE_QUIET iff nothing moved, the scan is
# alive at both ends and the raw ECC counter did not move.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header r118_idle {*}$argv
set SECS [expr {[llength $argv] ? [lindex $argv 0] : 60}]
if {[llength $argv] > 1 && [lindex $argv 1] eq "attach"} { puts "attach: CTRL found [format 0x%X [vl_attach]]" } else { board_up; after 2500 }
set ax [axi_sane]; set sc0 [scan_rate 30]; set r0 [raw_now]; set f0 [frames_now]
set c0 [capf]; set l0 [live]
puts [format "t=0 capf=0x%08X %s rec=%s live=0x%08X {%s} scan=%d axi={%s}" $c0 [guardstr $c0] [recword] $l0 [livestr $l0] $sc0 $ax]
set nchg 0; set t0 [clock milliseconds]; set n 0; set sw0 [sweeps $c0]; array set SW {}; set swd 0; set hb0 0; set hb1 0
puts "t=0 [wdinfo]"
set gmask 0x00F87FF8   ;# (b14 wd_unrecoverable in, 18:15 sweeps out) sf, veto sticky/count, re-count, fbuf, zero bits, recovery word (not capture flags / pcalc)
while {[clock milliseconds] - $t0 < $SECS * 1000} {
  after 1000; incr n
  set c [capf]; set l [live]
  set sw [sweeps $c]; set SW($sw) 1; if {$sw != $sw0} { incr swd }; set sw0 $sw; if {$sw & 1} { incr hb1 } else { incr hb0 }
  if {(($c ^ $c0) & $gmask) || (($l ^ $l0) & 0xF)} { incr nchg
    puts [format "CHANGE t=%.1f capf=0x%08X %s rec=%s live=0x%08X {%s}" [expr {([clock milliseconds]-$t0)/1000.0}] $c [guardstr $c] [recword] $l [livestr $l]]
    set c0 $c; set l0 $l }
  if {$n % 60 == 0} { puts [format "t=%d capf=0x%08X live=0x%08X scan=%d raw_d=%d" $n $c $l [scan_rate 30] [d32 [raw_now] $r0]]; puts "   [wdinfo] sweeps_distinct=[array size SW] differ=$swd/$n hb0=$hb0 hb1=$hb1" } }
set sc1 [scan_rate 30]; set rd [d32 [raw_now] $r0]; set c [capf]; set l [live]
puts [format "end capf=0x%08X %s rec=%s live=0x%08X {%s} scan=%d raw_d=%d frames_d=%d axi={%s}" $c [guardstr $c] [recword] $l [livestr $l] $sc1 $rd [d32 [frames_now] $f0] [axi_sane]]
set g [vetoinfo $c]
set ok [expr {$nchg == 0 && [dict get $g sf] == 0 && [dict get $g veto] == 0 && [dict get $g vsticky] == 0 && [dict get $g recount] == 0 && [dict get $g fbuf] == 0
  && ($l & 7) == 0 && [wdunrec $c] == 0 && [array size SW] >= 8 && $hb0 > 0 && $hb1 > 0 && $swd >= 0.8 * $n && $rd == 0 && $sc0 >= $::VL(scan_min) && $sc1 >= $::VL(scan_min)}]
puts "=== R118_IDLE secs=$SECS samples=$n changes=$nchg wd_fires=[expr {$l & 7}] unrec=[wdunrec $c] sweeps_distinct=[array size SW] differ=$swd/$n hb0=$hb0 hb1=$hb1 raw_d=$rd verdict=[expr {$ok ? {IDLE_QUIET} : {IDLE_NOT_QUIET}}] ==="
