# sup_block.tcl N LIST WINDOW_MS SEED START          env HBIT = bitstream      (r117d run, 2026-11-24)
# = vivado/selfupset_sup.tcl (three-arm supervised self-upset on the lib.tcl verdict layer, fresh board
# before every trial, arms interleaved essential:control:sham:ctrl = 6:2:1:1 from a seeded shuffle of
# LIST) with two additions for the unattended run:
#   START  resume index: the first START trials of the SAME sequence are skipped without touching the
#          board (slot / target bookkeeping only), so blocks concatenate to exactly the sequence
#          selfupset_sup.tcl N LIST WINDOW 1 SEED would have run; the VLS idx column is the global index
#   the block ENDS after the first fatal trial (DEAD / BLIND / ALIVE_UNHEALED / any *_FP*), after the
#          usual vl_sup_recover, so that the shell (steps/s5_selfupset.sh) can take a reprogram +
#          whole-device JTAG baseline before the next trial.
# Last line:  BLOCK start=<START> end=<n> stop=<none|verdict>
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
lassign $argv N LIST WIN seed START
set FRESH 1
vl_header sup_block {*}$argv
if {$LIST eq "" || ![file exists $LIST]} { error "sup_block: need a target list from selfupset_ebd.py (argv 2)" }
set fh [open $LIST]; set E {}; set C {}; set listsha ""
while {[gets $fh line] >= 0} {
  if {[string match "#*" $line]} { regexp {bit_sha256=(\w+)} $line -> listsha; continue }
  lassign $line far word bit kind cls
  if {$kind eq "ebd1"} { lappend E [list $far $word $bit $kind $cls] } elseif {$kind eq "ebd0"} { lappend C [list $far $word $bit $kind $cls] } }
close $fh
set bitsha [lindex [exec sha256sum $BIT] 0]
puts "# list $LIST: [llength $E] essential, [llength $C] control targets; list bit_sha256=[string range $listsha 0 15] board bit_sha256=[string range $bitsha 0 15]"
if {$listsha ne $bitsha} { error "sup_block: the list was built for another bitstream ($listsha != $bitsha)" }
proc shuffled {L} { global seed; set S {}
  foreach x $L { set seed [expr {($seed * 1103515245 + 12345) & 0x7FFFFFFF}]; lappend S [list $seed $x] }
  set o {}; foreach p [lsort -integer -index 0 $S] { lappend o [lindex $p 1] }; return $o }
set E [shuffled $E]; set C [shuffled $C]
board_up
after 2500
vl_sup_header
set n 0; set ie 0; set ic 0; array set T {}; array set A {}; set stop none; set first 1
while {$n < $START} { set slot [expr {$n % 10}]
  if {$slot in {3 7}} { incr ic } elseif {$slot ni {5 9}} { incr ie }
  incr n }
while {$n < $N} {
  set slot [expr {$n % 10}]
  if {$slot in {3 7}}  { set t [lindex $C $ic]; incr ic; set arm inj;  set kind control
  } elseif {$slot == 5} { set t [lindex $E $ie]; set arm sham; set kind sham
  } elseif {$slot == 9} { set t [lindex $E $ie]; set arm ctrl; set kind ctrl
  } else                { set t [lindex $E $ie]; incr ie; set arm inj; set kind essential }
  if {$t eq ""} break
  lassign $t far w b k0 cls
  if {$FRESH && !$first && !$::VL(reprog)} { board_up; after 2500 }
  set first 0
  set d [vl_sup_trial $far $w $b -arm $arm -window $WIN]
  dict set d far $far; dict set d word $w; dict set d bit $b; dict set d kind $kind; dict set d class $cls
  set rec -; set v [dict get $d verdict]
  if {$v ni {ALIVE_HEALED SHAM_OK CTRL_OK NOTLANDED REFUSED}} { set rec [vl_sup_recover] }
  dict set d recover_ms $rec
  incr n; vl_sup_row $n $d; vl_tally T $d
  set key "$kind:$v"; if {![info exists A($key)]} { set A($key) 0 }; incr A($key)
  if {$v in {DEAD BLIND ALIVE_UNHEALED} || [string match *_FP* $v]} { set stop $v; break }
}
vl_summary "SUPERVISED block window=$WIN fresh=$FRESH start=$START" T
foreach kind {essential control sham ctrl} { set tot 0; set s {}
  foreach k [lsort [array names A "$kind:*"]] { incr tot $A($k); lappend s "[lindex [split $k :] 1]=$A($k)" }
  if {$tot} { puts [format "arm %-9s n=%-4d %s" $kind $tot [join $s {  }]] } }
puts "final: [recword] [livestr [live]]"
puts "BLOCK start=$START end=$n stop=$stop"
