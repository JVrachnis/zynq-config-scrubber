# wd_test.tcl REPS window_ms far word bit [far word bit ...]      env HBIT = bitstream  (2026-11-24)
# Watchdog test on the lib.tcl helpers: does the scrubber's own watchdog bring a STALLED scan
# back WITHOUT the host reprogramming it?  (METHODS_AUDIT rank 6: in every bitstream up to
# 2026-11-23 the watchdog counter cannot reach its timeout and synthesis removed it, so the
# expected result on those builds is NO_WD - that is this script's demonstrated failing input.)
#   targets : bits that stop the scan on THIS build - the DEAD rows of a selfupset_sup.tcl /
#             sup_known.tcl run on the same bitstream (they are placement-specific).
#   per target, REPS times, fresh board each time:  inj  (the flip),  then one sham (mask 0, same
#   frame) and one ctrl (no injector activity) per target as false-fire controls.
#   window_ms must be >= 3 x the watchdog timeout (2.68 s nominal -> 9000).
# Rev. 1.18 (WD_NOTES.md):
#   window_ms = 0 or "auto" -> 1.5 x the LONGEST limit (absolute limit, lib.tcl ::WD: 8 x 2.684 s
#   -> 32.2 s). A window shorter than that cannot tell "never fires" from "fires at a longer limit"
#   (the r117d runs used 9 s against an episode limit of 10.7 s). "esc" -> long enough for the
#   escalation of an episode-type hang: (max_fires + 1) x the episode limit + 20 % (51.5 s).
#   WDLIVE lines: the live core word, decoded, with the hold-offs asserted, at the first stalled
#   poll and at every later change (16 lines per trial at most) and at the end of the window - so
#   that "never fired" can be told from "held off by X".
#   New columns before the verdict: unrec_end (0x14 b14), fire_ms (host time of each wd_fires step,
#   upper bounds), holds (hold-offs at the first stalled poll), live_stall (the word itself).
#   New verdict WD_UNRECOVERABLE: fired, did not come back, wd_unrecoverable set at the end of the
#   window - the expected class for a stall a soft reset cannot clear (needs a window that covers
#   (max_fires + 1) expiries: 10.7 s for a scan-loop hang, "esc" for an episode hang).
# The host only OBSERVES during the window: no heartbeat-triggered reprogram, no canary until the end.
# Verdicts
#   WD_RECOVERED            scan stalled, wd_fires advanced, scan alive again, init=1, canary detected+acked
#   WD_FIRED_NOT_RECOVERED  wd_fires advanced but the scan / init / canary is not back at the end
#   NO_WD                   scan stalled and stayed dead, wd_fires did not move           <- watchdog absent / too slow
#   SELF_RECOVERED_NO_WD    scan stalled and came back, wd_fires did not move
#   NOT_STALLED             the flip did not stop the scan (not a watchdog trial)
#   WD_QUIET / WD_FALSE_FIRE   sham and ctrl arms: no stall and no fire / anything else
#   VOID                    canary dead before the trial, AXI insane, JTAG recovery inside the trial
# stall_ms / back_ms are host poll figures (about 100 ms grid): upper bounds, not latencies.
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
# 2026-11-27 follow-up copy (wd_test_live.tcl): + pins (HEARTBEAT/SELF_FAULT, TTC heartbeat count), CTRL, capf,
# frames delta, SCRUB_DIAG STATUS[22:17] on every WDLIVE line; WDLIVE on every live change (cap 40) and every 2 s.
vl_header wd_test_live {*}$argv
set REPS [lindex $argv 0]; set WIN [lindex $argv 1]; set TG [lrange $argv 2 end]
if {$WIN eq "auto" || $WIN eq "0"} { set WIN [expr {int(1.5 * [wd_longest_ms])}] }
if {$WIN eq "esc"} { set WIN [expr {int(1.2 * ($::WD(max_fires) + 1) * $::WD(ep_factor) * $::WD(timeout_ms))}] }
if {$WIN < 1.5 * [wd_longest_ms]} { puts "NOTE: window $WIN ms < 1.5 x the longest watchdog limit ([wd_longest_ms] ms): NO_WD rows are not conclusive" }
puts "WD,idx,far,word,bit,arm,raw_d,stall_ms_ub,back_ms_ub,wd_fires_d,scan_end,init_end,canary_end,healed,unrec_end,fire_ms,holds,live_stall,verdict"
proc ttcv {} { if {!$::PINS(ttc_ok)} { return 0 }; return [expr {[mrd -force -value [expr {$::PINS(ttc) + 0x18}]] & 0xFFFF}] }
proc wd_trial {far word bit arm win {idx 0}} {
  board_up; after 2500; set ::VL(jtag) 0; pins_init
  set void {}; if {[llength [axi_sane]]} { lappend void axi }
  if {![canary_ok]} { lappend void canary_dead_before }
  set w0 [wdf]; set img0 {}
  if {$arm ne "ctrl"} { set img0 [readframe $far]; drain }
  set r0 [raw_snap]   ;# canary-aware (2026-11-26)
  if {$arm eq "ctrl"} { after 75 } else { inject 0x1 $far $word [expr {$arm eq "inj" ? (1 << $bit) : 0}] }
  after 80; set raw_d [raw_excl $r0 [raw_snap]]
  set t0 [clock milliseconds]; set stall -1; set back -1
  set fires 0; set lastf $w0; set ftimes {}; set holds -; set lstall -; set lastl -1; set nlive 0; set tlog -9999; set fl [frames_now]; set ttc0 [ttcv]; set sfpin 0
  while {[clock milliseconds] - $t0 < $win} { set t [expr {[clock milliseconds] - $t0}]
    set alive [heartbeat_ok]
    set lv [live]; set f [expr {$lv & 7}]
    if {$f != $lastf} { incr fires [expr {($f - $lastf) & 7}]; set lastf $f; lappend ftimes $t }
    if {!$alive && $stall < 0} { set stall $t; set holds [wdholds $lv]; set lstall [format 0x%08x $lv] }
    set pr [pins_raw]; if {$pr & 2} { set sfpin 1 }
    if {!$alive && (($lv != $lastl && $nlive < 40) || $t - $tlog >= 2000)} { incr nlive; set lastl $lv; set tlog $t
      set fn [frames_now]
      puts "WDLIVE,$idx,$t,[format 0x%08x $lv],holds=[wdholds $lv],unrec=[wdunrec],sweeps=[sweeps],capf=[format 0x%08x [capf]],ctrl=[format 0x%x [mrd -force -value 0x43C0000C]],diag=[format 0x%02x [expr {([stat]>>17)&0x3F}]],frames_d=[d32 $fn $fl],pins=$pr,ttc_d=[expr {([ttcv]-$ttc0)&0xFFFF}],[livestr $lv]"; set fl $fn }
    if {$stall >= 0 && $alive && $back < 0} { set back $t }
    if {$stall >= 0 && !$alive} { set back -1 }
    after 40 }
  set lv [live]; incr fires [expr {(($lv & 7) - $lastf) & 7}]; set se [heartbeat_ok]; set ie [init]; set ue [wdunrec]
  puts "WDPINS,$idx,$arm,sf_pin_seen=$sfpin,pins_end=[pins_raw],ttc_d_window=[expr {([ttcv]-$ttc0)&0xFFFF}]"
  if {$stall >= 0} { puts "WDLIVE,$idx,end,[format 0x%08x $lv],holds=[wdholds $lv],unrec=$ue,sweeps=[sweeps],[livestr $lv]" }
  if {![llength $ftimes]} { set ftimes - }
  set ce [expr {$se ? [canary_ok] : 0}]
  set healed -; if {$se && $arm ne "ctrl"} { set healed [expr {[llength [framediff $img0 [readframe $far]]] == 0}]; drain }
  if {[llength [axi_sane]]} { lappend void axi_post }; if {$::VL(jtag)} { lappend void jtag_recovery }
  if {[llength $void]} { set v "VOID([join $void +])"
  } elseif {$arm ne "inj"} { set v [expr {($stall < 0 && $fires == 0 && $se) ? "WD_QUIET" : "WD_FALSE_FIRE"}]
  } elseif {$stall < 0} { set v [expr {$fires ? "WD_FALSE_FIRE" : "NOT_STALLED"}]
  } elseif {$fires == 0} { set v [expr {$se ? "SELF_RECOVERED_NO_WD" : "NO_WD"}]
  } elseif {$se && $ie && $ce} { set v WD_RECOVERED
  } else { set v [expr {$ue ? "WD_UNRECOVERABLE" : "WD_FIRED_NOT_RECOVERED"}] }
  return [list $raw_d $stall $back $fires $se $ie $ce $healed $ue [join $ftimes /] $holds $lstall $v] }
array set T {}; set i 0
foreach {far word bit} $TG {
  set arms {}; for {set r 0} {$r < $REPS} {incr r} { lappend arms inj }; lappend arms sham ctrl
  foreach arm $arms { incr i
    set d [wd_trial [expr {$far}] $word $bit $arm $WIN [expr {$i}]]
    puts "WD,$i,$far,$word,$bit,$arm,[join $d ,]"
    set k "$arm:[lindex $d end]"; if {![info exists T($k)]} { set T($k) 0 }; incr T($k) } }
set s {}; foreach k [lsort [array names T]] { lappend s "$k=$T($k)" }
puts "=== WD_TEST_LIVE window=$WIN ms: rows=$i  [join $s {  }]  board_ups=$::VL(nboard_up) jtag_recoveries=$::VL(njtag) ==="
board_up; after 2500
puts "final (reprogrammed): axi=[axi_sane] scan=[scan_rate 30] clean=[raw_static 100] [recword]"
