# vl_mock.tcl - register-level model of the injector wrapper + a scrubber that scans,
# detects and corrects, replacing mrd / mwr / after / clock. No board, no xsdb.
# Used by vl_selftest.tcl (unit test of the verdict layer) and vl_dryrun.tcl (runs any
# campaign script end to end against the model).  Source it BEFORE lib.tcl.
#
# Model knobs (set M(k) before a trial; mreset clears them):
#   stale        mrd returns the previously read word (AXI read path after a DAP wedge)
#   die_at       virtual ms at which the scrubber stops scanning
#   nocorrect    scrubber detects but never repairs
#   silent       scrubber "repairs" to a wrong, ECC-invisible content
#   masked       list of {far word bit} positions that have no memory cell
#   nohandoff    ICAP_FREE never rises under TEST_FREEZE
#   jtag_err_at  mrd throws once at this virtual ms (-> hard_recover)
#   rmw_flips    the injector's read-modify-write itself flips a bit (harness false positive)
#   spont_at     a spontaneous upset appears at this virtual ms (true-control false positive)
# Fabric canary (Rev. 1.19, 2026-11-26): CTRL b15 enable, b16 rising = load target from FAR / WORD, b17 = canary
# page at 0x1C (sub-page CTRL[9:8]: 0 status, 1 target, 2 word/bit, 3 counters). While enabled, scanning and a
# valid target is loaded, a cycle every 1000 virtual ms: plant, then 3 error events of its frame at +1/+2/+3 ms
# (counted in BOTH the device raw counter and page 3 raw, as on silicon), verdict at +4 (PASS, passes+1).
#   can_phase    ms from enable to the first plant (default 500)
#   can_miss     every cycle concludes MISS_BUSY (12); 2 consecutive -> canary_fail (page 0 b4)
set ::VL_MOCK 1
array set M {T 0 FAR 0 WORD 0 MASK 0 CTRL 0 us 0 frames 0 raw 0 filt 0 ecdone 0 cap 0 capfar 0 rej 0
             det 0 detrun 0 last "" lastpass 0 buf {} cor 0}
proc mreset {} { global M DEV
  array unset DEV; array set DEV {}
  foreach k {stale die_at nocorrect silent masked nohandoff jtag_err_at rmw_flips spont_at} { set M($k) "" }
  set M(cap) 0; set M(rej) 0; set M(CTRL) 0x1; set ::CTRLBASE 0x1
  foreach k {can_phase can_miss} { set M($k) "" }
  array set M {can_tgt "" can_next "" can_ev {} can_raw 0 can_pass 0 can_last 0 can_mc 0 can_mt 0 can_fail 0}
  set ::CANARY_KEEP 0; set ::CANARY_ON 0
  array set ::VL {reprog 0 jtag 0} }
proc golden {far w} { return [expr {(($far * 2654435761) ^ ($w * 40503)) & 0xFFFFFFFF}] }
proc dev {far w} { global DEV; return [expr {[info exists DEV($far,$w)] ? $DEV($far,$w) : 0}] }
proc visible {far} { global DEV; set x 0     ;# crude ECC: odd total weight is visible
  foreach k [array names DEV "$far,*"] { set v $DEV($k); while {$v} { incr x [expr {$v & 1}]; set v [expr {$v >> 1}] } }
  return [expr {$x & 1}] }
proc dirtyframes {} { global DEV; set L {}
  foreach k [array names DEV] { if {$DEV($k)} { set f [lindex [split $k ,] 0]; if {[lsearch $L $f] < 0} { lappend L $f } } }
  return [lsort -integer $L] }
proc far_ok {far} { set col [expr {($far >> 7) & 0x3FF}]; set minor [expr {$far & 0x7F}]
  if {$col >= 56 || $minor >= 36} { return 1 }        ;# rej code 1 = invalid
  if {$col >= 19 && $col <= 24} { return 2 }          ;# 2 = dynamic
  return 0 }
