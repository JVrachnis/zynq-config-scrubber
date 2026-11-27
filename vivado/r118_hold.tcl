# r118_hold.tcl [HOLD_S 40] [PAUSE_S 60] [far word bit]      env HBIT = bitstream   (Rev. 1.18 first light, 2026-11-25)
# Directed check of the bounded injector hold-off (WD_NOTES 2.2, 3, plan B) with the 2026-09-01 hazard watched:
#  A. plant ONE single-bit upset under HOLD_CORRECTION (CTRL b6): detected every pass, not corrected.
#     Raise the injector REQUEST (CTRL b1, no start) and keep it HOLD_S seconds, HOLD_CORRECTION still on.
#     Expected: scan parked; ONE watchdog fire at the absolute limit (~21.5 s after the last pass), the request
#     revoked (CTRL b1 = 1, live b25 = 0), scan back, wd_unrecoverable 0, no second fire.
#     Golden must NOT have been re-learned with the upset present: after the fire the upset is still in the
#     frame (readback), still detected (raw counter: ~1 dirty frame per pass), and when HOLD_CORRECTION is
#     released it is corrected exactly (frame = image before the plant, raw static).
#     Verdict HOLD_OK / HOLD_FAIL(<reasons>); "relearn" in the reasons = STOP finding.
#  B. scan_pause (CTRL 0x21) PAUSE_S seconds: no fire; un-pause: scan back.
#  C. TEST builds: TEST_FREEZE (CTRL 0x81, core clock running) PAUSE_S seconds: no fire, scan back.
# Detection = the raw ECC counter (dirty_count: dirty frames per scan pass, must be exactly 1 while the upset is held).
# captures_at_far counts captures at FAR+2 (the latch address of a detection, as in lib.tcl vl_sup_trial) and is
# informational: the first version (T3_01, 2026-11-25) required captures at FAR itself, which never occur, and
# reported HOLD_FAIL(not_detected_before+relearn_not_detected_after_fire) with dirty_est = 1 throughout.
# Times are host poll figures (upper bounds).
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header r118_hold {*}$argv
set HS [expr {[llength $argv] > 0 ? [lindex $argv 0] : 40}]; set PS [expr {[llength $argv] > 1 ? [lindex $argv 1] : 60}]
set F 0x401A85; set W 22; set B 5
if {[llength $argv] > 4} { lassign [lrange $argv 2 4] F W B }; set F [expr {$F}]
board_up; after 2500
puts "pre: axi={[axi_sane]} scan=[scan_rate 40] raw_static=[raw_static 100] [guardstr] [wdinfo]"
# fire counter: live[2:0], unwrapped by the caller's polls
proc poll {secs tag} { global fires lastf
  set t0 [clock milliseconds]; set ft {}; set last ""; set tb -1; set tpark -1; set nextp 0
  while {[set t [expr {[clock milliseconds] - $t0}]] < $secs * 1000} {
    set lv [live]; set f [expr {$lv & 7}]
    if {$f != $lastf} { incr fires [expr {($f - $lastf) & 7}]; set lastf $f; lappend ft $t }
    set s [scan_rate 40]; set alive [expr {$s >= $::VL(scan_min)}]; set h [wdholds $lv]
    if {!$alive && $tpark < 0} { set tpark $t }
    if {$alive && $tpark >= 0 && $tb < 0} { set tb $t }
    set k "$fires/$alive/$h"
    if {$k ne $last || $t >= $nextp} { set last $k; set nextp [expr {$t + 5000}]
      puts [format "%s t=%5d ms fires=%d alive=%d scan=%d holds=%s unrec=%d sweeps=%d live=0x%08x" $tag $t $fires $alive $s $h [wdunrec] [sweeps] $lv] }
    after 150 }
  return [list $ft $tpark $tb] }
