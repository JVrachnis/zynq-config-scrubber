# rmw_probe.tcl <seconds> <far>...     env HBIT = bitstream.   (2026-11-24)
# Does the injector's read-modify-write change anything it was not asked to change?
# Found with the JTAG readback (C2_held_test_notlanded): after a 4-frame event was planted the
# vl_event way, frame 0x001BA1 (golden: all zero, unmasked) held 250 unrelated bits. The landing
# check had flagged it; the JTAG readback confirmed the bits are really in the device.
# This probe repeats the three injector operations vl_event uses, on static frames, under
# HOLD_CORRECTION (nothing is corrected, the scan keeps running), and checks the WHOLE frame
# by injector readback after each one:
#   arm R  plain mask-0 RMW          (readframe, base 0x41)        expected diff: none
#   arm S  frozen mask-0 RMW         (freeze_held + inject 0x8C1)  expected diff: none
#   arm P  frozen 1-bit plant        (word 20 bit 3)               expected diff: that bit
#   arm U  frozen un-plant, same bit                               expected diff: none (golden again)
#   arm Q  plain 1-bit plant         (inject 0x41, no freeze)      expected diff: that bit
#   arm V  plain un-plant, same bit                                expected diff: none
# The golden image of a frame is its first readframe after programming (the device is fresh
# and JTAG-verified clean by rb_cycle before/after; see the log's neighbours).
# A deviation is printed in full, the frame is counted BAD for that arm, and the board is
# reprogrammed (the garbage would otherwise stay: correction is held).
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header rmw_probe {*}$argv
set T [lindex $argv 0]; set FR [lrange $argv 1 end]
proc fresh {} { global FR G
  board_up; after 2500; drain; ctrl 0x41; after 60
  foreach F $FR { set G($F) [readframe $F 0x41] } ; drain }
proc chk {arm F exp} { global G N BAD
  set d [framediff $G($F) [readframe $F 0x41]]; incr N($arm)
  if {$d eq $exp} { return 1 }
  incr BAD($arm)
  puts [format "BAD,%s,far=%s,expected={%s},got_words=%d,first={%s},axi=%s,scan=%d" $arm $F $exp [llength $d] [lrange $d 0 5] [axi_sane] [scan_rate 30]]
  return 0 }
foreach a {R S P U Q V} { set N($a) 0; set BAD($a) 0 }
fresh
puts "pre: axi=[axi_sane] scan=[scan_rate 40] [recword]"
set t0 [clock seconds]; set rounds 0; set hof 0
# arms Q / V (added after the first run, C3): the same 1-bit plant / un-plant WITHOUT the freeze
# (inject 0x41: request-then-start under HOLD, the scan keeps running) - is the deviation a
# property of the frozen read-modify-write only?
while {[clock seconds] - $t0 < $T} { incr rounds
  foreach F $FR { set ok 1
    set ok [chk R $F {}]
    if {$ok} { if {[freeze_held]} { inject 0x8C1 $F 0 0x0; ctrl 0x41; after 40; set ok [chk S $F {}] } else { incr hof } }
    if {$ok} { if {[freeze_held]} { inject 0x8C1 $F 20 0x8; ctrl 0x41; after 40; set ok [chk P $F {w20:0x00000008}] } else { incr hof } }
    if {$ok} { if {[freeze_held]} { inject 0x8C1 $F 20 0x8; ctrl 0x41; after 40; set ok [chk U $F {}] } else { incr hof } }
    if {!$ok} { puts "# reprogramming after a deviation (round $rounds)"; fresh; set ok 1 }
    inject 0x41 $F 20 0x8; after 40; set ok [chk Q $F {w20:0x00000008}]
    if {$ok} { inject 0x41 $F 20 0x8; after 40; set ok [chk V $F {}] }
    drain
    if {!$ok} { puts "# reprogramming after a deviation (round $rounds)"; fresh } } }
puts "=== RMW_PROBE rounds=$rounds frames=[llength $FR] handoff_fail=$hof  R: $BAD(R)/$N(R) bad  S: $BAD(S)/$N(S) bad  P: $BAD(P)/$N(P) bad  U: $BAD(U)/$N(U) bad  Q: $BAD(Q)/$N(Q) bad  V: $BAD(V)/$N(V) bad  board_ups=$::VL(nboard_up) jtag_recoveries=$::VL(njtag) ==="
ctrl 0x1; after 300
puts "final (HOLD released): axi=[axi_sane] clean=[raw_static 200] scan=[scan_rate 30] [recword]"
