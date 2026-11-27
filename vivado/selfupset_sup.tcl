# selfupset_sup.tcl N LIST [window_ms] [fresh 0|1] [seed] [canary "far word bit"]
# Supervised self-upset, three arms, on the lib.tcl verdict layer (2026-11-23).
#   LIST   target list from selfupset_ebd.py (far word bit kind class), built from the
#          .ebd of the bitstream ON THE BOARD (the script refuses a list whose header
#          names another bitstream sha256).
#   arms   essential (kind ebd1)   one essential-bit flip
#          control   (kind ebd0)   one non-essential-bit flip in a frame the design uses
#          sham                    mask-0 read-modify-write of an essential target's frame
#          ctrl                    no injector activity
#          interleaved 6 : 2 : 1 : 1 from the list order (seeded shuffle).
# Changes against the September script (METHODS_AUDIT N3, N5, #33):
#   * the target is NEVER injected a second time (old line 51 re-flipped every "alive"
#     target unobserved and blamed the outcome on the next one)
#   * observation window 6000 ms by default: above the slowest alarm seen (4.6 s) and
#     above the watchdog timeout (2.68 s; the watchdog is absent from the September
#     bitstreams - counter range bug - so no watchdog recovery can appear there)
#   * fresh board before every trial by default (fresh=1), canary must pass first
#   * sham and control arms give the false-alarm baseline of the monitor + canaries
#   * alive targets are read back: ALIVE_HEALED vs ALIVE_UNHEALED; NOTLANDED is a class
#   * n is counted, not the loop index; alarm_ms_ub is a host poll-grid upper bound
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
set N     [expr {[llength $argv] > 0 ? [lindex $argv 0] : 200}]
set LIST  [expr {[llength $argv] > 1 ? [lindex $argv 1] : ""}]
set WIN   [expr {[llength $argv] > 2 ? [lindex $argv 2] : 6000}]
set FRESH [expr {[llength $argv] > 3 ? [lindex $argv 3] : 1}]
set seed  [expr {[llength $argv] > 4 ? [lindex $argv 4] : 20261123}]
if {[llength $argv] > 5} { set ::VL(canary) [lindex $argv 5] }
vl_header selfupset_sup {*}$argv
if {$LIST eq "" || ![file exists $LIST]} { error "selfupset_sup: need a target list from selfupset_ebd.py (argv 2)" }
set fh [open $LIST]; set E {}; set C {}; set listsha ""
while {[gets $fh line] >= 0} {
  if {[string match "#*" $line]} { regexp {bit_sha256=(\w+)} $line -> listsha; continue }
  lassign $line far word bit kind cls
  if {$kind eq "ebd1"} { lappend E [list $far $word $bit $kind $cls] } elseif {$kind eq "ebd0"} { lappend C [list $far $word $bit $kind $cls] } }
close $fh
set bitsha [lindex [exec sha256sum $BIT] 0]
puts "# list $LIST: [llength $E] essential, [llength $C] control targets; list bit_sha256=[string range $listsha 0 15] board bit_sha256=[string range $bitsha 0 15]"
if {$listsha ne $bitsha} { error "selfupset_sup: the list was built for another bitstream ($listsha != $bitsha) - rebuild it with selfupset_ebd.py --bit $BIT" }
proc shuffled {L} { global seed; set S {}
  foreach x $L { set seed [expr {($seed * 1103515245 + 12345) & 0x7FFFFFFF}]; lappend S [list $seed $x] }
  set o {}; foreach p [lsort -integer -index 0 $S] { lappend o [lindex $p 1] }; return $o }
set E [shuffled $E]; set C [shuffled $C]
board_up
after 2500
vl_sup_header
set n 0; set ie 0; set ic 0; array set T {}; array set A {}
while {$n < $N} {
  set slot [expr {$n % 10}]
  if {$slot in {3 7}}  { set t [lindex $C $ic]; incr ic; set arm inj;  set kind control
  } elseif {$slot == 5} { set t [lindex $E $ie]; set arm sham; set kind sham
  } elseif {$slot == 9} { set t [lindex $E $ie]; set arm ctrl; set kind ctrl
  } else                { set t [lindex $E $ie]; incr ie; set arm inj; set kind essential }
  if {$t eq ""} break
  lassign $t far w b k0 cls
  if {$FRESH && $n > 0 && !$::VL(reprog)} { board_up; after 2500 }
  set d [vl_sup_trial $far $w $b -arm $arm -window $WIN]
  dict set d far $far; dict set d word $w; dict set d bit $b; dict set d kind $kind; dict set d class $cls
  set rec -; set v [dict get $d verdict]
  if {$v ni {ALIVE_HEALED SHAM_OK CTRL_OK NOTLANDED REFUSED}} { set rec [vl_sup_recover] }
  dict set d recover_ms $rec
  incr n; vl_sup_row $n $d; vl_tally T $d
  set key "$kind:$v"; if {![info exists A($key)]} { set A($key) 0 }; incr A($key)
}
vl_summary "SUPERVISED window=$WIN fresh=$FRESH" T
foreach kind {essential control sham ctrl} { set tot 0; set s {}
  foreach k [lsort [array names A "$kind:*"]] { incr tot $A($k); lappend s "[lindex [split $k :] 1]=$A($k)" }
  if {$tot} { puts [format "arm %-9s n=%-4d %s" $kind $tot [join $s {  }]] } }
puts "trials run: $n (counted)   final: [recword] [livestr [live]]"
