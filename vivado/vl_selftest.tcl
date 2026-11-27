# vl_selftest.tcl - offline unit test of the lib.tcl verdict layer.   tclsh vl_selftest.tcl
# No board: mrd/mwr/after/clock are replaced by a register-level model of the injector
# wrapper + a scrubber that scans, detects and corrects. Each test names the INPUT that
# must drive the verdict away from PASS, and fails the run if it does not.
#
# The model and its fault knobs are in vl_mock.tcl.
set here [file dirname [file normalize [info script]]]
source $here/vl_mock.tcl
source $here/lib.tcl
set BIT /dev/null

set nfail 0; set ntest 0
proc expect {name got want {note ""}} { global nfail ntest; incr ntest
  set ok [expr {$got eq $want}]; if {!$ok} { incr nfail }
  puts [format "%-4s %-46s verdict=%-10s (want %-10s) %s" [expr {$ok ? "ok" : "BAD"}] $name $got $want $note] }
proc note {d} { return [format "planted=%s det=%s corr=%s scan=%s void=%s" [dict get $d planted] [dict get $d detected] [dict get $d corrected] [dict get $d scanning] [expr {[llength [dict get $d void]] ? [join [dict get $d void] +] : "-"}]] }
set GOOD 0x001304; set F19 0x400988

puts "--- single-vector trials (vl_single) ---"
mreset; set d [vl_single $GOOD 20 0x8];                 expect "known-good vector" [dict get $d verdict] PASS [note $d]
mreset; set d [vl_single $GOOD 20 0x8 -rb 1];           expect "known-good vector, readback" [dict get $d verdict] PASS "exact=[dict get $d exact]"
mreset; set d [vl_single $F19 50 0x4];                  expect "guard: column 19 (dynamic)" [dict get $d verdict] REFUSED [note $d]
mreset; set d [vl_single 0x001E05 50 0x4];              expect "guard: column 60 (invalid)" [dict get $d verdict] REFUSED [note $d]
mreset; set M(masked) {{4868 20 3}}
        set d [vl_single $GOOD 20 0x8];                 expect "masked position (no memory cell)" [dict get $d verdict] NOTLANDED [note $d]
mreset; set M(stale) 1; set d [vl_single $GOOD 20 0x8]; expect "stale AXI reads (DAP wedge)" [dict get $d verdict] VOID [note $d]
mreset; set M(die_at) [expr {$M(T) + 330}]
        set d [vl_single $GOOD 20 0x8]
        set old [expr {[dict get $d detected] && [dict get $d rehits] <= 1 ? "PASS" : "FAIL"}]
                                                        expect "scan dies after the first capture" [dict get $d verdict] FAIL "[note $d]  | old rule (detected && rehits<=1) says $old"
mreset; set M(nocorrect) 1; set d [vl_single $GOOD 20 0x8]; expect "detected, never repaired" [dict get $d verdict] FAIL "[note $d] rehits=[dict get $d rehits] clean=[dict get $d clean]"
mreset; set M(silent) 1; set d [vl_single $GOOD 20 0x8 -rb 1]; expect "silent mis-correction, readback on" [dict get $d verdict] FAIL "exact=[dict get $d exact]"
mreset; set M(silent) 1; set d [vl_single $GOOD 20 0x8];  expect "silent mis-correction, readback OFF" [dict get $d verdict] PASS "<- known limit of the AXI-only verdict: needs -rb 1 or rb_jtag"
mreset; set DEV(9000,5) 0x1; set M(nocorrect) 1
        set d [vl_single $GOOD 20 0x8];                 expect "leftover upset before the trial" [dict get $d verdict] VOID [note $d]
mreset; set M(jtag_err_at) [expr {$M(T) + 400}]
        set d [vl_single $GOOD 20 0x8];                 expect "JTAG hard recovery inside the trial" [dict get $d verdict] VOID [note $d]
mreset; set d [vl_single $GOOD 20 0x8 -arm sham];       expect "sham arm (mask 0)" [dict get $d verdict] SHAM_OK [note $d]
mreset; set M(rmw_flips) 1; set d [vl_single $GOOD 20 0x8 -arm sham]; expect "sham arm, RMW itself flips a bit" [dict get $d verdict] SHAM_FP [note $d]
mreset; set d [vl_single $GOOD 20 0x8 -arm ctrl];       expect "true control (no injector activity)" [dict get $d verdict] CTRL_OK [note $d]
mreset; set M(spont_at) [expr {$M(T) + 200}]; set d [vl_single $GOOD 20 0x8 -arm ctrl]; expect "true control, spontaneous upset" [dict get $d verdict] CTRL_FP [note $d]
mreset; set M(die_at) [expr {$M(T) + 150}]; set d [vl_single $GOOD 20 0x8 -arm sham];   expect "sham arm, scan dies" [dict get $d verdict] SHAM_DEAD [note $d]
mreset; set d [vl_single $GOOD 20 0x8 -timed 1];        expect "timed injection (guard-refused re-Start)" [dict get $d verdict] PASS "hw_scan_us=[dict get $d hw_scan_us] timed_rej=$::VL(timed_rej)"
mreset; ctrl 0x41; set d [vl_single $GOOD 20 0x8];      expect "CTRL leak: HOLD left set by previous vector" [dict get $d verdict] PASS "ctrl after vl_pre = [format 0x%X $M(CTRL)]"
mreset; board_up; set d [vl_single $GOOD 20 0x8];       expect "reprog flag carried on the row" [dict get $d reprog] 1

