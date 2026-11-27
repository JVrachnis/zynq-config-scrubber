# replay.tcl S [maxEvents] [start] [land rb|raw] [mode frozen|plain] [eventfile|-] [rb full|words]
# Beam-event replay on the lib.tcl verdict layer (2026-11-23).
# Each event: pre-image of every frame, planted under HOLD_CORRECTION (one hand-off per
# upset), LANDING CHECKED PER FRAME, released, watched 6 s, then every frame read back.
# Classes (one per event, column `verdict`):
#   VOID        AXI insane / JTAG recovery / dirty baseline / scan dead before the event
#   REFUSED     a frame of the event is refused by the injector guard - nothing planted
#   NOTLANDED   at least one frame did not land (partial k/n, masked bit, failed hand-off)
#   CORRECTED   all frames landed AND none re-captured late, not skipped, handler < 50 % busy,
#               raw ECC counter quiet, scan alive, EVERY frame identical to its pre-image
#   FAILED      all frames landed and any of the above does not hold
# Only CORRECTED / FAILED events enter "corrected x of y" and the model agreement.
# The September replay.tcl had no landing check: planting was observed in 20 of 955
# events (seen_held), 198 of 655 listed events sit in guarded columns (gen_replay --audit).
#   land rb  : landing by injector readback under HOLD (also valid for ECC-invisible
#              patterns; puts readbacks between planting and release)
#   land raw : landing from hardware counters only (dirty_count), nothing between
#              planting and release - use it to check that the readbacks do not change the outcome
# Default event file: replay_events_S<S>_p.tcl (plantable re-target, gen_replay.py --retarget).
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
set S     [lindex $argv 0]
set MAXN  [expr {[llength $argv] > 1 ? [lindex $argv 1] : 100000}]
set START [expr {[llength $argv] > 2 ? [lindex $argv 2] : 1}]
set LAND  [expr {[llength $argv] > 3 ? [lindex $argv 3] : "rb"}]
set MODE  [expr {[llength $argv] > 4 ? [lindex $argv 4] : "plain"}]   ;# 2026-11-24: was frozen (lib.tcl vl_event note)
set EVF   [expr {[llength $argv] > 5 && [lindex $argv 5] ne "-" ? [lindex $argv 5] : "/home/jvra/Unipi/fpgaMaster/vivado/replay_events_S${S}_p.tcl"}]
set RBM   [expr {[llength $argv] > 6 ? [lindex $argv 6] : "full"}]   ;# full | words (injector readback width)
vl_header replay {*}$argv
source $EVF
puts "# events: $EVF ([llength $EVENTS]) sha256=[string range [lindex [exec sha256sum $EVF] 0] 0 15] land=$LAND mode=$MODE rb=$RBM"
board_up
after 4000
vl_event_header
puts "RPL,idx,name,pred,verdict,obs,agree"
set i 0; set n 0; array set T {}; set agree 0; set nplanted 0; set ncorr 0
foreach ev $EVENTS {
  incr i; if {$i < $START} continue; if {$i > $MAXN} break
  set name [lindex $ev 0]; set ups [lrange $ev 1 end]
  set pred -; regexp {_p(\d)} $name -> pred
  set d [vl_event $ups -land $LAND -mode $MODE -rb $RBM]
  vl_event_row $name [llength $ups] $d; vl_tally T $d; incr n
  set v [dict get $d verdict]; set obs -; set ag -
  if {$v in {CORRECTED FAILED}} { incr nplanted; set obs [expr {$v eq "CORRECTED"}]; incr ncorr $obs
    if {$pred ne "-"} { set ag [expr {$obs == $pred}]; incr agree $ag } }
  puts "RPL,$i,$name,$pred,$v,$obs,$ag"
  vl_recover_if $d
  if {$n % 25 == 0} { puts "# $n events: planted $nplanted, corrected $ncorr, model agreement $agree/$nplanted, [recword]" }
}
vl_summary "REPLAY S=$S land=$LAND mode=$MODE" T
puts [format "=== REPLAY S=%s: %d events; fully planted %d (%.0f %%); of those corrected %d, failed %d; model agreement %d/%d (planted events only) ===" \
  $S $n $nplanted [expr {$n ? 100.0 * $nplanted / $n : 0}] $ncorr [expr {$nplanted - $ncorr}] $agree $nplanted]
puts "final: [livestr [live]]  [recword]"
