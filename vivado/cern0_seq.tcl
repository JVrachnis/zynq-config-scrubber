# cern0_seq.tcl <bit> [reps] [cases]  — cern0.tcl's exact trial sequence (a,b,c,d,e,f,g; history
# matters: FINDINGS 16.4) on a chosen bitstream, with a verdict that can fail both ways (2026-11-23):
# counters prove landing (raw+), correction (ecdone+) and cleanliness (raw static at the end),
# rej = Rev. 1.15 guard refusal, axibad = AXI read-path sanity. Planting/release timing inside a
# trial is cern0.tcl's; the extra reads sit before the HOLD and after the 4 s window.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
set BIT  [lindex $argv 0]
set REPS [expr {[llength $argv] > 1 ? [lindex $argv 1] : 1}]
set CASES [expr {[llength $argv] > 2 ? [lindex $argv 2] : "a b c d e f g"}]
proc dc {i} { set b $::CTRLBASE; mwr -force 0x43C0000C [expr {$b | ((3+$i)<<8)}]
  set v [mrd -force -value 0x43C0001C]; mwr -force 0x43C0000C $b; return $v }
proc rej {} { return [expr {([stat]>>6)&3}] }
proc axichk {} { set bad 0
  foreach v {0x00123456 0x002BCDEF 0x00000000} { mwr -force 0x43C00000 $v
    if {([mrd -force -value 0x43C00000] & 0x03FFFFFF) != $v} { incr bad } }
  set b $::CTRLBASE
  mwr -force 0x43C0000C [expr {$b | 0x100}]; set t1 [mrd -force -value 0x43C0001C]; after 5
  set t2 [mrd -force -value 0x43C0001C]; mwr -force 0x43C0000C $b
  if {$t2 == $t1} { incr bad }
  mwr -force 0x43C0000C [expr {$b | 0x200}]; set f1 [mrd -force -value 0x43C0001C]; after 5
  set f2 [mrd -force -value 0x43C0001C]; mwr -force 0x43C0000C $b
  if {$f2 == $f1} { incr bad }
  return $bad }
proc freeze_held {} { ctrl 0xC1; if {![wait_free 500]} { return 0 }; ctrl 0x8C1; after 20; return 1 }
proc trial {name ups} {
  set r0 [dc 0]; set e0 [dc 4]; set f0 [dc 2]
  drain; ctrl 0x41; after 40
  set rj 0
  foreach u $ups { freeze_held; inject 0x8C1 [lindex $u 0] [lindex $u 1] [lindex $u 2]; ctrl 0x41; after 40 }
  drain; ctrl 0x1
  set t0 [clock milliseconds]; array unset last; foreach u $ups { set last([lindex $u 0]) -1 }
  set sh 0; set ns 0; set skipped 0; set alg 0; set tskip -1; set lastlive 0
  while {[clock milliseconds]-$t0 < 4000} {
    set t [expr {[clock milliseconds]-$t0}]
    if {[capf]&2} { set c [capfar]; foreach u $ups { if {$c == [lindex $u 0]+2} { set last([lindex $u 0]) $t } }; cc }
    set lv [live]; set lastlive $lv; incr ns; incr sh [expr {($lv>>4)&1}]; incr alg [expr {($lv>>5)&1}]
    if {($lv>>3)&1} { if {!$skipped} { set tskip $t }; set skipped 1 }
    after 10 }
  set rj [rej]; set ax [axichk]
  set r2 [dc 0]; set e2 [dc 4]; set f2 [dc 2]; after 300; set r3 [dc 0]
  set dirty {}; foreach u $ups { if {$last([lindex $u 0]) > 2500} { lappend dirty [format %06X [lindex $u 0]] } }
  set v [expr {$r2 == $r0 ? "NOLAND" : (([llength $dirty] || $skipped || $r3 != $r2) ? "FAIL" : "ok")}]
  puts [format "%-36s dirty=%-14s busy=%3.0f%% alg_samples=%d skipped=%d tskip=%d | raw+%d filt+%d ecdone+%d clean=%d rej=%d axibad=%d %s | %s" \
    $name $dirty [expr {100.0*$sh/$ns}] $alg $skipped $tskip [expr {$r2-$r0}] [expr {$f2-$f0}] [expr {$e2-$e0}] [expr {$r3==$r2}] $rj $ax $v [livestr $lastlive]]
  foreach u $ups { if {$last([lindex $u 0]) > 2500 || $skipped} { inject 0x1 [lindex $u 0] [lindex $u 1] [lindex $u 2]; after 150 } }
  set t1 [clock milliseconds]; while {[clock milliseconds]-$t1 < 7000} { if {!(([live]>>3)&1)} break; after 50 }
  after 300; drain }
array set T {
 a {"a: w50 minors 8,9 (col19)"     {{0x400988 50 0x4} {0x400989 50 0x2}}}
 b {"b: w92 minors 26,27 (col19)"   {{0x40099A 92 0x08000000} {0x40099B 92 0x08000000}}}
 c {"c: all four (CERN_0)"          {{0x400988 50 0x4} {0x400989 50 0x2} {0x40099A 92 0x08000000} {0x40099B 92 0x08000000}}}
 d {"d: same four, col 44 top"      {{0x001608 50 0x4} {0x001609 50 0x2} {0x00161A 92 0x08000000} {0x00161B 92 0x08000000}}}
 e {"e: w50 minor 8 alone (col19)"  {{0x400988 50 0x4}}}
 f {"f: w92 minor 26 alone (col19)" {{0x40099A 92 0x08000000}}}
 g {"g: w50 m8 + w92 m26 (subgr 0)" {{0x400988 50 0x4} {0x40099A 92 0x08000000}}}
}
for {set r 1} {$r <= $REPS} {incr r} {
  board_up; after 3000
  puts "--- rep $r (fresh board, bit=[file tail $BIT])"
  foreach k $CASES { trial [lindex $T($k) 0] [lindex $T($k) 1] }
  puts "final: [livestr [live]] [recword]"
}
board_up; puts "left: [recword]"
