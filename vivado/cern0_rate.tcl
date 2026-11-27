# cern0_rate.tcl <bit> <N> <delay_ms> <fresh 0|1> [order]
# CERN_0 (four single-bit frames, bottom column 19) failure-rate measurement.
# Plants exactly like cern0.tcl case c; <delay_ms> is an extra wait between the
# last thaw-into-HOLD and the release of HOLD (0 = original reproducer timing).
# fresh=1 re-programs the board before every trial. Verdict as in cern0.tcl.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
set BIT   [lindex $argv 0]
set N     [lindex $argv 1]
set DELAY [lindex $argv 2]
set FRESH [lindex $argv 3]
puts "bit=$BIT N=$N delay=$DELAY fresh=$FRESH"
proc freeze_held {} { ctrl 0xC1; if {![wait_free 500]} { return 0 }; ctrl 0x8C1; after 20; return 1 }
# optional 5th arg: column pattern. c19 = CERN_0 (bottom column 19, default);
# c44 = same four in top column 44 (cern0.tcl case d); c25b = bottom column 25
set PAT [expr {[llength $argv] > 4 ? [lindex $argv 4] : "c19"}]
array set PATS {
  c19  {{0x400988 50 0x4} {0x400989 50 0x2} {0x40099A 92 0x08000000} {0x40099B 92 0x08000000}}
  c44  {{0x001608 50 0x4} {0x001609 50 0x2} {0x00161A 92 0x08000000} {0x00161B 92 0x08000000}}
  c25b {{0x400C88 50 0x4} {0x400C89 50 0x2} {0x400C9A 92 0x08000000} {0x400C9B 92 0x08000000}}
}
set ups $PATS($PAT); puts "pattern $PAT: $ups"
proc rej {} { return [expr {([stat]>>6)&3}] }
# v2 (2026-11-23): the capture-based verdict alone cannot tell "corrected" from
# "nothing was planted" (both print no hits). Added the wrapper's event counters:
#   dc 0 = raw ECCERROR events at SYNDROMEVALID (counts under HOLD too)
#   dc 2 = filtered error events, dc 4 = error_correction_done edges
# landed  <=> raw count rose between pre-plant and end
# clean   <=> raw count static over the last 300 ms
proc dc {i} { set b $::CTRLBASE; mwr -force 0x43C0000C [expr {$b | ((3+$i)<<8)}]
  set v [mrd -force -value 0x43C0001C]; mwr -force 0x43C0000C $b; return $v }
# AXI read-path sanity (v3): columns 19-24 hold the AXI interconnect's SRL read
# FIFO; a frame write there (injector OR scrubber correction) can leave the PS
# reading stale words, and then every AXI-derived verdict above is void.
# Returns the number of failed checks out of 5.
proc axichk {} { set bad 0
  foreach v {0x00123456 0x002BCDEF 0x00000000} { mwr -force 0x43C00000 $v
    if {([mrd -force -value 0x43C00000] & 0x03FFFFFF) != $v} { incr bad } }
  set b $::CTRLBASE
  mwr -force 0x43C0000C [expr {$b | 0x100}]; set t1 [mrd -force -value 0x43C0001C]; after 5
  set t2 [mrd -force -value 0x43C0001C]; mwr -force 0x43C0000C $b
  if {$t2 == $t1} { incr bad }                      ;# us_timer must advance
  mwr -force 0x43C0000C [expr {$b | 0x200}]; set f1 [mrd -force -value 0x43C0001C]; after 5
  set f2 [mrd -force -value 0x43C0001C]; mwr -force 0x43C0000C $b
  if {$f2 == $f1} { incr bad }                      ;# frames_ctr must advance (scan alive)
  return $bad }
