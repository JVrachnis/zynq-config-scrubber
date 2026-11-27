# campaign_conc.tcl [reps] - concurrency-capacity cases A..H (FINDINGS 14) on the verdict layer.
# 2026-11-23: every case goes through vl_event - pre-image, per-frame LANDING check,
# release, 6 s watch, per-frame readback restore, scan-alive, raw counter quiet. A case
# whose frames did not all land is NOTLANDED and says nothing about capacity (the
# September "A: N=16 all corrected" had 7 of 16 frames seen planted). Columns 19-24 are
# gone from the sets (guard). `skipped` (mark-and-skip, Rev >= 1.13) fails a case.
# Each case runs reps times (default 3); geometry: subgroup = minor mod S (S from argv 1, default 2).
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header campaign_conc {*}$argv
board_up
after 2500
set REPS [expr {[llength $argv] ? [lindex $argv 0] : 3}]
set S    [expr {[llength $argv] > 1 ? [lindex $argv 1] : 2}]
proc far {col minor} { return [expr {($col<<7) | $minor}] }
set cols {36 40 44 48 52 26 38 50 18 25 27 35 37 41 43 45}
set CASES {}
foreach N {1 2 4 8 12 16} { set s {}; for {set i 0} {$i<$N} {incr i} { lappend s [list [far [lindex $cols $i] [expr {4+$i}]] [expr {10+$i}] 0x8] }
  lappend CASES [list "A_N${N}_independent" $s corrected] }
lappend CASES [list "B_2singles_col40_subgroups01"   [list [list [far 40 4] 10 0x8] [list [far 40 5] 11 0x8]] corrected]
lappend CASES [list "C_2singles_col40_same_subgroup" [list [list [far 40 4] 10 0x8] [list [far 40 [expr {4+$S}]] 11 0x8]] corrected]
lappend CASES [list "D_1adj2_col44"                  [list [list [far 44 4] 10 0x18]] corrected]
lappend CASES [list "F_2adj2_col44_subgroups01"      [list [list [far 44 4] 10 0x18] [list [far 44 5] 11 0x18]] corrected]
lappend CASES [list "E_2adj2_col44_SAME_subgroup"    [list [list [far 44 4] 10 0x18] [list [far 44 [expr {4+$S}]] 11 0x18]] failed]
lappend CASES [list "Ep_adj2+single_same_subgroup"   [list [list [far 44 4] 10 0x18] [list [far 44 [expr {4+$S}]] 11 0x8]] corrected]
lappend CASES [list "H_8adj2_8columns"               [list [list [far 36 4] 10 0x18] [list [far 40 4] 10 0x18] [list [far 48 4] 10 0x18] [list [far 52 4] 10 0x18] [list [far 26 4] 10 0x18] [list [far 38 4] 10 0x18] [list [far 50 4] 10 0x18] [list [far 18 4] 10 0x18]] corrected]
vl_event_header
puts "CONC,case,rep,expected,verdict,as_expected"
array set T {}
foreach c $CASES { lassign $c name ups exp
  for {set r 1} {$r <= $REPS} {incr r} {
    set d [vl_event $ups]; vl_event_row $name [llength $ups] $d; vl_tally T $d
    set v [dict get $d verdict]
    puts "CONC,$name,$r,$exp,$v,[expr {$v in {CORRECTED FAILED} ? ([string tolower $v] eq $exp) : "-"}]"
    vl_recover_if $d } }
vl_summary "campaign_conc S=$S" T
puts "final: [recword]  live: [livestr [live]]"
