# psup_trial.tcl N LIST WIN_MS SEED START boot|attach IMG ELF POLICY      env HBIT, R119_CANARY="FAR WORD BIT"
# Three-arm self-upset trials where the PS supervisor (sup.elf) RECOVERS and the host only injects and observes.
# Arms per 7 slots as pins_sup.tcl: 0-4 essential (inject the listed bit), 5 sham (mask-0 RMW), 6 ctrl (nothing).
# Per trial:  [PS: fresh board by PCAP, on request]  hold -> readframe (img0) -> unhold -> inject -> observe WIN ms
#   (host reads ONLY PS-side things while the PS may be reprogramming: mailbox in DDR + EMIO pins; never 0x43C0_xxxx)
#   -> wait until the PS is ARMED/FAILED -> hold -> readframe (img1), STATUS, CAPFLAGS -> unhold.
# Row:  PST,idx,far,word,bit,arm,verdict,ps_alarm,cause,t_detect_ms_ub,t_ready_ms_ub,n_recov_d,state_end,healed,
#       capf_end,status_end,host_reprog,ps_running
# Verdicts: PS_RECOVERED (alarm -> READY, frame = img0) | PS_RECOVER_FAILED | PS_HUNG (alive counter stopped) |
#   ALIVE_HEALED (no alarm, frame restored by the scrubber) | MISSED (no alarm, frame NOT restored) |
#   SHAM_OK / CTRL_OK | FALSE_ALARM (sham/ctrl with a PS alarm) | VOID (pre-condition failed)
# The block ends after the first PS alarm, MISSED, FALSE_ALARM, HUNG or VOID -> the shell takes a JTAG readback
# (attach) under hold: that readback is the adjudication of the PS's PCAP reload.
connect
set H [file dirname [file normalize [info script]]]
set R /home/jvra/Unipi/fpgaMaster-int/vivado
source $R/lib.tcl; source $R/pins.tcl; source $H/psup_lib.tcl
lassign $argv N LIST WIN seed START mode IMG ELF POLICY
set can {}; if {[info exists ::env(R119_CANARY)]} { set can $::env(R119_CANARY) }
puts "# psup_trial argv={$argv} HBIT=$BIT bit_sha256=[string range [lindex [exec sha256sum $BIT] 0] 0 15] img_crc=[exec cat $IMG.crc]"
if {$mode eq "boot"} { psup_boot $IMG $ELF $can $POLICY } else { puts "PSUP_ATTACH [psup_attach]"
  # board2: the previous block switched the canary off for its JTAG readback - back on (target stays loaded)
  if {[llength $can] == 3} { set c [mrd -force -value 0x43C0000C]; mwr -force 0x43C0000C [expr {$c | 0x8000}]; after 2500; puts "PSUP_ATTACH canary on ctrl=[format 0x%X [mrd -force -value 0x43C0000C]]" } }
if {![ps_running]} { puts "BLOCK start=$START end=$START stop=PS_NOT_RUNNING"; exit 2 }
# targets: same list format / seeded shuffle / slot rule as pins_sup.tcl (bitstream-match check included)
set fh [open $LIST]; set E {}; set listsha ""
while {[gets $fh line] >= 0} { if {[string match "#*" $line]} { regexp {bit_sha256=(\w+)} $line -> listsha; continue }
  lassign $line far word bit kind cls; if {$kind eq "ebd1"} { lappend E [list $far $word $bit $kind $cls] } }
close $fh
if {$listsha ne [lindex [exec sha256sum $BIT] 0]} { error "psup_trial: list built for another bitstream" }
proc shuffled {L} { global seed; set S {}
  foreach x $L { set seed [expr {($seed * 1103515245 + 12345) & 0x7FFFFFFF}]; lappend S [list $seed $x] }
  set o {}; foreach p [lsort -integer -index 0 $S] { lappend o [lindex $p 1] }; return $o }
set E [shuffled $E]
proc slot {n} { set s [expr {$n % 7}]; return [expr {$s == 5 ? "sham" : $s == 6 ? "ctrl" : "inj"}] }
# readframe under hold; CTRL (incl. the PS's canary enable) restored exactly afterwards
proc rf_held {far} { if {![ps_hold]} { return HOLD_FAILED }
  set c [mrd -force -value 0x43C0000C]; host_sync_ctrl; set img [readframe $far]; mwr -force 0x43C0000C $c
  set st [stat]; set cf [capf]; ps_unhold; return [list $img $st $cf] }
