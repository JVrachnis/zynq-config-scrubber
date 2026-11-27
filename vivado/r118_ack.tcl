# r118_ack.tcl far word bit      env HBIT = bitstream      (Rev. 1.18 first light, 2026-11-25)
# One WD_UNRECOVERABLE bit (from wd_test.tcl): is wd_unrecoverable (CAPFLAGS b14) latched until the acknowledge, quiet
# while latched, and does the acknowledge (CTRL b14) re-arm the watchdog (WD_NOTES 2.4)?
#   plant (plain) -> poll 20 s: fire times, time of the flag (host upper bounds), sweep counter, init, init_drops
#   -> expected 3 fires, flag ~10.7 s after the stall, no fire after it, heartbeat still, init 1, drops 0
#   sf_ack -> flag 0 at the next read; poll 16 s: expected 3 more fires, the flag again ~10.7 s after the ack.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header r118_ack {*}$argv
lassign $argv F W B; set F [expr {$F}]
board_up; after 2500
puts "pre: axi={[axi_sane]} scan=[scan_rate 40] canary=[canary_ok] [wdinfo]"
proc watch {secs tag} { global fires lastf
  set t0 [clock milliseconds]; set ft {}; set tun -1; array set SW {}; set last ""; set nextp 0
  while {[set t [expr {[clock milliseconds] - $t0}]] < $secs * 1000} {
    set lv [live]; set f [expr {$lv & 7}]; set c [capf]
    if {$f != $lastf} { incr fires [expr {($f - $lastf) & 7}]; set lastf $f; lappend ft $t }
    if {[wdunrec $c] && $tun < 0} { set tun $t }
    set SW([sweeps $c]) 1
    set k "$fires/[wdunrec $c]"
    if {$k ne $last || $t >= $nextp} { set last $k; set nextp [expr {$t + 4000}]
      puts [format "%s t=%5d ms fires=%d unrec=%d sf=%d sweeps=%d scan=%d init=%d drops=%d holds=%s live=0x%08x" $tag $t $fires [wdunrec $c] [expr {($c >> 3) & 1}] [sweeps $c] [scan_rate 40] [init] [initdrops] [wdholds $lv] $lv] }
    after 80 }
  return [list $ft $tun [array size SW]] }
set fires 0; set lastf [wdf]
inject 0x1 $F $W [expr {1 << $B}]; after 80
lassign [watch 20 P1] ft1 tun1 nsw1; set f1 $fires
puts "P1: fires=$f1 fire_ms_ub={$ft1} unrec_ms_ub=$tun1 sweep_values_seen=$nsw1 [wdinfo]"
sf_ack; after 20; set u_ack [wdunrec]
puts "ack: unrec right after CTRL b14 = $u_ack [wdinfo]"
lassign [watch 16 P2] ft2 tun2 nsw2; set f2 [expr {$fires - $f1}]
puts "P2: fires_after_ack=$f2 fire_ms_ub={$ft2} unrec_ms_ub=$tun2 sweep_values_seen=$nsw2 [wdinfo]"
set ok [expr {$f1 == 3 && $tun1 > 0 && $nsw1 == 1 && $u_ack == 0 && $f2 == 3 && $tun2 > 0 && [init] && [initdrops] == 0}]
puts "=== R118_ACK far=[format 0x%06X $F] w$W b$B fires=$f1 unrec_ms_ub=$tun1 heartbeat_values=$nsw1 ack_clears=[expr {!$u_ack}] fires_after_ack=$f2 unrec_again_ms_ub=$tun2 init=[init] drops=[initdrops] verdict=[expr {$ok ? {ACK_OK} : {ACK_NOT_AS_EXPECTED}}] ==="
