# psup_bringup.tcl part1|part2 IMG ELF        env HBIT, R119_CANARY      (A_PLAN.md steps A1-A4)
#   part1: psup_boot (dry run), idle 120 s, switch to POLICY 0, 5 x req (PCAP on request); ends in hold for the rb
#   part2: attach; A3 SF/IRQ path (wd_unrecoverable under hold, then unhold); A4 HB path (TEST_FREEZE); ends in hold
connect
set H [file dirname [file normalize [info script]]]; set R /home/jvra/Unipi/fpgaMaster-int/vivado
source $R/lib.tcl; source $R/pins.tcl; source $H/psup_lib.tcl
lassign $argv part IMG ELF
set can {}; if {[info exists ::env(R119_CANARY)]} { set can $::env(R119_CANARY) }
proc wait_n {i n0 ms} { set t [clock milliseconds]
  while {[clock milliseconds] - $t < $ms} { if {[mb_rd $i] > $n0} { return [expr {[clock milliseconds] - $t}] }; after 10 }; return -1 }
if {$part eq "part1"} {
  psup_boot $IMG $ELF $can 2
  set a0 [mb_rd 14]; after 120000
  puts "A1 idle120: alarms=[expr {[mb_rd 14] - $a0}] [mb_brief] pins=[pins_raw] -> [expr {[mb_rd 14] == $a0 ? "PASS" : "FAIL"}]"
  mb_wr 9 0
  for {set k 1} {$k <= 5} {incr k} { set ok [ps_fresh]
    puts "A2 req $k: ready=$ok [mb_brief] ctrl=[host_sync_ctrl] canary=[canary_brief]" }
} else {
  puts "ATTACH [psup_attach]"
  # A3: SELF_FAULT via wd_unrecoverable (scan disabled 12 s) while the PS holds; IRQ must latch meanwhile
  set a0 [mb_rd 14]; ps_hold; set c [mrd -force -value 0x43C0000C]; mwr -force 0x43C0000C 0x0
  set t [clock milliseconds]; while {![pins_sf] && [clock milliseconds] - $t < 16000} { after 100 }
  puts "A3 sf_pin=[pins_sf] after [expr {[clock milliseconds] - $t}] ms capf=[format 0x%08X [capf]] pend61=[expr {([mrd -force -value 0xF8F01204] >> 29) & 1}]"
  mwr -force 0x43C0000C $c; ps_unhold
  set dt [wait_n 15 [mb_rd 15] 20000]
  puts "A3 alarm=[expr {[mb_rd 14] - $a0}] cause=[mb_rd 17] ready_after_unhold_ms=$dt [mb_brief] -> [expr {$dt >= 0 && ([mb_rd 17] & 6) ? "see UART: c=SF irq=1 sf_src=wdu" : "FAIL"}]"
  # A4: heartbeat stop (TEST_FREEZE) without hold
  after 3000; set a0 [mb_rd 14]; set r0 [mb_rd 15]; host_sync_ctrl; mwr -force 0x43C0000C [expr {$::CTRLBASE | ($::CANARY_KEEP << 15) | 0x80}]
  set dt [wait_n 14 $a0 2000]; set dr [wait_n 15 $r0 20000]
  puts "A4 HB alarm after ${dt} ms (host ub) ready_after=${dr} ms cause=[mb_rd 17] [mb_brief] -> [expr {$dt >= 0 && [mb_rd 17] == 1 ? "PASS" : "FAIL"}]"
}
ps_wait_settled 20000; ps_hold; puts "HOLD for rb: hold_ack=[mb_rd 11] [mb_brief]"