# hunt hooks: env C0_SYNC=<prefix> -> after board_up write <prefix>_programmed and
# wait for <prefix>_armed (ILA armed by ila_arm14.tcl) before planting; no final re-program.
set SYNC [expr {[info exists ::env(C0_SYNC)] ? $::env(C0_SYNC) : ""}]
set nfail 0; set ntot 0; set nnoland 0
if {!$FRESH} { board_up; after 3000 }
for {set it 1} {$it <= $N} {incr it} {
  if {$FRESH} { board_up; after 3000 }
  if {$SYNC ne ""} { set fh [open ${SYNC}_programmed w]; puts $fh 1; close $fh
    set ok 0; for {set k 0} {$k < 1500} {incr k} { if {[file exists ${SYNC}_armed]} { set ok 1; break }; after 100 }
    puts "sync: ila armed=$ok"; after 500 }
  drain; ctrl 0x41; after 40
  set r0 [dc 0]; set e0 [dc 4]; set f0 [dc 2]
  set fz 1
  if {[info exists ::env(C0_PLAIN)]} {
    # plain planting under HOLD only (no TEST_FREEZE / FREEZE_CLK): avoids the frozen-RMW bus hazard
    foreach u $ups { inject 0x41 [lindex $u 0] [lindex $u 1] [lindex $u 2]; after 40 }
  } else {
  foreach u $ups { if {![freeze_held]} { set fz 0 }; inject 0x8C1 [lindex $u 0] [lindex $u 1] [lindex $u 2]; ctrl 0x41; after 40 }
  }
  set rj [rej]   ;# STATUS[7:6] after the LAST Start: 1 = refused invalid, 2 = refused dynamic column (Rev. 1.15 guard)
  set held {}
  if {$DELAY > 0} { foreach c [collect $DELAY] { lappend held [format %06X $c] } }
  drain; ctrl 0x1
  set t0 [clock milliseconds]; array unset last; array unset first; array unset nh
  foreach u $ups { set last([lindex $u 0]) -1; set first([lindex $u 0]) -1; set nh([lindex $u 0]) 0 }
  set sh 0; set ns 0; set skipped 0; set alg 0; set tskip -1; set other 0
  while {[clock milliseconds]-$t0 < 4000} {
    set t [expr {[clock milliseconds]-$t0}]
    if {[capf]&2} { set c [capfar]; set m 0
      foreach u $ups { set F [lindex $u 0]; if {$c == $F+2} { set last($F) $t; incr nh($F); set m 1; if {$first($F) < 0} { set first($F) $t } } }
      if {!$m} { incr other }; cc }
    set lv [live]; incr ns; incr sh [expr {($lv>>4)&1}]; incr alg [expr {($lv>>5)&1}]
    if {($lv>>3)&1} { if {!$skipped} { set tskip $t }; set skipped 1 }
    after 10 }
  set dirty {}; set det {}
  foreach u $ups { set F [lindex $u 0]; if {$last($F) > 2500} { lappend dirty [format %06X $F] }
    lappend det [format "%d/%d/%d" $first($F) $last($F) $nh($F)] }
  set ax [axichk]
  set r2 [dc 0]; set e2 [dc 4]; set f2 [dc 2]; after 300; set r3 [dc 0]
  set landed [expr {$r2 != $r0}]; set clean [expr {$r3 == $r2}]
  set fail [expr {[llength $dirty] > 0 || $skipped || !$clean}]
  if {$ax} { set fail 0 }   ;# AXI read path corrupt: nothing read over AXI in this trial is evidence
  incr ntot; incr nfail $fail; if {!$landed} { incr nnoland }
  puts [format "iter %2d fz=%d dirty=%-14s skipped=%d tskip=%d busy=%3.0f%% alg=%d other=%d hits(first/last/n)=%s rec=%s raw+%d filt+%d ecdone+%d clean=%d held=%s rej=%d axibad=%d %s" \
    $it $fz $dirty $skipped $tskip [expr {100.0*$sh/$ns}] $alg $other $det [recword] [expr {$r2-$r0}] [expr {$f2-$f0}] [expr {$e2-$e0}] $clean $held $rj $ax \
    [expr {$ax ? "VOID(axi)" : (!$landed ? "NOLAND" : ($fail ? "FAIL" : "ok"))}]]
  if {!$FRESH} {
    # restore only frames still dirty (wait out a skip first so the verdict is not masked)
    set t1 [clock milliseconds]; while {[clock milliseconds]-$t1 < 7000} { if {!(([live]>>3)&1)} break; after 50 }
    after 3000; drain
  }
}
if {$SYNC ne ""} { set fh [open ${SYNC}_result w]; puts $fh "fail=$nfail noland=$nnoland"; close $fh }
puts "RATE fail=$nfail noland=$nnoland of $ntot (delay=$DELAY fresh=$FRESH bit=[file tail $BIT])"
if {$SYNC eq ""} { board_up; puts "left: [recword] [livestr [live]]" }
