# wd_screen.tcl MAXSTALL far word bit [far word bit ...]     env HBIT = bitstream   (Rev. 1.17b; Rev. 1.18 rework)
# Screen CANDIDATE bits (wd_targets.py) for wd_test.tcl: which of them stop the scan on this build?
# One PLAIN flip per candidate. Scan still alive 400 ms later -> the scrubber is left to repair it,
# the device must be clean within 1.5 s (else reprogram) and the next candidate follows on the same
# configuration. Scan dead -> row STALL: the host only observes for WDS_WIN ms and prints when the
# watchdog fired and when the scan came back, then reprograms. Stops after MAXSTALL stalls.
# This is a search, not a record run: the record is wd_test.tcl on the bits found here.
# 2026-11-25 (Rev. 1.18):
#   - the fire count is the live word [2:0] ONLY (wd_fires mod 8), unwrapped poll by poll (a fire
#     needs >= one timeout of counting, a poll takes ~0.2 s: no wrap can be missed). The version of
#     2026-11-24 differenced [live] & 0xFF: bits 7:3 are skip / handler busy / algorithm request /
#     grant / calculator request, so its "wd+240" (0xF0) was four status bits, not 240 fires.
#   - env WDS_WIN = observation window of a stall in ms (default: 1.5 x the longest limit of
#     lib.tcl ::WD = 32.2 s; r117d: 17000). Was 9 s, shorter than the 10.7 s episode limit.
#   - STALL rows carry fire times, the hold-offs and live word at the first stalled poll and at
#     the end, wd_unrecoverable (0x14 b14), the sweep count; WDLIVE lines at every change (<= 12).
#   - BLIND rows (see the ALIVE branch): undetected flip or slow scan -> canary; a blind scrubber is reprogrammed.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header wd_screen {*}$argv
set MAXS [lindex $argv 0]; set T [lrange $argv 1 end]
set WIN [expr {[info exists ::env(WDS_WIN)] ? $::env(WDS_WIN) : int(1.5 * [wd_longest_ms])}]
puts "# wd_screen: stall observation window $WIN ms; fire count = live\[2:0\] unwrapped"
board_up; after 2500
puts "pre: axi={[axi_sane]} scan=[scan_rate 40] raw_static=[raw_static 100] [recword] [guardstr] [wdinfo]"
set ns 0; set i 0; set nb 0
foreach {F W B} $T { incr i; set F [expr {$F}]
  if {[llength [axi_sane]] || [scan_rate 40] < $::VL(scan_min) || ![raw_static 100]} { puts "SCR $i not sane before the flip - reprogram"; board_up; after 2500 }
  drain; set wd0 [expr {[live] & 7}]; set r0 [raw_snap]   ;# canary-aware (2026-11-26)
  inject 0x1 $F $W [expr {1 << $B}]; set rj [rejflags]
  after 400
  set sr [scan_rate 60]
  if {$sr >= $::VL(scan_min)} {
    set t [clock milliseconds]; set cl 0
    while {[clock milliseconds] - $t < 1500} { drain; if {[raw_static 120]} { set cl 1; break } }
    set rd [raw_excl $r0 [raw_snap]]
    # 2026-11-25: a flip that was not detected (raw+0) or a scan far below its normal rate may have left the scrubber
    # BLIND (scan runs, detects nothing): every later row would then be a flip into a scrubber that repairs nothing.
    # (That happened unnoticed in the screens of 2026-11-24 and in T4_01/T4_02.) Canary check; BLIND -> reprogram.
    set st ALIVE
    if {$rd == 0 || $sr < 20000} { if {![canary_ok]} { set st BLIND } }
    puts [format "SCR %d 0x%06X w%d b%d rej=%d %s scan=%d raw+%d clean=%d wd+%d wd_abs=%d unrec=%d %s" $i $F $W $B $rj $st $sr $rd $cl [expr {(([live] & 7) - $wd0) & 7}] [expr {[live] & 7}] [wdunrec] [guardstr]]
    if {$st eq "BLIND"} { incr nb; array unset SWV; for {set q 0} {$q < 24} {incr q} { set SWV([sweeps]) 1 }
      puts "   BLIND: canary not detected; scan=[scan_rate 60] sweeps_distinct_in_24_reads=[array size SWV] [wdinfo] - reprogram"; board_up; after 2500; continue }
    if {!$cl || [llength [axi_sane]]} { puts "   not clean / AXI insane - reprogram"; board_up; after 2500 }
    continue }
  # the scan is dead: observe only
  incr ns; set t0 [clock milliseconds]; set tb -1; set log {}
  set fires 0; set lastf $wd0; set ft {}; set lv [live]; set h0 [wdholds $lv]; set l0 [format 0x%08x $lv]; set lastl -1; set nl 0
  while {[clock milliseconds] - $t0 < $WIN} { set tt [expr {[clock milliseconds] - $t0 + 400}]
    set lv [live]; set f [expr {$lv & 7}]
    if {$f != $lastf} { incr fires [expr {($f - $lastf) & 7}]; set lastf $f; lappend ft $tt }
    set s [scan_rate 40]
    if {$lv != $lastl && $nl < 12} { incr nl; set lastl $lv
      puts "WDLIVE,$i,$tt,[format 0x%08x $lv],holds=[wdholds $lv],unrec=[wdunrec],sweeps=[sweeps],scan=$s,[livestr $lv]" }
    if {$s >= $::VL(scan_min) && $tb < 0} { set tb $tt }
    if {$s < $::VL(scan_min) && $tb >= 0} { lappend log "dead-again@$tt"; set tb -1 }
    after 60 }
  set lv [live]; incr fires [expr {(($lv & 7) - $lastf) & 7}]
  set ax [axi_sane]; if {![llength $ft]} { set ft - }
  puts [format "SCR %d 0x%06X w%d b%d rej=%d STALL scan=%d wd+%d fire_ms_ub=%s scan_back_ms_ub=%d init=%d clean=%d unrec=%d sweeps=%d holds0=%s live0=%s holds_end=%s live_end=0x%08x wdpar=%d drops=%d axi={%s} %s %s" $i $F $W $B $rj $sr \
    $fires [join $ft /] $tb [init] [raw_static 150] [wdunrec] [sweeps] $h0 $l0 [wdholds $lv] $lv [wdpar] [initdrops] $ax [guardstr] $log]
  board_up; after 2500
  if {$ns >= $MAXS} break }
puts "SCREEN done: $i candidates, $ns stall(s), $nb blind"