puts "--- multi-frame events (vl_event) ---"
set EV {{0x001608 50 0x4} {0x001609 50 0x2} {0x00161A 92 0x08000000} {0x00161B 92 0x08000000}}
proc enote {d} { return [format "planted=%s landed=%s/%s seen=%s est=%s hof=%s exact=%s/%s scan=%s void=%s" [dict get $d planted] [dict get $d nlanded] [dict get $d nframes] [dict get $d seen_held] [dict get $d dirty_est] [dict get $d handoff_fail] [dict get $d nexact] [dict get $d nframes] [dict get $d scanning] [expr {[llength [dict get $d void]] ? [join [dict get $d void] +] : "-"}]] }
mreset; set d [vl_event $EV];                           expect "4-frame event, all land, corrected" [dict get $d verdict] CORRECTED [enote $d]
mreset; set d [vl_event $EV -land raw];                 expect "same, counter-only landing" [dict get $d verdict] CORRECTED [enote $d]
mreset; set d [vl_event $EV -mode frozen];              expect "same, frozen planting (default is plain since 2026-11-24)" [dict get $d verdict] CORRECTED [enote $d]
mreset; set d [vl_event [linsert $EV end {0x400988 50 0x4}]]; expect "one frame in a guarded column" [dict get $d verdict] REFUSED [enote $d]
mreset; set M(masked) {{5640 50 2}}
        set d [vl_event $EV];                           expect "one frame on a masked position" [dict get $d verdict] NOTLANDED [enote $d]
mreset; set M(masked) {{5640 50 2}}
        set d [vl_event $EV -land raw];                 expect "same, counter-only landing" [dict get $d verdict] NOTLANDED [enote $d]
mreset; set M(nohandoff) 1; set d [vl_event $EV -mode frozen]; expect "TEST_FREEZE hand-off fails" [dict get $d verdict] NOTLANDED [enote $d]
mreset; set M(nocorrect) 1; set d [vl_event $EV];       expect "planted, never repaired" [dict get $d verdict] FAILED [enote $d]
mreset; set M(die_at) [expr {$M(T) + 9000}]
        set d [vl_event $EV];                           expect "scan dies during the watch" [dict get $d verdict] FAILED "[enote $d] | old rule (dirty==0 && busy<50 && !skipped) says [expr {[llength [dict get $d dirty]] == 0 ? {corrected} : {dirty}}]"
mreset; set M(silent) 1; set d [vl_event $EV];          expect "silent mis-correction" [dict get $d verdict] FAILED [enote $d]
mreset; set M(stale) 1; set d [vl_event $EV];           expect "stale AXI reads" [dict get $d verdict] VOID [enote $d]
mreset; set d [vl_event $EV -rb words];                 expect "4-frame event, word-only readback" [dict get $d verdict] CORRECTED [enote $d]
mreset; set M(masked) {{5640 50 2}}
        set d [vl_event $EV -rb words];                 expect "masked position, word-only readback" [dict get $d verdict] NOTLANDED [enote $d]
mreset; set M(nocorrect) 1; set d [vl_event $EV -rb words]; expect "never repaired, word-only readback" [dict get $d verdict] FAILED [enote $d]

puts "--- classifier truth table (vl_verdict) ---"
foreach {void arm rej planted det cor scan want} {
  {}     inj 0 yes 1 1 1 PASS      {}     inj 0 yes 1 1 0 FAIL      {}     inj 0 yes 0 0 1 FAIL
  {}     inj 0 no  0 0 1 NOTLANDED {}     inj 2 refused 0 0 1 REFUSED {axi} inj 0 yes 1 1 1 VOID
  {axi}  inj 2 refused 0 0 1 VOID  {}     inj 0 yes 1 0 1 FAIL } {
  set d [dict create void $void arm $arm rej $rej planted $planted detected $det corrected $cor scanning $scan init1 1 drops_d 0 wd_d 0 fp 0]
  expect "void={$void} rej=$rej planted=$planted det=$det cor=$cor scan=$scan" [vl_verdict $d] $want }