proc tick {ms} { global M DEV
  for {set i 0} {$i < $ms} {incr i} { incr M(T)
    if {$M(spont_at) ne "" && $M(T) == $M(spont_at)} { set DEV(5000,7) 0x4 }
    set c $M(CTRL)
    set scanning [expr {!($c & 0x80) && !($c & 0x20) && !($c & 0x2) && ($M(die_at) eq "" || $M(T) < $M(die_at))}]   ;# request bit parks the scrubber
    if {$M(detrun)} { incr M(det) 1000 }
    if {!$scanning} continue
    can_tick
    incr M(frames) 190
    if {$M(T) - $M(lastpass) < 17} continue
    set M(lastpass) $M(T)
    foreach f [dirtyframes] { if {![visible $f]} continue
      incr M(raw); incr M(filt); if {$M(can_tgt) ne "" && $f == [lindex $M(can_tgt) 0]} { incr M(can_raw) }   ;# page 3 counts every event of its frame
      if {!$M(cap)} { set M(cap) 1; set M(capfar) [expr {$f + 2}]; set M(detrun) 0; set M(cor) 15 }
      if {!($c & 0x40) && $M(nocorrect) eq ""} {
        foreach k [array names DEV "$f,*"] { set DEV($k) 0 }
        if {$M(silent) ne ""} { set DEV($f,3) 0x3 }      ;# two bits: invisible to the crude ECC
        incr M(ecdone) } } } }
proc can_tick {} { global M
  if {!($M(CTRL) & 0x8000) || $M(can_tgt) eq ""} { set M(can_next) ""; return }
  if {$M(can_next) eq ""} { set M(can_next) [expr {$M(T) + ($M(can_phase) eq "" ? 500 : $M(can_phase))}] }
  if {$M(T) >= $M(can_next)} { set M(can_next) [expr {$M(T) + 1000}]
    set M(can_ev) [list [expr {$M(T) + 1}] [expr {$M(T) + 2}] [expr {$M(T) + 3}] [expr {$M(T) + 4}]] }
  if {[llength $M(can_ev)] && $M(T) >= [lindex $M(can_ev) 0]} { set M(can_ev) [lrange $M(can_ev) 1 end]
    if {[llength $M(can_ev)]} { incr M(raw); incr M(filt); incr M(can_raw)
    } elseif {$M(can_miss) ne ""} { set M(can_last) 12; incr M(can_mc); incr M(can_mt); if {$M(can_mc) >= 2} { set M(can_fail) 1 }
    } else { set M(can_last) 1; set M(can_mc) 0; incr M(can_pass) } } }
proc can_page {sel} { global M
  if {$M(can_tgt) eq ""} { set tf 0; set tw 0; set tb 0; set val 0 } else { lassign $M(can_tgt) tf tw tb; set val [expr {[far_ok $tf] == 0 && $tw != 50}] }
  set pl [expr {[llength $M(can_ev)] > 0}]
  switch $sel {
    0 { return [expr {(($M(CTRL) >> 15) & 1) | (1 << 1) | ($val << 2) | ($pl << 3) | ($M(can_fail) << 4) | ($M(can_fail) << 5) | ($pl << 7) \
               | (($M(can_mc) & 0xF) << 8) | (($M(can_last) & 0xF) << 12) | (($M(can_pass) & 0xFFFF) << 16)}] }
    1 { return $tf }
    2 { return [expr {$tw | ($tb << 8)}] }
    3 { return [expr {($M(can_raw) & 0xFFFF) | (($M(can_mt) & 0xFF) << 16)}] } } }