set fires 0; set lastf [wdf]; set bad {}
# ---- A
set img0 [readframe $F]; drain
ctrl 0x41; after 50
inject 0x41 $F $W [expr {1 << $B}]; set rj [rejflags]; after 300
set img1 [readframe $F 0x41]; set d1 [framediff $img0 $img1]; drain
set dc1 [dirty_count 300]; set h1 [hits_in [expr {$F + 2}] 400]
puts "A plant under HOLD: rej=$rj landed_diff={$d1} dirty_est=$dc1 captures_at_far=$h1 [guardstr]"
if {[llength $d1] != 1} { lappend bad not_landed }
if {[lindex $dc1 0] != 1} { lappend bad not_detected_before }
set fr0 [frames_now]
ctrl 0x43; puts "A request raised (CTRL 0x43), holding $HS s  [wdinfo]"
lassign [poll $HS A] ft tpark tb
set c [mrd -force -value 0x43C0000C]; set lv [live]
puts "A after $HS s: CTRL=[format 0x%X $c] fires=$fires fire_ms_ub={$ft} parked_ms=$tpark scan_back_ms_ub=$tb [wdinfo] [guardstr]"
if {$fires != 1} { lappend bad fires=$fires }
if {$tpark < 0} { lappend bad scan_not_parked }
if {$tb < 0} { lappend bad scan_not_back }
if {[wdholds $lv] ne "inj_REVOKED"} { lappend bad holds=[wdholds $lv] }
if {[wdunrec]} { lappend bad unrec }
if {![init]} { lappend bad init0 }
# still detected with the request standing (revoked) and HOLD on?
drain; set dc2 [dirty_count 300]; set h2 [hits_in [expr {$F + 2}] 400]
puts "A after the fire, request still standing: dirty_est=$dc2 captures_at_far=$h2"
ctrl 0x41; after 100; drain
set dc3 [dirty_count 300]; set h3 [hits_in [expr {$F + 2}] 400]
set img2 [readframe $F 0x41]; set d2 [framediff $img0 $img2]; drain
puts "A request dropped, HOLD on: dirty_est=$dc3 captures_at_far=$h3 frame_diff_vs_before={$d2} (a fresh request got the port: [expr {[llength $img2] == 101}])"
if {[llength $d2] != 1} { lappend bad upset_gone_under_hold }
if {[lindex $dc2 0] != 1 || [lindex $dc3 0] != 1} { lappend bad relearn_not_detected_after_fire }
ctrl 0x1; set t [clock milliseconds]; set cl 0
while {[clock milliseconds] - $t < 3000} { drain; if {[raw_static 150]} { set cl 1; break } }
set tc [expr {[clock milliseconds] - $t}]
set img3 [readframe $F]; set d3 [framediff $img0 $img3]; drain
puts "A HOLD released: clean=$cl after <= $tc ms, frame_diff_vs_before={$d3} [guardstr] [wdinfo]"
if {!$cl || [llength $d3]} { lappend bad relearn_not_corrected }
lassign [poll 6 A2] ft2 x y
if {$fires != 1} { lappend bad late_fires=$fires }
set g [vetoinfo]; if {[dict get $g sf] || [dict get $g veto] || [dict get $g vsticky] || [dict get $g recount] || [dict get $g fbuf]} { lappend bad guard }
puts "=== R118_HOLD A hold=$HS s far=[format 0x%06X $F] w$W b$B fires=$fires fire_ms_ub={$ft} scan_back_ms_ub=$tb unrec=[wdunrec] verdict=[expr {[llength $bad] ? "HOLD_FAIL([join $bad +])" : "HOLD_OK"}] ==="
# ---- B: scan_pause
set f0 $fires; ctrl 0x21; puts "B scan_pause (CTRL 0x21) $PS s"
lassign [poll $PS B] ft tpark tb
ctrl 0x1; after 300; set al [scan_alive 60]
puts "=== R118_HOLD B pause=$PS s fires=[expr {$fires - $f0}] parked_ms=$tpark unrec=[wdunrec] scan_after=$al [wdinfo] verdict=[expr {($fires == $f0 && $al && ![wdunrec] && $tpark >= 0) ? {PAUSE_OK} : {PAUSE_FAIL}}] ==="
# ---- C: TEST_FREEZE (TEST builds only)
set f0 $fires
ctrl 0x81; set fz [wait_free 500]   ;# TEST_FREEZE only (CTRL b7): the core clock keeps running, so the watchdog could count
puts "C TEST_FREEZE (CTRL 0x81, clock NOT stopped) $PS s (ICAP_FREE=$fz hto=[hto] tf_release=[tfrel])"
lassign [poll $PS C] ft tpark tb
ctrl 0x1; after 300; set al [scan_alive 60]
puts "=== R118_HOLD C freeze=$PS s fires=[expr {$fires - $f0}] parked_ms=$tpark unrec=[wdunrec] scan_after=$al [wdinfo] verdict=[expr {($fires == $f0 && $al && ![wdunrec]) ? {FREEZE_OK} : {FREEZE_FAIL}}] ==="
puts "final: axi={[axi_sane]} scan=[scan_rate 40] clean=[raw_static 150] [recword] [guardstr]"