proc trial {far word bit arm} { global WIN
  set r [dict create verdict VOID ps_alarm 0 cause - tdet -1 tready -1 healed - capf 0 status 0]
  lassign [pins_check] al0 hb0 sf0
  if {[mb_state] ne "ARMED" || $al0 ne ""} { dict set r cause pre:[mb_state]:$al0; return $r }
  set a0 [mb_rd 14]; set n0 [mb_rd 15]
  lassign [rf_held $far] img0
  host_sync_ctrl
  if {$arm eq "inj"} { inject $::CTRLBASE $far $word [expr {1 << $bit}]
  } elseif {$arm eq "sham"} { inject $::CTRLBASE $far $word 0 } else { after 75 }
  set t0 [clock milliseconds]
  # observe: PS side only (mailbox + pins); the PL slave may be under reconfiguration
  while {[clock milliseconds] - $t0 < $WIN} {
    if {[mb_rd 14] != $a0 && [dict get $r tdet] < 0} { dict set r tdet [expr {[clock milliseconds] - $t0}] }
    after 10 }
  if {[mb_rd 14] != $a0} { set s [ps_wait_settled 20000]; dict set r tready [expr {[clock milliseconds] - $t0}]
  } else { set s [mb_state] }
  dict set r ps_alarm [expr {[mb_rd 14] - $a0}]; dict set r cause [mb_rd 17]; dict set r nrec [expr {[mb_rd 15] - $n0}]
  dict set r state_end $s; dict set r running [ps_running]
  if {![dict get $r running]} { dict set r verdict PS_HUNG; return $r }
  if {$s ne "ARMED"} { dict set r verdict [expr {[dict get $r ps_alarm] ? "PS_RECOVER_FAILED" : "VOID"}]; return $r }
  host_sync_ctrl
  lassign [rf_held $far] img1 st cf
  set healed [expr {$img1 eq $img0}]; dict set r healed $healed; dict set r capf $cf; dict set r status $st
  if {[dict get $r ps_alarm]} {
    dict set r verdict [expr {$arm eq "inj" ? ($healed ? "PS_RECOVERED" : "PS_RECOVERED_UNHEALED") : "FALSE_ALARM"}]
  } elseif {$arm eq "inj"} { dict set r verdict [expr {$healed ? "ALIVE_HEALED" : "MISSED"}]
  } else { set A [string toupper $arm]; dict set r verdict [expr {$healed ? "${A}_OK" : "${A}_CHANGED"}] }   ;# board2 fix: bare word in expr was a Tcl error on every sham/ctrl trial
  return $r }

puts "PST_HDR idx,far,word,bit,arm,verdict,ps_alarm,cause,t_detect_ms_ub,t_ready_ms_ub,n_recov_d,state_end,healed,capf_end,status_end,host_reprog,ps_running"
set n 0; set ie 0; set stop none; array set T {}
while {$n < $START} { if {[slot $n] eq "inj"} { incr ie }; incr n }
while {$n < $N} {
  set arm [slot $n]; set t [lindex $E $ie]; if {$arm eq "inj"} { incr ie }
  if {$t eq ""} break
  lassign $t far w b
  if {$n > $START} { if {![ps_fresh]} { set stop PS_FRESH_FAILED; break } }   ;# fresh board by PCAP, PS-side
  set d [trial $far $w $b $arm]; incr n
  set v [dict get $d verdict]; if {![info exists T($arm:$v)]} { set T($arm:$v) 0 }; incr T($arm:$v)
  puts [format "PST,%d,0x%06X,%d,%d,%s,%s,%d,%s,%d,%d,%s,%s,%s,0x%08X,0x%08X,%d,%d" $n $far $w $b $arm $v \
    [dict get $d ps_alarm] [dict get $d cause] [dict get $d tdet] [dict get $d tready] [expr {[dict exists $d nrec] ? [dict get $d nrec] : -1}] \
    [expr {[dict exists $d state_end] ? [dict get $d state_end] : "-"}] [dict get $d healed] [dict get $d capf] [dict get $d status] \
    $::PSUP(host_reprog) [ps_running]]
  if {$v ni {ALIVE_HEALED SHAM_OK CTRL_OK}} { set stop $v; break }
}
foreach k [lsort [array names T]] { puts "TALLY $k=$T($k)" }
puts "final: [mb_brief] pins=[pins_raw] host_reprog=$::PSUP(host_reprog)"
ps_hold
# board2: JTAG adjudication with the fabric canary OFF (fl.sh convention: its bit could be planted at the freeze)
set c [mrd -force -value 0x43C0000C]; mwr -force 0x43C0000C [expr {$c & ~0x8000}]; after 600
puts "HOLD for the readback: hold_ack=[mb_rd 11] canary_off ctrl=[format 0x%X [mrd -force -value 0x43C0000C]]"
puts "BLOCK start=$START end=$n stop=$stop"