proc after {ms args} { tick $ms }
rename clock ::_clock
proc clock {sub args} { if {$sub eq "milliseconds"} { return $::M(T) }; return [::_clock $sub {*}$args] }
proc do_start {} { global M DEV
  set M(rej) [far_ok $M(FAR)]; set M(det) 0; set M(detrun) 1
  if {$M(rej)} return
  if {!($M(CTRL) & 0x2)} return                           ;# no request: injection lost
  if {($M(CTRL) & 0x80) && $M(nohandoff) ne ""} return     ;# frozen without hand-off: lost
  set f $M(FAR); set w [expr {$M(WORD) & 0x7F}]
  if {[visible $f]} { incr M(raw); if {!$M(cap)} { set M(cap) 1; set M(capfar) [expr {$f + 2}] } }
  set m $M(MASK)
  foreach p $M(masked) { lassign $p pf pw pb; if {$pf == $f && $pw == $w} { set m [expr {$m & ~(1 << $pb)}] } }
  if {$M(rmw_flips) ne ""} { set m [expr {$m ^ 0x10}] }
  set DEV($f,$w) [expr {[dev $f $w] ^ $m}]
  set M(buf) {}; for {set i 0} {$i < 101} {incr i} { lappend M(buf) [expr {[golden $f $i] ^ [dev $f $i]}] }
  incr M(frames) }
proc mwr args { global M; tick 1
  lassign [lrange $args end-1 end] a v; set a [expr {$a}]; set v [expr {$v}]
  switch [format 0x%X $a] {
    0x43C00000 { set M(FAR) [expr {$v & 0x03FFFFFF}] }
    0x43C00004 { set M(WORD) $v }
    0x43C00008 { set M(MASK) $v }
    0x43C0000C { set old $M(CTRL); set M(CTRL) $v
      if {($v & 0x10000) && !($old & 0x10000)} { set M(can_tgt) [list $M(FAR) [expr {$M(WORD) & 0x7F}] [expr {($M(WORD) >> 8) & 0x1F}]] }
      if {($v & 0x4000) && !($old & 0x4000)} { set M(can_fail) 0; set M(can_mc) 0 }
      if {$v & 0x10} { set M(cap) 0; set M(CTRL) [expr {$M(CTRL) & ~0x10}] }
      if {($v & 0x4) && !($old & 0x4)} { do_start; if {!$M(rej)} { set M(CTRL) [expr {$M(CTRL) & ~0x4}] } } }
    default {} } }
proc mrd args { global M; tick 1
  if {$M(jtag_err_at) ne "" && $M(T) >= $M(jtag_err_at)} { set M(jtag_err_at) ""; error "Memory read error (mock)" }
  set a [expr {[lindex $args end]}]; set c $M(CTRL)
  switch [format 0x%X $a] {
    0x43C00000 { set v $M(FAR) }
    0x43C0000C { set v $c }
    0x43C00010 { set free [expr {($c & 0x80) && $M(nohandoff) eq ""}]
      set v [expr {1 | ($free << 4) | ($M(rej) << 6) | (($M(frames) & 0xFF) << 8) | (1 << 16) | ($M(cor) << 24)}] }
    0x43C00014 { set v [expr {$M(cap) << 1}] }
    0x43C00018 { set v $M(capfar) }
    0x43C0001C { set sel [expr {($c >> 8) & 7}]
      if {$c & 0x20000} { set v [can_page [expr {$sel & 3}]]
      } elseif {$c & 0x2000} { set v [lindex $M(buf) [expr {$M(WORD) & 0x7F}]]; if {$v eq ""} { set v 0 }
      } elseif {$c & 0x1000} { set v 0
      } else { set v [lindex [list [expr {($M(det) & 0x7FFFF) << 13}] [expr {$M(T) * 1000}] $M(frames) $M(raw) 0 $M(filt) 0 $M(ecdone)] $sel] } }
    default { set v 0 } }
  if {$M(stale) ne ""} { set r $M(last); if {$r eq ""} { set r 0 }; return $r }
  set M(last) $v; return $v }
foreach c {connect disconnect targets rst ps7_init ps7_post_config} { proc $c args {} }
proc fpga args { global DEV M; array unset DEV; array set DEV {}; set M(cap) 0; set M(rej) 0 }   ;# reprogramming clears the device
# under the model there is no hardware: board_up must not sleep through real seconds
proc mock_init {} { mreset }
