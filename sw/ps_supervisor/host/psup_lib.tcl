# psup_lib.tcl - host side of the PS-supervisor experiment (xsdb). Source AFTER vivado/lib.tcl and pins.tcl.
# The host never reprograms the PL after psup_boot: board_up / hard_recover are wrapped so that any host
# reprogram is COUNTED (::PSUP(host_reprog)) and makes the block VOID for the "the PS recovers" claim.
# Mailbox (sup.c mbox_t, u32 index): 0 magic 1 img_addr 2 img_len 3 img_crc 4 can_far 5 can_word 6 can_bit
#   7 can_on 8 hb_timeout_ms 9 policy 10 hold 11 hold_ack 12 state 13 alive 14 n_alarm 15 n_recov 16 n_fail
#   17 last_cause 18 last_detect_ms 19 last_ready_ms 20 last_status 21 last_capf 22 seq 23 ver 24 req
set ::PSUP(mb) 0x0FF00000; set ::PSUP(img) 0x10000000; set ::PSUP(host_reprog) 0
set ::PSUP(states) {BOOT ARMED ALARM PCAP VERIFY HOLD FAILED LATCHED}
set ::PSUP(dir) [file dirname [file dirname [file normalize [info script]]]]
proc mb_a {i} { return [expr {$::PSUP(mb) + 4 * $i}] }
proc mb_rd {i} { return [mrd -force -value [mb_a $i]] }
proc mb_wr {i v} { mwr -force [mb_a $i] $v }
proc mb_state {} { return [lindex $::PSUP(states) [mb_rd 12]] }
proc mb_brief {} { return [format "state=%s alive=%d n_alarm=%d n_recov=%d n_fail=%d last_cause=%d seq=%d" \
  [mb_state] [mb_rd 13] [mb_rd 14] [mb_rd 15] [mb_rd 16] [mb_rd 17] [mb_rd 22]] }
# the PS loop is running iff its alive counter moves
proc ps_running {} { set a [mb_rd 13]; after 20; return [expr {[mb_rd 13] != $a}] }
# maintenance hold: PS stops alarming (JTAG readback, readframe, host canary). Returns 1 when acknowledged.
proc ps_hold {} { mb_wr 10 1; set t [clock milliseconds]
  while {[clock milliseconds] - $t < 2000} { if {[mb_rd 11]} { return 1 }; after 5 }; return 0 }
proc ps_unhold {} { mb_wr 10 0; set t [clock milliseconds]
  while {[clock milliseconds] - $t < 2000} { if {![mb_rd 11]} { return 1 }; after 5 }; return 0 }
# wait until the PS is ARMED again (after an alarm / request) or FAILED / LATCHED; returns the state
proc ps_wait_settled {ms} { set t [clock milliseconds]
  while {[clock milliseconds] - $t < $ms} { set s [mb_state]; if {$s in {ARMED FAILED LATCHED HOLD}} { return $s }; after 20 }
  return TIMEOUT_[mb_state] }
# fresh board per trial, done BY THE PS (PCAP), host only asks
proc ps_fresh {} { set n [mb_rd 15]; mb_wr 24 1; set t [clock milliseconds]
  while {[clock milliseconds] - $t < 15000} { if {[mb_rd 15] > $n && [mb_state] eq "ARMED"} { return 1 }; after 50 }; return 0 }
# host CTRL view after a PS restart: take the PS's enable + canary bits, never invent our own
proc host_sync_ctrl {} { set c [mrd -force -value 0x43C0000C]
  set ::CTRLBASE [expr {$c & 0x1}]; set ::CANARY_KEEP [expr {($c >> 15) & 1}]; return [format 0x%X $c] }

# session start: the ONLY host programming of the PL. bit = .bit, img = PCAP image (bit2pcap.py / bootgen),
# can = {far word bit} or {}, policy = sup.c POL_* bits
proc psup_boot {img elf can policy {hb_ms 100}} {
  # board2 fix: a supervisor left running from an earlier session executes from DDR and polls the PL slave;
  # board_up (fpga + ps7_init, which re-initialises the DDR controller) under it crashed the A9 and wedged the DAP
  # (PS_sup_b001 12:03). Halt the core first.
  select_arm; catch {stop}; after 100
  board_up; after 2500; pins_init
  set crc [lindex [regexp -inline {crc32=(0x[0-9A-Fa-f]+)} [read [set f [open $img.crc]]]] 1]; close $f
  set len [file size $img]
  targets -set -filter {name =~ "ARM*#0"}; catch {stop}
  # board2 fix: a core stopped inside a previous sup.elf keeps VBAR / SCTLR (I-cache) / CPSR (IRQ on); after dow + con
  # it ended in Thumb state at 0x000FFB24 (12:09, D1_diag). Reset the core (DDR / SLCR untouched) before loading.
  catch {rst -processor}; after 500; catch {stop}
  dow -data $img $::PSUP(img)
  for {set i 0} {$i < 25} {incr i} { mb_wr $i 0 }
  mb_wr 1 $::PSUP(img); mb_wr 2 $len; mb_wr 3 $crc
  if {[llength $can] == 3} { lassign $can f w b; mb_wr 4 $f; mb_wr 5 $w; mb_wr 6 $b; mb_wr 7 1 }
  mb_wr 8 $hb_ms; mb_wr 9 $policy; mb_wr 0 0x5355504D
  dow $elf; catch {rwr cpsr 0x1D3}; con; after 1500   ;# board2: SVC, IRQ/FIQ masked, ARM state
  # the host must not run its own canary: the fabric canary is re-loaded by the PS after every PCAP
  puts "PSUP_BOOT img=$img len=$len crc=$crc can={$can} policy=$policy running=[ps_running] [mb_brief] pins=[pins_raw]"
  # from here on any host reprogram is counted (wrap AFTER the boot)
  if {[info commands ::_psup_board_up] eq ""} { rename board_up ::_psup_board_up
    proc board_up {} { incr ::PSUP(host_reprog); puts "PSUP: HOST REPROGRAM #$::PSUP(host_reprog) - block VOID for the PS claim"; ::_psup_board_up } }
}
# attach in a later xsdb session (after a JTAG readback): no programming, no reset of the PS
proc psup_attach {} {
  select_arm   ;# board2 fix: a fresh xsdb has no target selected -> the first mrd failed -> lib.tcl hard_recover (rst -system + board_up)
  if {[info commands ::_psup_board_up] eq ""} { rename board_up ::_psup_board_up
    proc board_up {} { incr ::PSUP(host_reprog); puts "PSUP: HOST REPROGRAM #$::PSUP(host_reprog) - block VOID for the PS claim"; ::_psup_board_up } }
  pins_init; set u [ps_unhold]; return "unhold=$u running=[ps_running] [mb_brief]" }
