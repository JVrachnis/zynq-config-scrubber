# pins_selftest.tcl - offline test of pins.tcl and of the pins-only supervisor trial (pins_sup.tcl ps_trial).
#   tclsh pins_selftest.tcl          (no board, no xsdb)
# Model = vl_mock.tcl (injector wrapper + scanning / correcting scrubber) plus the PS side of the two pins:
#   HEARTBEAT toggles every 3 virtual ms while the model scans (stops with die_at / pause / freeze / request),
#   SELF_FAULT rises at PM(sf_at); GPIO bank-2 data / edge latch and the TTC0 count are derived from them.
# Extra knobs: PM(sf_at) virtual ms; PM(blind_at) from this ms on the scrubber captures nothing (canary fails, scan
# and heartbeat go on = the "BLIND, heartbeat moving" class); PM(slow) extra virtual ms per pin read (stalled host).
set here [file dirname [file normalize [info script]]]
source $here/vl_mock.tcl
array set PM {hb 0 latch 0 ttc 0 sf_at "" blind_at "" slow 0 ttc_run 0}
rename tick mock_tick
proc tick {ms} { global M PM
  for {set i 0} {$i < $ms} {incr i} { mock_tick 1
    set c $M(CTRL)
    set scanning [expr {!($c & 0x80) && !($c & 0x20) && !($c & 0x2) && ($M(die_at) eq "" || $M(T) < $M(die_at))}]
    if {$scanning && $M(T) % 3 == 0} { set PM(hb) [expr {!$PM(hb)}]; set PM(latch) 1; if {$PM(hb) && $PM(ttc_run)} { incr PM(ttc) } }
    if {$PM(blind_at) ne "" && $M(T) >= $PM(blind_at)} { set M(cap) 0 } } }
rename mrd mock_mrd; rename mwr mock_mwr
proc mrd args { global M PM; set a [expr {[lindex $args end]}]
  if {$a >= 0x43C00000 && $a < 0x43C10000} { return [mock_mrd {*}$args] }
  tick [expr {1 + $PM(slow)}]
  switch [format 0x%X $a] {
    0xE000A068 { return [expr {$PM(hb) | ((($PM(sf_at) ne "" && $M(T) >= $PM(sf_at)) || $M(can_fail)) << 1)}] }
    0xE000A298 { return $PM(latch) }
    0xF800012C { return 0x01EC044D }
    0xF8001018 { return [expr {$PM(ttc) & 0xFFFF}] }
    default { return 0 } } }
proc mwr args { global PM; lassign [lrange $args end-1 end] a v; set a [expr {$a}]
  if {$a >= 0x43C00000 && $a < 0x43C10000} { return [mock_mwr {*}$args] }
  tick 1
  if {$a == 0xE000A298 && ($v & 1)} { set PM(latch) 0 }
  if {$a == 0xF800100C} { set PM(ttc_run) [expr {!($v & 1)}]; if {$v & 0x10} { set PM(ttc) 0 } } }
set ::PSUP_NORUN 1
source $here/pins_sup.tcl
set BIT /dev/null
set nfail 0; set ntest 0
proc expect {name got want {note ""}} { global nfail ntest; incr ntest
  set ok [expr {$got eq $want}]; if {!$ok} { incr nfail }
  puts [format "%-4s %-58s got=%-12s want=%-12s %s" [expr {$ok ? "ok" : "FAIL"}] $name $got $want $note] }
proc fresh {} { global PM; mreset; array set PM {sf_at "" blind_at "" slow 0}; pins_init; after 20 }

fresh; set s [pins_sample 200]
expect "sample healthy: both levels" [expr {[dict get $s hb0] > 40 && [dict get $s hb1] > 40}] 1 $s
expect "sample healthy: SELF_FAULT never" [dict get $s sf] 0
expect "alive healthy" [pins_alive] 1 $::PINS(last)
expect "check healthy: no alarm" [lindex [pins_check] 0] ""
expect "edge latch healthy (10 ms)" [pins_edge 10] 1
expect "ttc counts rising edges" [expr {[lindex [pins_ttc_rate 300] 0] > 30}] 1
fresh; set PM(slow) 61
expect "alive healthy, stalled host (62 ms per read)" [pins_alive] 1 $::PINS(last)
fresh; set M(die_at) [expr {$M(T) + 5}]; after 10
expect "alive, scan dead" [pins_alive] 0 $::PINS(last)
expect "  ... decided only after T and minN" [expr {[lindex $::PINS(last) 1] >= $::PINS(minN) && [lindex $::PINS(last) 2] >= $::PINS(T)}] 1
expect "check, scan dead: HB" [lindex [pins_check] 0] HB
expect "edge latch, scan dead" [pins_edge 10] 0
expect "ttc, scan dead" [lindex [pins_ttc_rate 100] 0] 0
fresh; set M(die_at) [expr {$M(T) + 5}]; set PM(slow) 61; after 10
expect "scan dead + stalled host: still >= minN reads" [expr {![pins_alive] && [lindex $::PINS(last) 1] >= $::PINS(minN)}] 1 $::PINS(last)
fresh; set PM(sf_at) $M(T)
expect "check, SELF_FAULT: SF" [lindex [pins_check] 0] SF
set M(die_at) $M(T); after 5
expect "check, both: SF+HB" [lindex [pins_check] 0] SF+HB
fresh; ctrl 0x21; after 5
expect "scan paused (CTRL b5): not alive" [pins_alive] 0
ctrl 0x1; after 5
expect "pause released: alive" [pins_alive] 1

