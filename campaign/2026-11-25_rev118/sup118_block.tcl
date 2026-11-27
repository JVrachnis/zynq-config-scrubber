# sup118_block.tcl N LIST WINDOW_MS SEED START         env HBIT = bitstream      (Rev. 1.18 first light, 2026-11-25)
# = campaign/2026-11-24_r117d_run/sup_block.tcl plus, after every fatal trial and BEFORE the recovery reprogram,
# a pins-only observation (line PINOBS): what would a PS supervisor see that reads only SELF_FAULT
# (= CAPFLAGS b3 hit-storm self-fault OR b14 wd_unrecoverable) and HEARTBEAT (= CAPFLAGS b15, LSB of the sweep counter)?
#   hb_static_at_alarm  24 fast reads of the sweep counter right after the host alarm all equal (heartbeat stopped;
#                       a healthy scan changes it every 3.3 ms, a read takes longer than that)
#   unrec/sf at alarm, then the board is only observed: fire times, time of wd_unrecoverable / self_fault, scan back
#   (all ms after the injection, host upper bounds). Observation: 13.5 s after a DEAD (escalation of a scan-loop hang
#   is due 10.7 s after the stall), 46 s if the stall holds an episode, 90 s if it holds the injector lines; 3 s else.
# (original header follows)
# sup_block.tcl N LIST WINDOW_MS SEED START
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
# env SUP_NOCONTROL=1: the two true-control slots (3, 7) of every ten take essential targets too (arms 8:0:1:1)
set NOCTL [expr {[info exists ::env(SUP_NOCONTROL)] && $::env(SUP_NOCONTROL) eq "1"}]
vl_header sup118_block {*}$argv
if {$LIST eq "" || ![file exists $LIST]} { error "sup118_block: need a target list from selfupset_ebd.py (argv 2)" }
set fh [open $LIST]; set E {}; set C {}; set listsha ""
while {[gets $fh line] >= 0} {
  if {[string match "#*" $line]} { regexp {bit_sha256=(\w+)} $line -> listsha; continue }
  lassign $line far word bit kind cls
  if {$kind eq "ebd1"} { lappend E [list $far $word $bit $kind $cls] } elseif {$kind eq "ebd0"} { lappend C [list $far $word $bit $kind $cls] } }
close $fh
set bitsha [lindex [exec sha256sum $BIT] 0]
puts "# list $LIST: [llength $E] essential, [llength $C] control targets; list bit_sha256=[string range $listsha 0 15] board bit_sha256=[string range $bitsha 0 15]"
if {$listsha ne $bitsha} { error "sup118_block: the list was built for another bitstream ($listsha != $bitsha)" }
# heartbeat sample: 24 fast reads of the sweep counter (CAPFLAGS 18:15). Returns "<distinct>/24@<ms>ms": 1 distinct value =
# the heartbeat is still; a healthy scan gives many values (line HBREF at the start of every block is the reference).
proc hb_static {} { array set V {}; set t [clock milliseconds]; for {set i 0} {$i < 24} {incr i} { set V([sweeps]) 1 }
  return "[array size V]/24@[expr {[clock milliseconds] - $t}]ms" }
# the same over ~0.5 s (25 reads 20 ms apart): tells a stopped heartbeat (1 value) from a slow one (added 16:33, block >= 2)
proc hb_slow {} { array set V {}; set t [clock milliseconds]; for {set i 0} {$i < 25} {incr i} { set V([sweeps]) 1; after 20 }
  return "[array size V]/25@[expr {[clock milliseconds] - $t}]ms" }
proc pin_obs {idx v alarm} {
  set t0 [clock milliseconds]; set c [capf]; set lv [live]; set hs [hb_static]; set h [wdholds $lv]; set sr0 [scan_rate 60]; set hs5 [hb_slow]
  set un0 [wdunrec $c]; set sf0 [expr {($c >> 3) & 1}]
  set win [expr {$v eq "DEAD" ? 13500 : 3000}]
  if {$v eq "DEAD" && [string match *episode* $h]} { set win 46000 }
  if {$v eq "DEAD" && [string match *inj_* $h]} { set win 90000 }
  set fires [expr {$lv & 7}]; set lastf $fires; set ft {}; if {$fires} { lappend ft "<$alarm" }
  set tun [expr {$un0 ? $alarm : -1}]; set tsf [expr {$sf0 ? $alarm : -1}]; set tb -1; set tend $win
  while {[set t [expr {[clock milliseconds] - $t0}]] < $tend} {
    set lv [live]; set f [expr {$lv & 7}]
    if {$f != $lastf} { incr fires [expr {($f - $lastf) & 7}]; set lastf $f; lappend ft [expr {$t + $alarm}] }
    set c [capf]
    if {[wdunrec $c] && $tun < 0} { set tun [expr {$t + $alarm}]; if {$t + 3000 < $tend} { set tend [expr {$t + 3000}] } }
    if {(($c >> 3) & 1) && $tsf < 0} { set tsf [expr {$t + $alarm}] }
    if {$v eq "DEAD" && $tb < 0 && [scan_alive 40]} { set tb [expr {$t + $alarm}]; if {$t + 3000 < $tend} { set tend [expr {$t + 3000}] } }
    after 100 }
  if {![llength $ft]} { set ft - }
  puts "PINOBS,$idx,$v,alarm_ms=$alarm,hb_at_alarm=$hs,hb500_at_alarm=$hs5,scan_at_alarm=$sr0,unrec_at_alarm=$un0,sf_at_alarm=$sf0,holds=$h,obs_ms=[expr {[clock milliseconds] - $t0}],fires=$fires,fire_ms_ub=[join $ft /],unrec_ms_ub=$tun,sf_ms_ub=$tsf,scan_back_ms_ub=$tb,hb_end=[hb_static],scan_end=[scan_alive 40],[wdinfo]" }
proc shuffled {L} { global seed; set S {}
  foreach x $L { set seed [expr {($seed * 1103515245 + 12345) & 0x7FFFFFFF}]; lappend S [list $seed $x] }
  set o {}; foreach p [lsort -integer -index 0 $S] { lappend o [lindex $p 1] }; return $o }
set E [shuffled $E]; set C [shuffled $C]
board_up
after 2500
puts "HBREF healthy board: hb=[hb_static] scan60=[scan_rate 60] [wdinfo]"
vl_sup_header
set n 0; set ie 0; set ic 0; array set T {}; array set A {}; set stop none; set first 1
while {$n < $START} { set slot [expr {$n % 10}]
  if {!$NOCTL && $slot in {3 7}} { incr ic } elseif {$slot ni {5 9}} { incr ie }
  incr n }
while {$n < $N} {
  set slot [expr {$n % 10}]
  if {!$NOCTL && $slot in {3 7}}  { set t [lindex $C $ic]; incr ic; set arm inj;  set kind control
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
  if {$v in {DEAD BLIND ALIVE_UNHEALED} || [string match *_FP* $v]} { pin_obs [expr {$n + 1}] $v [dict get $d alarm_ms_ub] }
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
