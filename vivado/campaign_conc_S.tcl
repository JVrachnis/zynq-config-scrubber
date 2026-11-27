# campaign_conc_S.tcl S [reps] - capacity vs S on the verdict layer (2026-11-23).
#   k even-multiplicity frames in one column, k = 1..S+1, distinct subgroups (minor mod S);
#   two in the same subgroup; S per column across 4 columns; N singles.
# Every case through vl_event: per-frame landing + restore by readback, scan-alive, raw
# quiet, `skipped` in the verdict (the September script had no planted column at all and
# under-counted on Rev >= 1.13, where mark-and-skip hides the captures it counted).
# A NOTLANDED case is not a capacity result. Default 3 repeats per case.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header campaign_conc_S {*}$argv
board_up
after 2500
set S    [expr {[llength $argv] ? [lindex $argv 0] : 2}]
set REPS [expr {[llength $argv] > 1 ? [lindex $argv 1] : 3}]
proc far {col minor} { return [expr {($col<<7) | $minor}] }
set cols {36 40 44 48 52 26 38 50 18 25 27 35 37 41 43 45}
set CASES {}
foreach N {4 16} { set s {}; for {set i 0} {$i<$N} {incr i} { lappend s [list [far [lindex $cols $i] [expr {4+$i}]] [expr {10+$i}] 0x8] }
  lappend CASES [list "singles_${N}_cols" $s corrected] }
for {set k 1} {$k <= $S+1} {incr k} {
  set s {}; for {set i 0} {$i<$k} {incr i} { lappend s [list [far 44 [expr {4+$i}]] [expr {10+$i}] 0x18] }
  lappend CASES [list "adj2_x${k}_col44_distinct_subgroups" $s [expr {$k <= $S ? "corrected" : "failed"}]] }
lappend CASES [list "adj2_x2_col44_same_subgroup" [list [list [far 44 4] 10 0x18] [list [far 44 [expr {4+$S}]] 11 0x18]] failed]
set s {}; foreach c {36 40 48 52} { for {set i 0} {$i<$S} {incr i} { lappend s [list [far $c [expr {4+$i}]] [expr {10+$i}] 0x18] } }
lappend CASES [list "adj2_S_per_col_x4cols" $s corrected]
vl_event_header
puts "CONC,config,case,rep,expected,verdict,as_expected"
array set T {}
foreach c $CASES { lassign $c name ups exp
  for {set r 1} {$r <= $REPS} {incr r} {
    set d [vl_event $ups]; vl_event_row $name [llength $ups] $d; vl_tally T $d
    set v [dict get $d verdict]
    puts "CONC,S=$S,$name,$r,$exp,$v,[expr {$v in {CORRECTED FAILED} ? ([string tolower $v] eq $exp) : "-"}]"
    vl_recover_if $d } }
vl_summary "campaign_conc_S S=$S" T
puts "final: [livestr [live]]  [recword]"
