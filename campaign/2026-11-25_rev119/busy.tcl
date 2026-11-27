# busy.tcl N CANARY(on|off) CFAR CWORD CBIT WIN_MS ev1 [ev2 ...]     env HBIT        (Rev. 1.19c, Stage 3 item 5)
# Silicon version of core_tb 14 (j) / the r118e BLIND class: per trial a fresh board, optionally the fabric canary ON
# (target CFAR/CWORD/CBIT, >= 2 passes first), then the events planted PLAIN through the AXI injector, one after the
# other (ev = FAR,WORD,MASK - e.g. two even-multiplicity frames of one subgroup = a frame reported every pass that
# the scrubber gives up on), then poll every ~50 ms for WIN_MS: SELF_FAULT pin, canary page 0 (fail / last verdict),
# skip_active, heartbeat. Lines BUSY <trial> ...; BUSYRES at the end. The board is reprogrammed by the next trial;
# the last trial is left as it is (the shell takes a JTAG readback after reprogramming).
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header busy {*}$argv
set argv [lassign $argv N CAN CFAR CWORD CBIT WIN]
set EV $argv
set res {}
for {set i 1} {$i <= $N} {incr i} {
  board_up; after 2500; pins_init; after 30
  set pre "canary=off"
  if {$CAN eq "on"} {
    canary target $CFAR $CWORD $CBIT; canary on
    set tw [clock milliseconds]
    while {[canary status passes] < 2 && [clock milliseconds] - $tw < 6000} { after 200 }
    set pre "canary=on passes=[canary status passes] last=[canary status last] fail=[canary status fail]"
  }
  lassign [pins_check] al a sf
  puts "BUSY $i pre: $pre pin_sf=$sf hb_alive=$a [livestr [live]] [wdinfo]"
  set t0 [clock milliseconds]
  foreach e $EV { lassign [split $e ,] f w m; inject 0x1 $f $w $m }
  set tinj [expr {[clock milliseconds] - $t0}]; set t0 [clock milliseconds]
  set tsf -1; set tfail -1; set tskip -1; set last ""; set hbdead 0; set nchk 0
  while {[set t [expr {[clock milliseconds] - $t0}]] < $WIN} {
    lassign [pins_check] al a sf; incr nchk; if {!$a} { incr hbdead }
    set l [live]; set sk [expr {($l >> 3) & 1}]
    if {$sf && $tsf < 0} { set tsf $t }
    if {$sk && $tskip < 0} { set tskip $t }
    if {$CAN eq "on"} { set p0 [canpage 0]; set fl [expr {($p0 >> 4) & 1}]; set v [lindex $::CANARY_VERDICT [expr {($p0 >> 12) & 0xF}]]
      if {$fl && $tfail < 0} { set tfail $t }
      if {$v ne $last} { set last $v; puts "BUSY $i t=$t verdict=$v misses=[expr {($p0 >> 8) & 0xF}] fail=$fl pin_sf=$sf skip=$sk" } }
    if {$tsf >= 0 && ($CAN ne "on" || $tfail >= 0) && $t > $tsf + 300} break
    after 40 }
  set c [capf]; set l [live]
  set cs [expr {$CAN eq "on" ? [canary_status] : "-"}]
  puts [format "BUSYRES %d canary=%s inj_ms=%d sf_ms_ub=%d fail_ms_ub=%d skip_ms_ub=%d hb_dead_checks=%d/%d capf=0x%08X live=0x%08X %s %s | %s load=%s" \
    $i $CAN $tinj $tsf $tfail $tskip $hbdead $nchk $c $l [livestr $l] [wdinfo] $cs [lindex [exec cat /proc/loadavg] 0]]
  lappend res "$i:sf=$tsf/fail=$tfail"
  if {$CAN eq "on"} { canary off }
}
puts "BUSY_DONE canary=$CAN {$res}"
