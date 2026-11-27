# bring.tcl part IMG ELF [args]   (board2 step 3; env HBIT, R119_CANARY)   uses A_ps_supervisor/host/psup_lib.tcl
#   boot DRY IDLE : psup_boot POLICY 2 (dry) + idle DRY s; POLICY 0 + idle IDLE s; 3 x req (PCAP reload on request),
#            after each: DEVCFG CTRL PCAP_PR (bit 27) = 0 and a scrubber correction of a non-essential bit; ends in hold
#   fatal FAR WORD BIT : attach; plant the bit (PS armed, host only injects); wait for PS ALARM -> READY; heartbeat
#            pins alive, canary enabled + passing, CTRL b0; PCAP_PR 0 + correction check; ends in hold
#   corr   : attach; PCAP_PR + correction check only; ends in hold
connect
set R /home/jvra/Unipi/fpgaMaster-int/vivado; set A /home/jvra/Unipi/thesis-extras/board-prep/A_ps_supervisor
source $R/lib.tcl; source $R/pins.tcl; source $A/host/psup_lib.tcl
set part [lindex $argv 0]; set IMG [lindex $argv 1]; set ELF [lindex $argv 2]; set rest [lrange $argv 3 end]
set can {}; if {[info exists ::env(R119_CANARY)]} { set can $::env(R119_CANARY) }
proc T {} { return [clock format [clock seconds] -format %T] }
proc wait_n {i n0 ms} { set t [clock milliseconds]
  while {[clock milliseconds] - $t < $ms} { if {[mb_rd $i] > $n0} { return [expr {[clock milliseconds] - $t}] }; after 10 }; return -1 }
proc rf_held {far} { if {![ps_hold]} { return HOLD_FAILED }
  set c [mrd -force -value 0x43C0000C]; host_sync_ctrl; set img [readframe $far]; mwr -force 0x43C0000C $c
  set st [stat]; set cf [capf]; ps_unhold; return [list $img $st $cf] }
proc dcctrl {} { return [mrd -force -value 0xF8007000] }
# canary page 0/3 without touching the enable bit (CTRLBASE = the live CTRL value while reading)
proc canbrief {} { set c [mrd -force -value 0x43C0000C]; set kb $::CTRLBASE; set ::CTRLBASE $c; set ko [expr {[info exists ::CANARY_ON] ? $::CANARY_ON : 0}]
  set ::CANARY_ON 1; set s [canary_brief]; set ::CANARY_ON $ko; set ::CTRLBASE $kb; mwr -force 0x43C0000C $c; return $s }
# correction check: non-essential list-A bit (r119d_test list A row 1, record PASS), planted with the PS armed;
# the scrubber (over ICAP) must restore the frame. Fails if PCAP_PR stayed 1 (ICAP disabled).
proc corr_check {tag} {
  set far 0x401191; set w 84; set m 0x00100000
  set dc [dcctrl]; set pr [expr {($dc >> 27) & 1}]
  set a0 [mb_rd 14]
  lassign [rf_held $far] img0
  set bit0 [expr {([lindex $img0 $w] & $m) != 0}]
  host_sync_ctrl; inject $::CTRLBASE $far $w $m; after 800
  lassign [rf_held $far] img1 st cf
  set ok [expr {[llength $img0] == 101 && $img1 eq $img0 && $pr == 0 && [mb_rd 14] == $a0}]
  puts "CORR $tag t=[T] capfar=[format 0x%06X [capfar]] dc_ctrl=[format 0x%08X $dc] pcap_pr=$pr words=[llength $img0] frame_restored=[expr {$img1 eq $img0}] alarms_d=[expr {[mb_rd 14] - $a0}] status=[format 0x%08X $st] capf=[format 0x%08X $cf] -> [expr {$ok ? "PASS" : "FAIL"}]"
  return $ok }
proc attach_on {} { puts "ATTACH [psup_attach]"
  if {[llength $::can] == 3} { set c [mrd -force -value 0x43C0000C]; mwr -force 0x43C0000C [expr {$c | 0x8000}]; after 2500 } }
proc health {tag} { lassign [pins_check] al hb sf
  set c [mrd -force -value 0x43C0000C]
  puts "HEALTH $tag t=[T] pins_alarm={$al} pins_raw=[pins_raw] ctrl=[format 0x%X $c] en=[expr {$c & 1}] can_en=[expr {($c >> 15) & 1}] canary=[canbrief] dc_ctrl=[format 0x%08X [dcctrl]] [mb_brief]" }

if {$part eq "boot"} {
  lassign $rest DRY IDLE
  psup_boot $IMG $ELF $can 2
  health boot
  set a0 [mb_rd 14]; after [expr {$DRY * 1000}]
  puts "A1 dry idle ${DRY}s: alarms=[expr {[mb_rd 14] - $a0}] [mb_brief] -> [expr {[mb_rd 14] == $a0 ? "PASS" : "FAIL"}]"
  mb_wr 9 0; set a0 [mb_rd 14]; set r0 [mb_rd 15]; set t0 [clock seconds]
  while {[clock seconds] - $t0 < $IDLE} { after 30000; puts "  idle t=[expr {[clock seconds] - $t0}] s [mb_brief] pins=[pins_raw]" }
  puts "S3i idle ${IDLE}s policy 0: alarms=[expr {[mb_rd 14] - $a0}] recov=[expr {[mb_rd 15] - $r0}] [mb_brief] -> [expr {[mb_rd 14] == $a0 && [mb_rd 15] == $r0 ? "PASS" : "FAIL"}]"
  health after_idle
  for {set k 1} {$k <= 3} {incr k} { set t [clock milliseconds]; set ok [ps_fresh]
    puts "REQ $k: ready=$ok host_ms=[expr {[clock milliseconds] - $t}] [mb_brief]"; after 1500; health req$k; corr_check req$k }
} elseif {$part eq "fatal"} {
  lassign $rest far w b
  attach_on; health pre
  set a0 [mb_rd 14]; set r0 [mb_rd 15]; set f0 [mb_rd 16]
  host_sync_ctrl; set t0 [clock milliseconds]; inject $::CTRLBASE $far $w [expr {1 << $b}]
  set dt [wait_n 14 $a0 15000]; set dr [wait_n 15 $r0 30000]
  puts "FATAL [format 0x%06X $far] w$w b$b: alarm_after_ms=$dt (host ub, from inject end) ready_after_ms=[expr {$dr < 0 ? -1 : [clock milliseconds] - $t0}] alarms_d=[expr {[mb_rd 14] - $a0}] recov_d=[expr {[mb_rd 15] - $r0}] fail_d=[expr {[mb_rd 16] - $f0}] cause=[mb_rd 17] ps_detect_to_ready_ms=[expr {[mb_rd 19] - [mb_rd 18]}] last_status=[format 0x%08X [mb_rd 20]] last_capf=[format 0x%08X [mb_rd 21]] [mb_brief]"
  after 3000; health post3s; after 3000; health post6s
  corr_check post_fatal
} elseif {$part eq "corr"} {
  attach_on; health pre; corr_check attach
}
ps_wait_settled 20000; set hk [ps_hold]
# fl.sh convention: JTAG adjudication with the fabric canary OFF (its bit could be planted at the freeze);
# the next attach part switches it on again (target stays loaded)
set c [mrd -force -value 0x43C0000C]; mwr -force 0x43C0000C [expr {$c & ~0x8000}]; after 600
puts "HOLD for rb: ok=$hk hold_ack=[mb_rd 11] canary_off ctrl=[format 0x%X [mrd -force -value 0x43C0000C]] canary=[canbrief] [mb_brief]"