set d [dict create void {} arm inj rej 0 planted yes detected 1 corrected 1 scanning 1 init1 1 drops_d 0 wd_d 1 fp 0]
expect "watchdog fired during the trial" [vl_verdict $d] FAIL
set d [dict create void {} arm inj rej 0 planted yes detected 1 corrected 1 scanning 1 init1 0 drops_d 0 wd_d 0 fp 0]
expect "golden store re-initialising (init=0)" [vl_verdict $d] FAIL
puts "--- canary-aware raw accounting, fabric canary running (2026-11-26) ---"
# the 1.19d accounting (e0ee75e): the two counters read a few JTAG accesses apart - kept here as the failing input
proc raw_static_1_19d {{ms 60}} {
  set a [raw_now]; set c [canary raw]; after $ms
  set d [d32 [raw_now] $a]; set d [expr {$d - (([canary raw] - $c) & 0xFFFF)}]
  return [expr {$d == 0}] }
proc can_up {ph} { global M; mreset; set M(can_phase) $ph; canary target 0x401B01 48 15; canary on }
can_up 500; set s0 [raw_snap]; after 3000; set s1 [raw_snap]; set cs [canary_status]
expect "model: 3 s canary ON, clean device" "[dict get $cs passes] [raw_excl $s0 $s1]" "3 0" "raw+[d32 [lindex $s1 0] [lindex $s0 0]] canary raw+[expr {[lindex $s1 1] - [lindex $s0 1]}] brief=[canary_brief]"
set bad_old {}; set bad_new {}
for {set ph 0} {$ph <= 250} {incr ph} {
  can_up $ph; if {![raw_static_1_19d 100]} { lappend bad_old $ph }
  can_up $ph; if {![raw_static 100]} { lappend bad_new $ph } }
expect "1.19d raw_static, clean device, phases 0..250" [expr {[llength $bad_old] > 0 ? "NOT_CLEAN" : "clean"}] NOT_CLEAN "failing phases (ms enable->plant): {$bad_old} - the race of the r119d pins block"
expect "raw_snap raw_static, clean device, phases 0..250" [expr {[llength $bad_new] ? "NOT_CLEAN" : "clean"}] clean "failing phases {$bad_new}; seqlock retries $::VL(raw_retries)"
set miss {}
for {set ph 0} {$ph <= 250} {incr ph 5} { can_up $ph; set M(nocorrect) 1; set DEV(5000,7) 0x4; if {[raw_static 100]} { lappend miss $ph } }
expect "raw_snap raw_static, REAL dirty frame + canary" [expr {[llength $miss] ? "clean" : "NOT_CLEAN"}] NOT_CLEAN "phases where the real event was hidden: {$miss}"
set fp {}; set ok 0; set ::VL(canary_hw) 1; set ::VL(canary) {0x401A84 20 3}
for {set ph 0} {$ph <= 300} {incr ph 10} { can_up $ph; set d [vl_sup_trial 0x401000 10 3 -arm ctrl -window 1500]
  if {[dict get $d verdict] eq "CTRL_OK"} { incr ok } else { lappend fp "$ph:[dict get $d verdict]:raw_d=[dict get $d raw_d]" } }
expect "vl_sup_trial ctrl, canary_hw 1, phases 0..300" [expr {[llength $fp] ? "CTRL_FP" : "CTRL_OK"}] CTRL_OK "$ok ok; {$fp}; last can=[dict get $d can] sf_src=[dict get $d sf_src]"
set ok 0; set nf {}
for {set ph 0} {$ph <= 300} {incr ph 10} { can_up $ph; set d [vl_sup_trial 0x001304 20 3 -arm inj -window 1500]
  if {[dict get $d verdict] eq "ALIVE_HEALED"} { incr ok } else { lappend nf "$ph:[dict get $d verdict]" } }
expect "vl_sup_trial inj (healed), canary_hw 1" [expr {[llength $nf] ? "ALIVE_UNHEALED" : "ALIVE_HEALED"}] ALIVE_HEALED "$ok ok; {$nf}"
set ::VL(canary_hw) 0
# a record trial IN the canary's own frame with the default canary_hw 0 (canary suspended): its events must count
can_up 300; set d [vl_single 0x401B01 20 0x8]; expect "canary_hw 0, trial in the canary's frame" [dict get $d verdict] PASS "raw_d=[dict get $d raw_d] [note $d]"
can_up 300; set M(nocorrect) 1; set d [vl_single 0x401B01 20 0x8]; expect "  same, never repaired" [dict get $d verdict] FAIL "raw_d=[dict get $d raw_d] clean=[dict get $d clean] [note $d]"
can_up 100; set M(can_miss) 1; after 1800
expect "canary MISS_BUSY x2 -> canary_fail, attribution" "[canary_brief] [sf_source]" "e1v1p0f1c10/m2/MISS_BUSY=12/n0/t2/r6 can" ""
mreset; expect "no canary wanted: brief / sf_source" "[canary_brief] [sf_source]" "- -" ""
puts [format "=== vl_selftest: %d checks, %d BAD ===" $ntest $nfail]
exit [expr {$nfail ? 1 : 0}]
