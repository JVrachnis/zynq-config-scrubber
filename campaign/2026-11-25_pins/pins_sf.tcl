# pins_sf.tcl far word bit    env HBIT    - one WD_UNRECOVERABLE bit: does SELF_FAULT reach EMIO bit 1, is it the same
# event as CAPFLAGS b14, does it stay until the acknowledge (CTRL b14), clear on it, and come again (watchdog re-armed)?
# Per poll: pin, CAPFLAGS, pin (the flag is "the same event" if no poll shows pin_before = pin_after != (b14 | b3)).
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header pins_sf {*}$argv
lassign $argv F W B; set F [expr {$F}]
proc irq61 {} { set v -1; catch { set v [expr {([::_mrd -force -value 0xF8F01204] >> 29) & 1}] }; return $v }   ;# GIC ICDISPR1 b29 = SPI 61 pending (IRQ_F2P[0])
board_up; after 2500
puts "PINS_INIT [pins_init]"; after 30
puts "pre: axi={[axi_sane]} scan=[scan_rate 40] canary=[canary_ok] check={[pins_check]} irq61_pending=[irq61] [wdinfo]"
proc watch {secs tag} { global fires lastf mism
  set t0 [clock milliseconds]; set ft {}; set tun -1; set tpin -1; set thb -1; set last ""; set nextp 0
  while {[set t [expr {[clock milliseconds] - $t0}]] < $secs * 1000} {
    set p1 [pins_sf]; set c [capf]; set p2 [pins_sf]; set flag [expr {[wdunrec $c] | (($c >> 3) & 1)}]; set tp [expr {[clock milliseconds] - $t0}]
    if {$p1 == $p2 && $p1 != $flag} { incr mism; puts "$tag MISMATCH t=$tp pin=$p1 capflags_b14|b3=$flag capf=[format 0x%08X $c]" }
    if {$p2 && $tpin < 0} { set tpin $tp }
    if {$flag && $tun < 0} { set tun $tp }
    if {$thb < 0 && ![pins_alive]} { set thb [expr {[clock milliseconds] - $t0}] }
    set lv [live]; set f [expr {$lv & 7}]
    if {$f != $lastf} { incr fires [expr {($f - $lastf) & 7}]; set lastf $f; lappend ft $t }
    set k "$fires/$flag/$p2"
    if {$k ne $last || $t >= $nextp} { set last $k; set nextp [expr {$t + 4000}]
      puts [format "%s t=%5d ms fires=%d unrec=%d sf_b3=%d PIN_SF=%d pin_hb_alive=%d irq61=%d sweeps=%d scan=%d holds=%s live=0x%08x" $tag $t $fires [wdunrec $c] [expr {($c >> 3) & 1}] $p2 [pins_alive] [irq61] [sweeps $c] [scan_rate 40] [wdholds $lv] $lv] }
    after 40 }
  return [list $ft $tun $tpin $thb] }
set fires 0; set lastf [wdf]; set mism 0
inject 0x1 $F $W [expr {1 << $B}]; after 80
lassign [watch 20 P1] ft1 tun1 tpin1 thb1; set f1 $fires
set s [pins_sample 3000]; after 2000; set s2 [pins_sample 3000]
puts "P1: fires=$f1 fire_ms_ub={$ft1} capflags_flag_ms_ub=$tun1 PIN_SF_ms_ub=$tpin1 pin_hb_dead_ms_ub=$thb1 mismatches=$mism irq61=[irq61]"
puts "LATCHED: 2 x 3000 reads 2 s apart: SELF_FAULT pin 1 in [dict get $s sfn] and [dict get $s2 sfn] of 3000; heartbeat levels {[dict get $s hb0] [dict get $s hb1]} {[dict get $s2 hb0] [dict get $s2 hb1]} [wdinfo]"
set held [expr {[dict get $s sfn] == 3000 && [dict get $s2 sfn] == 3000}]
sf_ack; set pa [pins_sf]; set ua [wdunrec]; set pa2 [pins_sf]
puts "ACK (CTRL b14): PIN_SF right after = $pa / $pa2, CAPFLAGS b14 = $ua, irq61=[irq61] [wdinfo]"
lassign [watch 16 P2] ft2 tun2 tpin2 thb2; set f2 [expr {$fires - $f1}]
puts "P2: fires_after_ack=$f2 fire_ms_ub={$ft2} capflags_flag_ms_ub=$tun2 PIN_SF_ms_ub=$tpin2 mismatches=$mism irq61=[irq61]"
set ok [expr {$tpin1 > 0 && $tun1 > 0 && $mism == 0 && $held && $pa == 0 && $pa2 == 0 && $ua == 0 && $tpin2 > 0 && $thb1 >= 0 && $thb1 < $tpin1}]
puts "=== PINS_SF far=[format 0x%06X $F] w$W b$B fires=$f1 PIN_SF_ms_ub=$tpin1 capflags_ms_ub=$tun1 hb_dead_ms_ub=$thb1 mismatches=$mism held=$held pin_after_ack=$pa fires_after_ack=$f2 PIN_SF_again_ms_ub=$tpin2 verdict=[expr {$ok ? {PIN_SF_OK} : {PIN_SF_NOT_AS_EXPECTED}}] ==="
