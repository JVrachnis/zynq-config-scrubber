# pe_hold.tcl CASE:SECS ...      env HBIT (r118e_test)                                         (2026-11-25, 4e)
# Can a SLOW HOST drive the scrubber into wd_unrecoverable through the injector request?  One fresh board per case.
#   A:S   request only: CTRL 0x3 (enable + request) held S s, then 0x1 (no start ever)
#   B:S   request held S s, THEN start (0x7, mask 0 at the canary frame) after the hold, 30 ms, release: the host that
#         stalls inside lib.tcl inject between "request" and "start" and wakes up after the watchdog revoked it
#   C:S   a complete mask-0 injection (request, 20 ms, start, 30 ms) and the request left up S s, then release: the
#         host that stalls between "start" and "release"
#   R:S:K K holds of S s each, released and re-requested with the shortest gap the host can make (two writes)
# Per poll (~250 ms): fires (live b2:0, mod 8), unrec (CAPFLAGS b14), sf_b3, SELF_FAULT pin, heartbeat pin alive,
# sweeps, holds (wdholds: inj_req / inj_grant / inj_REVOKED), scan rate. Lines HOLD ... on every change + every 5 s;
# HRES per case. After the release: 20 s of observation, then canary.
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header pe_hold {*}$argv
lassign $::VL(canary) CF CW CB
proc obs {secs tag} { global fires lastf tf tun
  set t0 [clock milliseconds]; set last ""; set nextp 0
  while {[set t [expr {[clock milliseconds] - $t0}]] < $secs * 1000} {
    set c [capf]; set l [live]; set f [expr {$l & 7}]
    if {$f != $lastf} { incr fires [expr {($f - $lastf) & 7}]; set lastf $f; lappend tf "$tag@$t" }
    set u [wdunrec $c]; if {$u && $tun eq ""} { set tun "$tag@$t" }
    set h [wdholds $l]; set sp [pins_sf]; set k "$fires/$u/$sp/$h"
    if {$k ne $last || $t >= $nextp} { set last $k; set nextp [expr {$t + 5000}]
      puts [format "HOLD %s t=%6d fires=%d unrec=%d sf_b3=%d PIN_SF=%d hb_alive=%d sweeps=%d scan=%d holds=%s ctrl=0x%X" \
        $tag $t $fires $u [expr {($c >> 3) & 1}] $sp [pins_alive] [sweeps $c] [scan_rate 20] $h [mrd -force -value 0x43C0000C]] }
    after 200 } }
foreach cs $argv {
  lassign [split $cs :] C S K; if {$K eq ""} { set K 1 }
  board_up; after 2500; pins_init; after 30
  set fires 0; set lastf [wdf]; set tf {}; set tun ""
  puts "HPRE $cs axi={[axi_sane]} scan=[scan_rate 40] canary=[canary_ok] pins={[pins_check]} [wdinfo]"
  set lastf [wdf]
  mwr -force 0x43C00000 $CF; mwr -force 0x43C00004 $CW; mwr -force 0x43C00008 0
  ctrl 0x1; after 3
  set t0 [clock milliseconds]
  switch $C {
    A { ctrl 0x3; obs $S A_hold; ctrl 0x1 }
    B { ctrl 0x3; obs $S B_hold; ctrl 0x7; after 30; ctrl 0x1 }
    C { ctrl 0x3; after 20; ctrl 0x7; after 30; ctrl 0x3; obs $S C_hold; ctrl 0x1 }
    R { for {set i 0} {$i < $K} {incr i} { ctrl 0x3; obs $S R_hold$i; ctrl 0x1 } }
  }
  set th [expr {[clock milliseconds] - $t0}]
  obs 20 ${C}_after
  set can [canary_ok]
  puts "HRES $cs held_ms=$th fires=$fires fire_t={$tf} unrec_t={$tun} end_pin_sf=[pins_sf] hb_alive=[pins_alive] canary_after=$can [wdinfo] load=[lindex [exec cat /proc/loadavg] 0]"
}
puts "HOLD_DONE"