# the trial: verdict of the AXI supervisor (truth label) against the pins-only alarm
proc tr {args} { set d [ps_trial 0x401000 10 3 {*}$args]; foreach k {far word bit kind} v {0x401000 10 3 t} { dict set d $k $v }; return $d }
proc pn {d} { return "[dict get $d pin_first]@[dict get $d pin_ms] hb=[dict get $d pin_hb_ms] sf=[dict get $d pin_sf_ms] axi=[dict get $d axi]@[dict get $d alarm_ms_ub] obs=[dict get $d pin_obs_ms] edge0=[dict get $d pin_edge0]/[dict get $d pin_checks] ttc=[dict get $d pin_ttc_d]" }
fresh; set d [tr -arm inj -window 1500]
expect "trial healthy: ALIVE_HEALED" [dict get $d verdict] ALIVE_HEALED [pn $d]
expect "  no pin alarm" [dict get $d pin_first] -
expect "  edge latch never empty" [dict get $d pin_edge0] 0
fresh; set d [tr -arm ctrl -window 1500]
expect "trial ctrl: CTRL_OK, no pin alarm" "[dict get $d verdict] [dict get $d pin_first]" "CTRL_OK -" [pn $d]
fresh; set d [tr -arm sham -window 1500]
expect "trial sham: SHAM_OK, no pin alarm" "[dict get $d verdict] [dict get $d pin_first]" "SHAM_OK -" [pn $d]
fresh; set M(die_at) [expr {$M(T) + 700}]; set d [tr -arm inj -window 3000]
expect "trial scan dies: DEAD" [dict get $d verdict] DEAD [pn $d]
expect "  pins alarm HB" [dict get $d pin_first] HB
expect "  observed past the escalation time (13.5 s)" [expr {[dict get $d pin_obs_ms] >= 13500}] 1
fresh; set M(die_at) [expr {$M(T) + 700}]; set PM(sf_at) [expr {$M(T) + 11400}]; set d [tr -arm inj -window 3000]
expect "trial scan dies, SELF_FAULT 10.7 s later: HB first" [dict get $d pin_first] HB [pn $d]
expect "  SELF_FAULT time recorded" [expr {[dict get $d pin_sf_ms] > 9000}] 1
fresh; set PM(blind_at) [expr {$M(T) + 700}]; set d [tr -arm inj -window 4000]
expect "trial blind, heartbeat moving: BLIND" [dict get $d verdict] BLIND [pn $d]
expect "  pins do NOT alarm (the pin-missed class)" [dict get $d pin_first] -
fresh; set PM(blind_at) [expr {$M(T) + 700}]; set PM(sf_at) [expr {$M(T) + 900}]; set d [tr -arm inj -window 4000]
expect "trial blind + hit storm: SF" "[dict get $d verdict] [dict get $d pin_first]" "BLIND SF" [pn $d]
fresh; set PM(sf_at) [expr {$M(T) + 900}]; set d [tr -arm ctrl -window 1500]
expect "ctrl with SELF_FAULT raised: pin false alarm is reported" "[dict get $d verdict] [dict get $d pin_first]" "CTRL_OK SF" [pn $d]
ps_row 1 $d
# 2026-11-26: fabric canary running through the trials (canary_hw 1): no harness false alarm at any canary phase,
# and a canary_fail is attributed (sf_src=can, canary page MISS_BUSY=12)
set ::VL(canary_hw) 1; set bad {}
foreach arm {ctrl sham inj} want {CTRL_OK SHAM_OK ALIVE_HEALED} {
  for {set ph 0} {$ph <= 300} {incr ph 15} { fresh; set M(can_phase) $ph; canary target 0x401B01 48 15; canary on
    set d [tr -arm $arm -window 1500]; if {"[dict get $d verdict] [dict get $d pin_first]" ne "$want -"} { lappend bad "$arm@$ph:[dict get $d verdict]:[dict get $d pin_first]:raw_d=[dict get $d raw_d]" } } }
expect "canary ON through ctrl/sham/inj trials, phases 0..300" [llength $bad] 0 "{$bad} last can_end=[dict get $d can_end]"
fresh; set M(can_phase) 100; set M(can_miss) 1; canary target 0x401B01 48 15; canary on; set d [tr -arm ctrl -window 3000]
expect "canary MISS_BUSY x2: SF pin, attributed to the canary" "[dict get $d pin_first] [dict get $d sf_src] [lindex [split [dict get $d can_sf] /] 2]" "SF can MISS_BUSY=12" [pn $d]
ps_row 2 $d
set ::VL(canary_hw) 0
puts "=== pins_selftest: $ntest tests, $nfail failed ==="
exit [expr {$nfail != 0}]
