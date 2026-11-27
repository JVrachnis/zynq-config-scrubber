# pe_canary.tcl NREP FAR:WORD:BIT ...  (FAR "none" = control board)     env HBIT (r118e_test)          (2026-11-25, 4e)
# Emulation of an in-fabric canary (plants a known bit ~1/s, SELF_FAULT after 2 misses) on a pin-missed fatal: fresh
# board, plain flip of the fatal bit, 3 s (the host saw BLIND at ~2.8 s), then three plain single-bit upsets in
# HEALTHY positions, one per ~2.5 s, each checked for detection (capture at FAR+2) and correction (frame readback vs
# the image before) within 2000 ms:
#   P1 0x401A84 w20 b3   (the host canary)      P2 0x401710 w30 b31 (neighbour frame of 0x40170F, list A single)
#   P3 0x001388 w46 b8   (bottom half, list A single)
# Lines CAN <rep> <fatal> <plant> det_ms=<ms|-1> corrected=<0|1> diff={...} [wdinfo]; CANRES per board.
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header pe_canary {*}$argv
set NREP [lindex $argv 0]
set P {{0x401A84 20 3} {0x401710 30 31} {0x001388 46 8}}
foreach spec [lrange $argv 1 end] {
  lassign [split $spec :] F W B
  for {set r 1} {$r <= $NREP} {incr r} {
    board_up; after 2500; pins_init; after 30; ctrl 0x1; drain
    set img {}; foreach p $P { lappend img [readframe [lindex $p 0]] }; drain
    puts "CANPRE $r $spec axi={[axi_sane]} scan=[scan_rate 40] pins={[pins_check]} [wdinfo]"
    if {$F ne "none"} { inject 0x1 $F $W [expr {1 << $B}] }
    after 3000; drain
    set nd 0; set nc 0; set i 0
    foreach p $P im $img { incr i; lassign $p pf pw pb
      set r0 [raw_now]; set fr0 [frames_now]
      inject 0x1 $pf $pw [expr {1 << $pb}]
      set h [first_hit_ack [expr {$pf + 2}] 2000]
      set rd [d32 [raw_now] $r0]; set frd [d32 [frames_now] $fr0]
      if {$h < 0} { set rest 0 } else { set rest [expr {2000 - $h}]; if {$rest > 0} { after $rest } }
      set d [framediff $im [readframe $pf]]; drain
      set c [expr {[llength $d] == 0}]; if {$h >= 0} { incr nd }; incr nc $c
      puts "CAN $r $spec P$i=$pf:w$pw:b$pb det_ms=$h raw_d=$rd frames_d=$frd corrected=$c diff={$d} pins={[pins_check]} [wdinfo]"
      after 300 }
    puts "CANRES $r $spec detected=$nd/3 corrected=$nc/3 pins_end={[pins_check]} ttc_rate=[lindex [pins_ttc_rate 300] 0]/300ms [wdinfo] load=[lindex [exec cat /proc/loadavg] 0]"
  }
}
puts "CANARY_DONE"
