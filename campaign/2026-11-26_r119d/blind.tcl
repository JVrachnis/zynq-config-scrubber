# blind.tcl N CANARY(on|off) CFAR CWORD CBIT WIN_MS tgt1 [tgt2 ...]   tgt = FAR:WORD:BIT     env HBIT   (2026-11-26)
# Stage 3 item 3 (discriminating half of the blind-class catch) and its re-screen. Per target, N trials; per trial a
# fresh board, the fabric canary ON (target CFAR/CWORD/CBIT, >= 2 passes first) or OFF, ONE bit planted PLAIN through
# the AXI injector, then a poll every ~40 ms for WIN_MS of: the two EMIO pins (SELF_FAULT, heartbeat), skip_active
# (live b3), and with the canary ON its page 0 (fail, last verdict; every verdict change is printed). Canary ON: the
# watch ends 300 ms after both the SF pin and canary_fail are seen. AFTER the window (never during it - it is a second
# upset): the host canary (0x401A84 w20 b3 injected, capture expected within 300 ms) = is the scrubber really blind?
# Lines: BLIND <tgt> <i> pre ... / BLIND <tgt> <i> t=... verdict=... / BLINDRES <tgt> <i> key=value ...
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header blind {*}$argv
set argv [lassign $argv N CAN CFAR CWORD CBIT WIN]
foreach tg $argv { lassign [split $tg :] FAR WORD TBIT
 for {set i 1} {$i <= $N} {incr i} {
  board_up; after 2500; pins_init; after 30
  set pre "canary=off"
  if {$CAN eq "on"} {
    canary target $CFAR $CWORD $CBIT; canary on
    set tw [clock milliseconds]
    while {[canary status passes] < 2 && [clock milliseconds] - $tw < 6000} { after 200 }
    set pre "canary=on [canary_brief]" }
  lassign [pins_check] al a sf
  puts "BLIND $tg $i pre: $pre pin_sf=$sf hb_alive=$a [livestr [live]] [wdinfo] load=[lindex [exec cat /proc/loadavg] 0]"
  set ti [clock milliseconds]; inject 0x1 $FAR $WORD [expr {1 << $TBIT}]; set rj [rejflags]
  set t0 [clock milliseconds]; set tinj [expr {$t0 - $ti}]
  set tsf -1; set tfail -1; set tskip -1; set last ""; set hbdead 0; set nchk 0; set sfsrc -; set cansf -
  while {[set t [expr {[clock milliseconds] - $t0}]] < $WIN} {
    lassign [pins_check] al a sf; incr nchk; if {!$a} { incr hbdead }
    set l [live]; set sk [expr {($l >> 3) & 1}]
    if {$sf && $tsf < 0} { set tsf $t; set sfsrc [sf_source]; set cansf [canary_brief] }
    if {$sk && $tskip < 0} { set tskip $t }
    if {$CAN eq "on"} { set p0 [canpage 0]; set fl [expr {($p0 >> 4) & 1}]; set v [lindex $::CANARY_VERDICT [expr {($p0 >> 12) & 0xF}]]
      if {$fl && $tfail < 0} { set tfail $t }
      if {$v ne $last} { set last $v; puts "BLIND $tg $i t=$t verdict=$v misses=[expr {($p0 >> 8) & 0xF}] fail=$fl pin_sf=$sf skip=$sk" } }
    if {$tsf >= 0 && ($CAN ne "on" || $tfail >= 0) && $t > $tsf + 300} break
    after 40 }
  set obs [expr {[clock milliseconds] - $t0}]
  set c [capf]; set l [live]; set cend [canary_brief]; set send [sf_source]
  if {$CAN eq "on"} { canary off }
  set hc [canary_ok]
  puts [format "BLINDRES %s %d canary=%s rej=%d inj_ms=%d obs_ms=%d sf_ms_ub=%d fail_ms_ub=%d skip_ms_ub=%d hb_dead=%d/%d sf_src=%s can_sf=%s sf_src_end=%s can_end=%s host_canary_after=%d capf=0x%08X live=0x%08X {%s} %s load=%s" \
    $tg $i $CAN $rj $tinj $obs $tsf $tfail $tskip $hbdead $nchk $sfsrc $cansf $send $cend $hc $c $l [livestr $l] [wdinfo] [lindex [exec cat /proc/loadavg] 0]]
 } }
puts "BLIND_DONE canary=$CAN"
