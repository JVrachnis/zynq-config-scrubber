# Shared board-script library (2026-09-03). Source after `connect`.
#
# Register map (0x43C0_0000):
#   0x00 FAR  0x04 word  0x08 mask  0x0C CTRL  0x10 STATUS  0x14 CAPFLAGS
#   0x18 CAP_FAR  0x1C CAP_SYN / debug word (CTRL[10:8] selects)
# CTRL: b0 enable  b1 start  b2 reset  b4 ack-capture  b5 scan_pause
#       b6 HOLD_CORRECTION  b7 TEST_FREEZE  b11 FREEZE_CLK
# STATUS: b0 synced b1 busy b4 ICAP_FREE(released AND parked) b5 ICAP_IDLE
#         [15:8] scan_counter (config-port activity, any client) b16 init
# CAPFLAGS: b1 = capture held; [23:19] recovery word:
#         b19 wd_fires parity  b20..21 init_drops  b22 handoff_timeout  b23 tf_release

# Rev. 1.17: the tree this library lives in (so a worktree runs its own scripts, ps7_init and
# reports its own revision). env HROOT overrides.
set ::HROOT [file dirname [file dirname [file normalize [info script]]]]
if {[info exists ::env(HROOT)] && $::env(HROOT) ne ""} { set ::HROOT $::env(HROOT) }
set BIT   $::HROOT/bitstream/scrubber_injection_wrapper.bit
# 2026-11-23: env HBIT selects the bitstream for every script without copying over
# bitstream/scrubber_injection_wrapper.bit (which made old logs un-attributable).
if {[info exists ::env(HBIT)] && $::env(HBIT) ne ""} { set BIT $::env(HBIT) }
set PS7   $::HROOT/vivado/scrubber2025/scrubber2025.gen/sources_1/bd/scrubber_injection/ip/scrubber_injection_processing_system7_0_0/ps7_init.tcl

# --- DAP recovery: the sequence that has worked every time this session ------
proc select_arm {} {
  if {[catch {targets -set -filter {name =~ "ARM*#0"}}]} {
    puts "DAP wedged - recovering"
    catch {targets -set 1}
    catch {rst -system}
    after 2000
    targets -set -filter {name =~ "ARM*#0"}
  }
}

# ps7_init.tcl defines its tables as globals; it must be sourced at file level
# (skipped under the offline mock, vl_selftest.tcl)
if {![info exists ::VL_MOCK]} { source $PS7 }

proc board_up {} {
  global BIT
  # verdict layer: every (re)program is recorded; the next trial row carries reprog=1
  set ::VL(reprog) 1; set ::VL(attached) 0; incr ::VL(nboard_up)
  for {set attempt 0} {$attempt < 3} {incr attempt} {
    select_arm
    fpga $BIT
    ps7_init; ps7_post_config
    if {[catch {
      ::_mwr -force 0xF8007000 0x4600E07F
      ::_mwr -force 0x43C0000C 0x1; after 4; ::_mwr -force 0x43C0000C 0x7; after 60; ::_mwr -force 0x43C0000C 0x1
    } err]} {
      puts "board_up: AXI access failed ($err) - DAP recovery, attempt [expr {$attempt+1}]"
      catch {targets -set 1}; catch {rst -system}; after 3000
      continue
    }
    after 1500
    return
  }
  error "board_up: DAP did not recover"
}

# --- every JTAG access retries once through DAP recovery ("Invalid context",
# APB AP transaction error) instead of killing a 30-minute campaign ------------
if {[info commands ::_mrd] eq ""} { rename mrd ::_mrd; rename mwr ::_mwr }
set ::IN_RECOVERY 0
if {![info exists ::VL(nboard_up)]} { array set ::VL {reprog 0 jtag 0 nboard_up 0 njtag 0} }
proc hard_recover {} {
  if {$::IN_RECOVERY} { return }
  set ::IN_RECOVERY 1
  # verdict layer: a JTAG recovery inside a trial makes that trial VOID (it silently
  # reprogrammed the board mid-measurement in the September logs)
  set ::VL(jtag) 1; incr ::VL(njtag)
  puts "JTAG: hard recovery (reconnect + rst -system + reprogram)"
  for {set k 0} {$k < 4} {incr k} {
    catch {disconnect}; after 1500
    if {[catch {connect}]} { after 3000; continue }
    after 1000
    catch {targets -set 1}; catch {rst -system}; after 3000
    if {![catch {board_up}]} { puts "JTAG: recovered on attempt [expr {$k+1}]"; break }
    after 3000
  }
  set ::IN_RECOVERY 0
}
proc mrd args { if {[catch {set r [::_mrd {*}$args]} e]} {
    puts "JTAG: mrd failed ($e)"; hard_recover; set r [::_mrd {*}$args] }; return $r }
proc mwr args { if {[catch {set r [::_mwr {*}$args]} e]} {
    puts "JTAG: mwr failed ($e)"; hard_recover; set r [::_mwr {*}$args] }; return $r }

# --- register helpers ---------------------------------------------------------
# ctrl remembers the last value written so that cc (capture ack) can pulse
# bit4 WITHOUT dropping HOLD/TEST_FREEZE/FREEZE_CLK. An earlier cc that wrote
# a bare 0x1 silently released HOLD_CORRECTION on the first ack, which made
# HOLD look broken (2026-09-03, period3.tcl).
set ::CTRLBASE 0x1
# Rev. 1.19: while the in-fabric canary is wanted on (::CANARY_KEEP), every CTRL base keeps bit 15
if {![info exists ::CANARY_KEEP]} { set ::CANARY_KEEP 0; set ::CANARY_ON 0 }
proc ctrl {v}  { if {$::CANARY_KEEP} { set v [expr {$v | 0x8000}] }; set ::CTRLBASE $v; mwr -force 0x43C0000C $v }
proc stat {}   { return [mrd -force -value 0x43C00010] }
proc capf {}   { return [mrd -force -value 0x43C00014] }
proc capfar {} { return [expr {[mrd -force -value 0x43C00018] & 0xFFFFFF}] }
proc free {}   { return [expr {([stat]>>4)&1}] }
proc busy {}   { return [expr {([stat]>>1)&1}] }
proc init {}   { return [expr {([stat]>>16)&1}] }
proc sc {}     { return [expr {([stat]>>8)&0xFF}] }
proc wdpar {}  { return [expr {([capf]>>19)&1}] }
proc initdrops {} { return [expr {([capf]>>20)&3}] }
proc hto {}    { return [expr {([capf]>>22)&1}] }
proc tfrel {}  { return [expr {([capf]>>23)&1}] }
# Rev. 1.17 CAPFLAGS fields (0x14): b3 self_fault (hit storm, sticky) b4 veto sticky
#   [8:5] veto count mod 16  [12:9] handler re-count aborts mod 16  b13 buffer-abort sticky.
#   CTRL b14 (sf_ack) clears b3, b4 and b13; the two counters never clear (take differences).
#   All read 0 on bitstreams older than Rev. 1.16/1.17.
proc sf {}       { return [expr {([capf]>>3)&1}] }
proc vetoinfo {{v ""}} { if {$v eq ""} { set v [capf] }
  return [dict create sf [expr {($v>>3)&1}] vsticky [expr {($v>>4)&1}] veto [expr {($v>>5)&0xF}] recount [expr {($v>>9)&0xF}] fbuf [expr {($v>>13)&1}]] }
proc guardstr {{v ""}} { set g [vetoinfo $v]
  return [format "sf=%d vsticky=%d veto=%d recount=%d fbuf=%d" [dict get $g sf] [dict get $g vsticky] [dict get $g veto] [dict get $g recount] [dict get $g fbuf]] }
# Rev. 1.18 watchdog status (0x14): b14 wd_unrecoverable (sticky: the watchdog fired
#   ::WD(max_fires) times in a row without a completed sweep and stopped resetting; raw reset or
#   sf_ack clears it and re-arms the watchdog)  b15 heartbeat (toggles per completed sweep, the
#   wrapper pin HEARTBEAT)  [18:15] completed sweeps mod 16.  All read 0 before Rev. 1.18.
#   ::WD holds the RTL defaults (scrubber_ip_pkg): keep in step with the bitstream under test.
array set ::WD {timeout_ms 2684 ep_factor 4 abs_factor 8 max_fires 3}
proc wd_longest_ms {} { return [expr {$::WD(timeout_ms) * $::WD(abs_factor)}] }
proc wdunrec {{v ""}} { if {$v eq ""} { set v [capf] }; return [expr {($v>>14)&1}] }
proc sweeps  {{v ""}} { if {$v eq ""} { set v [capf] }; return [expr {($v>>15)&0xF}] }
# which watchdog hold-offs are asserted NOW, from the live word and CTRL: pause (CTRL b5,
# unbounded), freeze (CTRL b7, unbounded, TEST builds), clk (CTRL b11: core clock stopped, the
# watchdog with it, TEST builds), inj_req / inj_grant (bounded by the absolute limit), episode
# (handler busy, or algorithm request/grant with err_corr_busy: bounded by the episode limit)
proc wdholds {{l ""}} { if {$l eq ""} { set l [live] }; set c [mrd -force -value 0x43C0000C]; set h {}
  if {$c & 0x20} { lappend h pause }; if {$c & 0x80} { lappend h freeze }; if {$c & 0x800} { lappend h clk }
  if {($l>>25)&1} { lappend h inj_req }; if {($l>>26)&1} { lappend h inj_grant }
  if {($c & 0x2) && !(($l>>25)&1)} { lappend h inj_REVOKED }  ;# CTRL b1 up, not at the arbiter: revoked by a fire (no hold-off)
  if {(($l>>4)&1) || ((($l>>5)&3) && (($l>>31)&1))} { lappend h episode }
  if {![llength $h]} { return none }; return [join $h +] }
proc wdinfo {} { set c [capf]; set l [live]
  return [format "wd_fires=%d unrec=%d sf=%d sweeps=%d holds=%s live=0x%08x %s" [expr {$l&7}] [wdunrec $c] \
    [expr {($c>>3)&1}] [sweeps $c] [wdholds $l] $l [recword]] }
proc sf_ack {}   { set b $::CTRLBASE; mwr -force 0x43C0000C [expr {$b | 0x4000}]; after 3; mwr -force 0x43C0000C $b }
proc cc {}     { set b $::CTRLBASE; mwr -force 0x43C0000C [expr {$b | 0x10}]; after 3; mwr -force 0x43C0000C $b }
proc drain {}  { for {set i 0} {$i<60} {incr i} { if {[capf]&2} { cc } else { break } } }

# --- freeze / thaw with the hand-off ASSERTED, not assumed -------------------
proc wait_free {ms} { set t [clock milliseconds]
  while {[clock milliseconds]-$t < $ms} { if {[free]} { return 1 }; after 5 }; return 0 }

# returns 1 on success; on failure leaves the board unfrozen and returns 0
proc freeze {} {
  ctrl 0x81
  if {![wait_free 500]} {
    puts "HANDOFF FAILED (timeout=[hto] tf_release=[tfrel] busy=[busy]) - not freezing"
    ctrl 0x1; after 200
    return 0
  }
  ctrl 0x881; after 20
  return 1
}
proc thaw {{base 0x1}} { ctrl $base; after 100 }

# single-bit XOR injection with CTRL base held throughout.
#
# Raise REQUEST (bit1) first and START (bit2) only after the arbiter has had
# time to grant. Writing both in one AXI word works for the first injection
# after a hand-off and fails for every later one under the same freeze
# (pair.tcl: second injection lost 15/16; pair2.tcl: request-then-start 8/8).
# The arbiter's rotating priority takes a variable number of cycles to reach
# the injector channel and the injector's Start handling races it.
proc inject {base far word mask} {
  mwr -force 0x43C00000 $far; mwr -force 0x43C00004 $word; mwr -force 0x43C00008 $mask
  ctrl $base; after 3
  ctrl [expr {$base | 0x2}]; after 20          ;# request, wait for grant
  ctrl [expr {$base | 0x6}]; after 30          ;# start
  ctrl $base; after 20 }

# poll for a capture at exactly $target; returns ms-to-first-hit or -1
proc first_hit {target ms} {
  set t [clock milliseconds]
  while {[clock milliseconds]-$t < $ms} {
    if {[capf]&2} {
      if {[capfar] == $target} { return [expr {[clock milliseconds]-$t}] }
      cc }
    after 8 }
  return -1 }

# count captures at $target over a window (do not break on first)
proc hits_in {target ms} {
  set t [clock milliseconds]; set n 0
  while {[clock milliseconds]-$t < $ms} {
    if {[capf]&2} { if {[capfar] == $target} { incr n }; cc }
    after 8 }
  return $n }

# every distinct captured FAR over a window
proc collect {ms} { set t [clock milliseconds]; set S {}
  while {[clock milliseconds]-$t < $ms} {
    if {[capf]&2} { set f [capfar]
      if {[lsearch -exact $S $f] < 0} { lappend S $f }; cc }
    after 8 }
  return $S }

# live core word (Rev. 1.11): CTRL bit12 selects it at 0x1C, but the read mux
# only leaves the historical overlay when CTRL[10:8] is nonzero - so set both.
# [7:0] wd_fires [8] sh_busy [9] alg req [10] alg grant [11] pcalc req
# [12] pcalc grant [13] icap_busy [14] init [15] poisoned [17:16] scan_state
# [23:18] wd_cnt(23:18) [31:24] alg_dbg
proc live {} { set b $::CTRLBASE
  mwr -force 0x43C0000C [expr {$b | 0x1200}]; set v [mrd -force -value 0x43C0001C]
  mwr -force 0x43C0000C $b; return $v }
proc livestr {v} {
  set st [lindex {IDLE ARB GRANT END} [expr {($v>>14)&3}]]
  return [format "wd=%d skip=%d sh=%d alg=%d/%d pc=%d/%d inj=%d/%d icap=%d init=%d poi=%d scan=%d arb=%s sel=%d 1hot=%03b grant=%03b g=%d alg_dbg=%02x" \
    [expr {$v&0x7}] [expr {($v>>3)&1}] [expr {($v>>4)&1}] [expr {($v>>5)&1}] [expr {($v>>6)&1}] [expr {($v>>7)&1}] [expr {($v>>8)&1}] \
    [expr {($v>>25)&1}] [expr {($v>>26)&1}] [expr {($v>>9)&1}] [expr {($v>>10)&1}] [expr {($v>>11)&1}] [expr {($v>>12)&3}] \
    $st [expr {($v>>16)&3}] [expr {($v>>18)&7}] [expr {($v>>21)&7}] [expr {($v>>24)&1}] [expr {($v>>27)&0x1F}]] }

proc wdf {}     { return [expr {[live] & 0x7}] }
# --- frame readback (Rev. 1.14): a mask-0 injection captures the frame into the
# injector's buffer without changing it; CTRL bit13 + nonzero CTRL[10:8]
# exposes buffer word 0x04 at 0x1C.  readframe returns 101 words.
proc readframe {far {base 0x1}} {
  set cw [canary_suspend]   ;# Rev. 1.19: the canary shares the injector's frame buffer
  inject $base $far 0 0x0
  set out {}
  # 2026-11-23: the buffer select (CTRL bit13) is written once, not per word - 2 JTAG
  # accesses per word instead of 3 (a readback is ~200 accesses; they dominate every
  # readback-verified trial)
  mwr -force 0x43C0000C [expr {$base | 0x2200}]
  for {set w 0} {$w < 101} {incr w} {
    mwr -force 0x43C00004 $w
    lappend out [mrd -force -value 0x43C0001C]
  }
  mwr -force 0x43C0000C $base
  canary_resume $cw
  return $out }
proc framediff {a b} { set d {}
  for {set w 0} {$w < 101} {incr w} { set x [expr {[lindex $a $w] ^ [lindex $b $w]}]
    if {$x} { lappend d [format "w%d:0x%08X" $w $x] } }
  return $d }

# readwords: like readframe, but only the listed words (returns a list in the same
# order). ~6 JTAG accesses + 2 per word instead of ~210: the fast landing / restore check
# of vl_event -rb words. The frame's other words are then covered only by the ECC
# (raw counter quiet) and by the independent whole-device readback (rb_cycle.sh).
proc readwords {far words {base 0x1}} {
  set cw [canary_suspend]
  inject $base $far 0 0x0
  set out {}
  mwr -force 0x43C0000C [expr {$base | 0x2200}]
  foreach w $words { mwr -force 0x43C00004 $w; lappend out [mrd -force -value 0x43C0001C] }
  mwr -force 0x43C0000C $base
  canary_resume $cw
  return $out }

proc recword {} { return [format "wd=%d drops=%d hto=%d rel=%d init=%d" [wdpar] [initdrops] [hto] [tfrel] [init]] }

# =============================================================================
# VERDICT LAYER  (2026-11-23, after campaign/2026-11-23_audit/METHODS_AUDIT.md)
# =============================================================================
# Every campaign script takes its verdict from here. Rules it enforces:
#
#  VOID       the trial is not evidence: AXI read path insane before or after
#             (stale/garbage reads after a DAP wedge), a JTAG hard recovery
#             happened inside the trial, the baseline was already dirty (raw ECC
#             error counter moving before anything was planted) or the scan was
#             already dead before the trial. Never PASS, never FAIL.
#  REFUSED    the Rev 1.15 injector guard refused the Start (STATUS[7:6]:
#             1 = invalid frame, 2 = dynamic column 19-24). Nothing was planted.
#  NOTLANDED  Start accepted but no evidence that a bit changed: raw ECC-error
#             counter did not move, no capture at FAR+2 (and, with readback,
#             frame diff != mask). Masked / unimplemented positions end here.
#  PASS/FAIL  only for trials with planted=yes. "corrected" requires ALL of:
#             detected, zero re-captures after the first one is acked, raw
#             counter static at the end (no ECC error left anywhere), the scan
#             ALIVE at the end (frame counter advancing - a dead scrubber also
#             shows "no re-capture"), and - when readback is on - the frame
#             identical to its pre-injection image.
#  SHAM_OK / SHAM_FP   sham arm: the whole procedure with mask 0 (a real
#             read-modify-write of the frame, no flip). Any capture / raw count
#             is a false positive of the harness itself.
#  CTRL_OK / CTRL_FP   true-control arm: no injector activity at all.
#
# Every row carries: planted (yes|no|refused|partial|sham|none), detected,
# corrected, scanning, void (reason list or -), reprog (board was reprogrammed
# since the previous row).  CTRL is reset to the trial's base by vl_pre, so no
# HOLD/FREEZE bit can leak from one vector into the next.
#
# Hardware evidence used (injector wrapper, 0x1C through CTRL[10:8]):
#   1 us_timer  2 frames_ctr (frames read by ANY ICAP client)
#   3 dcnt0 = raw ECCERROR events (counts under HOLD too)   5 dcnt2 = filtered
#   7 dcnt4 = error_correction_done edges
# Unit test without a board: tclsh vl_selftest.tcl   (every class shown reachable)
set ::VL_REV "vl3-2026-11-24-r117"   ;# vl1-2026-11-23 + list/bitstream check, ATTACHED header, vl_event default -mode plain
set ::VL(frames_per_pass) 3251      ;# type-0 frames the scrubber scans (1317 top + 1934 bottom)
set ::VL(scan_min) 50               ;# frames in a 30 ms window below which the scan is "dead" (alive: >5000)
set ::VL(badfar) 0x001E00           ;# column 60: not a frame; the guard refuses it (inject_timed)

proc d32 {a b} { return [expr {($a - $b) & 0xFFFFFFFF}] }
# debug word select; the CTRL base (incl. HOLD/FREEZE bits) is restored
proc dbgw {sel} { set b $::CTRLBASE
  mwr -force 0x43C0000C [expr {($b & ~0x3700) | ($sel << 8)}]
  set v [mrd -force -value 0x43C0001C]; mwr -force 0x43C0000C $b; return $v }
proc us_now {}     { return [dbgw 1] }
proc frames_now {} { return [dbgw 2] }
proc raw_now {}    { return [dbgw 3] }
proc filt_now {}   { return [dbgw 5] }
proc ecdone_now {} { return [dbgw 7] }
proc rejflags {}   { return [expr {([stat] >> 6) & 3}] }
proc rejname {r}   { return [lindex {ok refused_invalid refused_dynamic refused_both} $r] }
# det_cnt: us from the last rising edge of the Start REGISTER BIT to the capture latch
proc detcnt_us {}  { set b $::CTRLBASE; mwr -force 0x43C0000C [expr {$b & ~0x3700}]
  set v [expr {([mrd -force -value 0x43C0001C] >> 13) & 0x7FFFF}]; mwr -force 0x43C0000C $b; return $v }
proc corcnt_us {}  { return [expr {(([stat] >> 24) & 0xFF) * 4}] }

# (a) AXI read-path sanity. Returns {} when sane, else the list of failed checks.
#   far_wr   three different patterns written to the FAR register must read back
#            (a stale read path returns the previous word)
#   ctrl_rb  CTRL must read back as last written (bits 2 and 4 self-clear)
#   us_stuck / us_jump  the free-running us timer must advance by about the host
#            sleep between two reads
proc axi_sane {} { set bad {}
  set keep [mrd -force -value 0x43C00000]
  foreach v {0x00123456 0x002BCDEF 0x00000000} { mwr -force 0x43C00000 $v
    if {([mrd -force -value 0x43C00000] & 0x03FFFFFF) != $v} { lappend bad far_wr; break } }
  mwr -force 0x43C00000 $keep
  if {(([mrd -force -value 0x43C0000C] ^ $::CTRLBASE) & 0xFFFFFFEB) != 0} { lappend bad ctrl_rb }
  set h1 [clock milliseconds]; set t1 [us_now]; after 5; set t2 [us_now]; set h2 [clock milliseconds]
  set d [d32 $t2 $t1]
  if {$d < 1000} { lappend bad us_stuck } elseif {$d > ($h2 - $h1 + 50) * 1000} { lappend bad us_jump }
  return $bad }

# (c) scan-alive: frames read through the ICAP in a window with NO injection.
proc scan_rate {{ms 30}} { set a [frames_now]; after $ms; return [d32 [frames_now] $a] }
proc scan_alive {{ms 30}} { return [expr {[scan_rate $ms] >= $::VL(scan_min)}] }
# no ECC error event anywhere in the device for $ms (>= 2 scan passes at 60 ms)
proc raw_static {{ms 60}} {
  # Rev. 1.19d: the raw counter also counts the fabric canary's own frame (3 events per cycle, page 3 raw).
  # 2026-11-26: the two counters are read as ONE consistent snapshot (raw_snap) - the 1.19d version read them
  # a few ms apart and a canary event in that gap read as "not clean" (r119d pins block: 6 ALIVE_UNHEALED, 1 CTRL_FP)
  set a [raw_snap]; after $ms; set b [raw_snap]
  if {![lindex $a 2] || ![lindex $b 2]} { set ::VL(raw_torn) 1; return 0 }
  return [expr {[raw_excl $a $b] == 0}] }
# ---- canary-aware raw accounting (2026-11-26) ---------------------------------------------------------------
# raw_now counts EVERY ECC error event of the device, the fabric canary's own frame included (page 3 [15:0],
# the same events: 1821 = 1821 over 600 s on r119d_test). raw_snap returns {raw canraw ok}, a CONSISTENT pair:
# canary raw is read before and after raw_now and must not have moved (seqlock; an event of the canary frame
# between the JTAG reads -> read again, <= 6 times; a canary cycle is ~3 events within ~3 ms once a second, so a
# retry always settles; ok = 0 only if it never did). raw_excl s0 s1 = raw events in (s0, s1] that are NOT the
# canary's frame - exact, whether or not the canary planted in between. Used whenever the canary is wanted on in
# this session (::CANARY_ON, suspended or not); otherwise canraw = 0 (bitstreams without a canary: 0x1C sel
# page 3 is not read at all). A trial target in the canary's own frame would be subtracted too - never pick one.
# 4th element = ::CANARY_KEEP at the snapshot (canary running). raw_excl subtracts only if the canary ran at either
# end: with canary_hw 0 it is suspended from vl_pre to the end of vl_close, so a TRIAL in the canary's own frame
# (list B has one row, the replay list three events in 0x401B01) keeps its own raw events.
proc raw_snap {} {
  if {!([info exists ::CANARY_ON] && $::CANARY_ON)} { return [list [raw_now] 0 1 0] }
  set k $::CANARY_KEEP; set c1 [canary raw]
  for {set i 0} {$i < 6} {incr i} { set r [raw_now]; set c2 [canary raw]
    if {$c2 == $c1} { return [list $r $c1 1 $k] }; set c1 $c2; incr ::VL(raw_retries) }
  return [list $r $c2 0 $k] }
proc raw_excl {s0 s1} { lassign $s0 r0 c0 - k0; lassign $s1 r1 c1 - k1
  if {!($k0 || $k1)} { return [d32 $r1 $r0] }
  return [expr {[d32 $r1 $r0] - (($c1 - $c0) & 0xFFFF)}] }
if {![info exists ::VL(raw_retries)]} { set ::VL(raw_retries) 0 }; if {![info exists ::VL(raw_torn)]} { set ::VL(raw_torn) 0 }
# compact canary page for trial rows (pages 0 + 3; "-" when no canary is wanted in this session):
#   e<enabled>v<valid>p<planted>f<canary_fail>c<cause_miss><cause_dead>/m<consecutive misses>/<last verdict>=<code>/
#   n<passes mod 65536>/t<misses total>/r<raw of its frame>
proc canary_brief {} {
  if {!([info exists ::CANARY_ON] && $::CANARY_ON)} { return - }
  set a [canpage 0]; set d [canpage 3]; set v [expr {($a >> 12) & 0xF}]
  return [format "e%dv%dp%df%dc%d%d/m%d/%s=%d/n%d/t%d/r%d" [expr {$a & 1}] [expr {($a >> 2) & 1}] [expr {($a >> 3) & 1}] \
    [expr {($a >> 4) & 1}] [expr {($a >> 5) & 1}] [expr {($a >> 6) & 1}] [expr {($a >> 8) & 0xF}] \
    [lindex $::CANARY_VERDICT $v] $v [expr {($a >> 16) & 0xFFFF}] [expr {($d >> 16) & 0xFF}] [expr {$d & 0xFFFF}]] }
# which source holds SELF_FAULT right now: hs = hit-storm (CAPFLAGS b3), wdu = wd_unrecoverable (CAPFLAGS b14),
# can = canary_fail (canary page 0 b4; only read when a canary is wanted on); "-" = none of the three
proc sf_source {} { set c [capf]; set s {}
  if {$c & 0x8} { lappend s hs }; if {$c & 0x4000} { lappend s wdu }
  if {[info exists ::CANARY_ON] && $::CANARY_ON && ([canpage 0] & 0x10)} { lappend s can }
  return [expr {[llength $s] ? [join $s +] : "-"}] }
# number of ECC-visible dirty frames currently in the device, from two hardware
# counters: raw error events per scan pass. Non-perturbing; needs the scan running
# (use it under HOLD_CORRECTION). Returns {estimate raw_delta frames_delta}.
proc dirty_count {{ms 200}} { set r [raw_now]; set f [frames_now]; after $ms
  set dr [d32 [raw_now] $r]; set df [d32 [frames_now] $f]
  if {$df < $::VL(scan_min)} { return [list -1 $dr $df] }
  return [list [expr {round(double($dr) * $::VL(frames_per_pass) / $df)}] $dr $df] }

# provenance line for every log: what ran, on which bitstream, which tree
proc vl_header {script args} { global BIT
  set sha "?"; catch { set sha [string range [lindex [exec sha256sum $BIT] 0] 0 15] }
  set git "?"; catch { set git [exec git -C $::HROOT rev-parse --short HEAD] }
  # 2026-11-24: after vl_attach the device was NOT programmed by this script; $BIT is then only
  # the script default / HBIT and may not be what the device holds (log C0_rb_state_asfound: header
  # said s4g64, the JTAG readback identified night_test). Say so instead of implying provenance.
  set att [expr {[info exists ::VL(attached)] && $::VL(attached) ? " ATTACHED=1(bit not programmed by this script - identify the device with rb_compare.py)" : ""}]
  puts "# HDR script=$script args={[join $args]} bit=$BIT bit_sha256=$sha git=$git lib=$::VL_REV date=[clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]$att" }

# Attach to a RUNNING design without reprogramming: adopt the board's CTRL as the base
# BEFORE any helper touches CTRL. (dbgw/cc/live rewrite CTRL from ::CTRLBASE; with the
# default 0x1 the first counter read silently dropped a HOLD/FREEZE left by the previous
# xsdb session - found on silicon, log B2_02.) Returns the CTRL value found.
proc vl_attach {} { select_arm
  set c [::_mrd -force -value 0x43C0000C]; set ::CTRLBASE [expr {$c & 0xFFFFC0EB}]
  set ::VL(reprog) 0; set ::VL(attached) 1; return $c }

# hand-off-asserting freeze that keeps HOLD_CORRECTION; 0 = hand-off failed (caller
# must NOT inject: a frozen injection without the hand-off is silently lost)
proc freeze_held {} { ctrl 0xC1
  if {![wait_free 500]} { puts "  HANDOFF FAILED (timeout=[hto] rel=[tfrel] busy=[busy])"; ctrl 0x41; return 0 }
  ctrl 0x8C1; after 20; return 1 }

# first capture at ANY frame (acked); ::VL(lastcap) = its FAR
proc first_any {ms} { set t [clock milliseconds]
  while {[clock milliseconds]-$t < $ms} {
    if {[capf]&2} { set ::VL(lastcap) [capfar]; cc; return [expr {[clock milliseconds]-$t}] }
    after 8 }
  return -1 }
# first_hit that ACKS the target capture, so a later hits_in counts only true
# re-captures (the old "rehits <= 1" counted the original capture still latched)
proc first_hit_ack {target ms} { set h [first_hit $target $ms]; if {$h >= 0} { cc }; return $h }

# Injection whose hardware detection counter excludes the host's hold time.
# inject keeps the ICAP request for ~30 ms after Start (JTAG sleeps); det_cnt
# (Start -> capture) therefore reads 33-44 ms whatever the scrubber does. Here
# the request is released by the SAME register write that raises Start at a FAR
# the guard refuses: det_cnt restarts on that edge and no second RMW happens.
# After this, detcnt_us = "scrubber gets the port back -> capture", in us.
# Returns the refusal flags of the REAL injection. Rev >= 1.15 bitstreams only
# (without the guard a Start at an invalid FAR corrupts frames): the caller must
# check vl_guard_ok once per bitstream.
proc inject_timed {base far word mask} {
  mwr -force 0x43C00000 $far; mwr -force 0x43C00004 $word; mwr -force 0x43C00008 $mask
  ctrl $base; after 3
  ctrl [expr {$base | 0x2}]; after 20
  ctrl [expr {$base | 0x6}]; after 30
  set rj [rejflags]
  ctrl [expr {$base | 0x2}]; after 3                 ;# Start low, request held: scrubber still parked
  if {$rj != 0} { ctrl $base; after 20; return $rj }
  mwr -force 0x43C00000 $::VL(badfar)
  mwr -force 0x43C0000C [expr {$base | 0x12}]; after 3; mwr -force 0x43C0000C [expr {$base | 0x2}]   ;# clear the latch while parked
  mwr -force 0x43C0000C [expr {$base | 0x4}]         ;# ONE write: request 1->0, Start 0->1 (refused)
  set ::VL(timed_rej) -1
  after 2; set ::VL(timed_rej) [rejflags]            ;# must read 1 (invalid) = the guard is there
  ctrl $base
  mwr -force 0x43C00000 $far
  return 0 }

# ---- trial bookkeeping --------------------------------------------------------
# vl_pre: start of every trial. CTRL := base (no leak), latch drained, pre-checks.
proc vl_pre {{base 0x1}} {
  set ::VL(jtag) 0; set ::VL(raw_torn) 0
  # Rev. 1.19: the in-fabric canary is OFF for the trial (vl_pre .. vl_close) unless
  # ::VL(canary_hw) is 1; vl_close switches it back on if it was on
  if {!$::VL(canary_hw)} { set ::VL(canary_susp) [canary_suspend] } else { set ::VL(canary_susp) 0 }
  ctrl $base; after 5; drain
  set S [dict create base $base reprog $::VL(reprog)]; set ::VL(reprog) 0
  dict set S axi0 [axi_sane]
  dict set S scan0 [scan_rate 30]
  dict set S quiet0 [raw_static 60]
  dict set S wd0 [wdf]; dict set S drops0 [initdrops]; dict set S init0 [init]
  set g [vetoinfo]; dict set S veto0 [dict get $g veto]; dict set S rc0 [dict get $g recount]; dict set S sf0 [dict get $g sf]
  set void {}
  if {[llength [dict get $S axi0]]} { lappend void axi_pre:[join [dict get $S axi0] +] }
  if {[dict get $S scan0] < $::VL(scan_min) && !($base & 0xA0)} { lappend void scan_dead_pre }
  if {![dict get $S quiet0]} { lappend void dirty_baseline }
  dict set S void $void
  return $S }
# vl_close: end-of-trial checks common to all trial types; appends to the void list
proc vl_close {Svar} { upvar $Svar S
  dict set S clean [raw_static 100]
  dict set S scan1 [scan_rate 30]
  dict set S scanning [expr {[dict get $S scan1] >= $::VL(scan_min)}]
  dict set S axi1 [axi_sane]
  dict set S init1 [init]
  dict set S drops_d [expr {([initdrops] - [dict get $S drops0]) & 3}]
  dict set S wd_d [expr {([wdf] - [dict get $S wd0]) & 7}]
  # Rev. 1.17 guard status at the end of the trial: sf / vsticky / fbuf are the sticky LEVELS
  # (they stay set until sf_ack), veto_d / rc_d are differences over this trial (mod 16)
  set g [vetoinfo]; dict set S sf [dict get $g sf]; dict set S vsticky [dict get $g vsticky]; dict set S fbuf [dict get $g fbuf]
  dict set S veto_d [expr {([dict get $g veto] - [dict get $S veto0]) & 0xF}]
  dict set S rc_d [expr {([dict get $g recount] - [dict get $S rc0]) & 0xF}]
  set void [dict get $S void]
  if {[llength [dict get $S axi1]]} { lappend void axi_post:[join [dict get $S axi1] +] }
  if {$::VL(jtag)} { lappend void jtag_recovery }
  if {$::VL(raw_torn)} { lappend void raw_snap_torn }   ;# 2026-11-26: canary raw never settled around raw_now
  dict set S void $void
  if {[info exists ::VL(canary_susp)]} { canary_resume $::VL(canary_susp); set ::VL(canary_susp) 0 } }

# The classifier. One place, pure function of the evidence (unit-tested offline).
#   d keys: void(list) arm(inj|sham|ctrl) rej planted detected corrected scanning
#           init1 drops_d wd_d [fp]
proc vl_verdict {d} {
  if {[llength [dict get $d void]]} { return VOID }
  set arm [dict get $d arm]
  if {$arm eq "ctrl"} { return [expr {[dict get $d fp] ? "CTRL_FP" : ([dict get $d scanning] ? "CTRL_OK" : "CTRL_DEAD")}] }
  if {[dict get $d rej] != 0} { return REFUSED }
  if {$arm eq "sham"} { return [expr {[dict get $d fp] ? "SHAM_FP" : ([dict get $d scanning] ? "SHAM_OK" : "SHAM_DEAD")}] }
  if {[dict get $d planted] ne "yes"} { return NOTLANDED }
  if {[dict get $d detected] && [dict get $d corrected] && [dict get $d scanning]
      && [dict get $d init1] && [dict get $d drops_d] == 0 && [dict get $d wd_d] == 0} { return PASS }
  return FAIL }

set ::VL_COLS {idx far word mask arm planted detected corrected scanning void reprog rej raw_d ecdone_d jtag_first_ms_ub hw_det_us hw_scan_us hw_cor_us rehits clean exact init drops_d wd_d capfar kind class ess verdict expect_ok sf veto_d rc_d vsticky fbuf}
proc vl_csv_header {} { puts "VL,[join $::VL_COLS ,]" }
proc vl_row {idx d} { set o {}
  foreach c [lrange $::VL_COLS 1 end] { if {[dict exists $d $c]} { set v [dict get $d $c] } else { set v "-" }   ;# no expr here: it would turn 0x401A84 into 4201092
   
    if {$c eq "void"} { set v [expr {[llength $v] ? [join $v +] : "-"}] }
    lappend o $v }
  puts "VL,$idx,[join $o ,]" }
proc vl_tally {tvar d} { upvar $tvar T; set v [dict get $d verdict]
  if {![info exists T($v)]} { set T($v) 0 }; incr T($v) }
proc vl_summary {tag tvar} { upvar $tvar T; set s {}; set n 0
  foreach k [lsort [array names T]] { lappend s "$k=$T($k)"; incr n $T($k) }
  puts "=== VL $tag: rows=$n  [join $s {  }]  board_ups=$::VL(nboard_up) jtag_recoveries=$::VL(njtag) ===" }

# ---- the standard single-vector trial ------------------------------------------
# vl_single far word mask ?-arm inj|sham|ctrl? ?-rb 0|1? ?-timed 0|1? ?-base 0x1?
#           ?-window 2500? ?-settle 300? ?-rehit 800?
#   -arm sham : same procedure, mask forced to 0.   -arm ctrl : no injector activity.
#   -rb 1     : injector readback before/after (exact restore; one frame, own path -
#               the independent check is rb_jtag.tcl + rb_compare.py).
#   -timed 1  : inject_timed; hw_scan_us = request-release -> capture (hardware us).
# Latency columns: jtag_first_ms_ub is the host poll figure - an UPPER BOUND with a
# ~4-6 ms floor, not a latency. hw_det_us = Start -> capture INCLUDING the host's
# ~33 ms hold of the ICAP request. hw_cor_us = capture -> correction done (4 us steps).
proc vl_single {far word mask args} {
  array set o {-arm inj -rb 0 -timed 0 -base 0x1 -window 2500 -settle 300 -rehit 800 -cap ""}
  array set o $args
  # -cap: capture FAR expected (gen_vectors 'cap' column; differs from far+2 at a column
  # end); -1 = row end, any capture counts (the baseline was checked clean by vl_pre)
  set base $o(-base); set target [expr {$o(-cap) eq "" ? $far + 2 : $o(-cap)}]
  if {$o(-arm) eq "sham"} { set mask 0x0 }
  set S [vl_pre $base]
  dict set S far [format 0x%06X $far]; dict set S word $word; dict set S mask [format 0x%08X $mask]; dict set S arm $o(-arm)
  set rb [expr {$o(-rb) && $o(-arm) ne "ctrl"}]
  set img0 {}; set rej 0
  if {$rb} { set img0 [readframe $far $base]; set rej [rejflags]; drain }
  set r0 [raw_snap]; set e0 [ecdone_now]   ;# canary-aware (2026-11-26)
  dict set S hw_scan_us -
  if {$o(-arm) eq "ctrl"} { after 75
  } elseif {$o(-timed) && $o(-arm) eq "inj"} { set rej [expr {$rej | [inject_timed $base $far $word $mask]}]
  } else { inject $base $far $word $mask; set rej [expr {$rej | [rejflags]}] }
  set first [expr {$target < 0 ? [first_any $o(-window)] : [first_hit_ack $target $o(-window)]}]
  set detected [expr {$first >= 0}]
  # test hook (vl_validate.tcl): stage a fault right after the first capture
  if {$detected && [info exists ::VL(hook_detect)]} { uplevel #0 $::VL(hook_detect) }
  dict set S capfar -
  if {$detected} { dict set S capfar [format 0x%06X [expr {$target < 0 ? $::VL(lastcap) : $target}]] }
  dict set S hw_det_us [expr {$detected && !$o(-timed) ? [detcnt_us] : "-"}]
  if {$detected && $o(-timed) && $o(-arm) eq "inj" && $rej == 0} { dict set S hw_scan_us [detcnt_us] }
  dict set S hw_cor_us [expr {$detected ? [corcnt_us] : "-"}]
  after $o(-settle)
  set rehits [expr {$target < 0 ? [llength [collect $o(-rehit)]] : [hits_in $target $o(-rehit)]}]
  set raw_d [raw_excl $r0 [raw_snap]]; set ec_d [d32 [ecdone_now] $e0]
  vl_close S
  set exact -
  if {$rb && $rej == 0} { set exact [expr {[llength [framediff $img0 [readframe $far $base]]] == 0}]; drain }
  dict set S rej $rej; dict set S raw_d $raw_d; dict set S ecdone_d $ec_d
  dict set S jtag_first_ms_ub $first; dict set S rehits $rehits; dict set S exact $exact
  dict set S detected $detected; dict set S init [dict get $S init1]
  dict set S fp [expr {$detected || $raw_d != 0}]
  set planted [expr {$o(-arm) eq "ctrl" ? "none" : ($o(-arm) eq "sham" ? "sham" : ($rej ? "refused" : (($raw_d != 0 || $detected) ? "yes" : "no")))}]
  dict set S planted $planted
  dict set S corrected [expr {$detected && $rehits == 0 && [dict get $S clean] && [dict get $S scanning] && ($exact eq "-" || $exact)}]
  dict set S verdict [vl_verdict $S]
  return $S }

# ---- the multi-frame event trial (replay, capacity, multi) ----------------------
# vl_event ups ?-mode frozen|plain? ?-land rb|raw? ?-held 600? ?-watch 6000?
#          ?-dirty_after 4500? ?-busy_max 50?
#   ups: list of {far word mask}. All planted under HOLD_CORRECTION, then released.
#   Pre-image of every frame is read BEFORE planting (injector readback); a refused
#   frame aborts the event before anything is planted (class REFUSED).
#   -land rb  : after planting, read every frame back under HOLD and require
#               diff == the planted masks (also valid for ECC-invisible patterns).
#               These readbacks sit between planting and release (they change the
#               timing; FINDINGS 16.4) - use -land raw for the unperturbed variant.
#   -land raw : planted frames counted from hardware counters only (dirty_count):
#               raw ECC events per scan pass under HOLD. ECC-visible frames only.
#   After the watch: clean, scan alive, every frame identical to its pre-image.
# Result keys: planted(yes|partial|no|refused) nframes nlanded seen_held dirty_est
#   handoff_fail refused(list) dirty(list) nexact busy skipped alg_samples last(list)
#   + the common ones. verdict: VOID REFUSED NOTLANDED CORRECTED FAILED.
proc vl_event {ups args} {
  # 2026-11-24: default planting mode is PLAIN (inject under HOLD, no TEST_FREEZE hand-off). The frozen
  # read-modify-write wrote unrelated data into static frames in 10 of 152 operations (plain: 0 of 134;
  # logs C3/C4, confirmed by JTAG readback C2), and the same 30 replay events planted 21/30 frozen
  # (B3_03) against 30/30 plain (C12). -mode frozen stays available for studying that defect.
  array set o {-mode plain -land rb -held 600 -watch 6000 -dirty_after 4500 -busy_max 50 -rb full}
  array set o $args
  # -rb full  : whole-frame injector readback (101 words) for pre-image / landing / restore
  # -rb words : only the words the event touches plus word 50 (fast; see readwords)
  set S [vl_pre 0x1]; dict set S arm inj
  array set want {}; set frames {}
  foreach u $ups { lassign $u F W M; set F [expr {$F}]
    if {[lsearch -exact $frames $F] < 0} { lappend frames $F }
    set key "$F,[expr {$W}]"; if {![info exists want($key)]} { set want($key) 0 }
    set want($key) [expr {$want($key) ^ $M}] }
  set nf [llength $frames]; dict set S nframes $nf
  # pre-images + refusal screen, under HOLD, before anything is planted
  ctrl 0x41; after 40
  set refused {}
  foreach F $frames { set wl($F) {}
    for {set w 0} {$w < 101} {incr w} { if {[info exists want($F,$w)] || $w == 50} { lappend wl($F) $w } } }
  proc _rd {F base} { upvar o o wl wl
    return [expr {$o(-rb) eq "full" ? [readframe $F $base] : [readwords $F $wl($F) $base]}] }
  proc _diff {F a b} { upvar o o wl wl
    if {$o(-rb) eq "full"} { return [framediff $a $b] }
    set d {}; foreach w $wl($F) x $a y $b { if {$x != $y} { lappend d [format "w%d:0x%08X" $w [expr {$x ^ $y}]] } }; return $d }
  foreach F $frames { set img0($F) [_rd $F 0x41]; if {[rejflags]} { lappend refused [format %06X $F] } }
  drain
  dict set S refused $refused
  foreach k {nlanded seen_held handoff_fail nexact} { dict set S $k 0 }
  foreach k {dirty_est busy skipped alg_samples dirty last exact} { dict set S $k - }
  if {[llength $refused]} {
    ctrl 0x1; after 100; vl_close S
    dict set S planted refused; dict set S rej 1; dict set S detected 0; dict set S corrected 0
    dict set S verdict [expr {[llength [dict get $S void]] ? "VOID" : "REFUSED"}]; return $S }
  set r0 [raw_snap]; set e0 [ecdone_now]   ;# canary-aware (2026-11-26)
  set hof 0; set rejn 0
  foreach u $ups { lassign $u F W M
    if {$o(-mode) eq "frozen"} {
      if {![freeze_held]} { incr hof; continue }
      inject 0x8C1 $F $W $M; if {[rejflags]} { incr rejn }; ctrl 0x41; after 40
    } else { inject 0x41 $F $W $M; if {[rejflags]} { incr rejn }; after 40 } }
  dict set S handoff_fail $hof
  # landing evidence
  set seen [collect $o(-held)]
  set sh 0; foreach F $frames { if {[lsearch -exact $seen [expr {$F + 2}]] >= 0} { incr sh } }
  dict set S seen_held $sh
  dict set S dirty_est [lindex [dirty_count 200] 0]
  set nl 0
  if {$o(-land) eq "rb"} {
    foreach F $frames { set exp {}
      for {set w 0} {$w < 101} {incr w} { if {[info exists want($F,$w)] && $want($F,$w)} { lappend exp [format "w%d:0x%08X" $w $want($F,$w)] } }
      set got [_diff $F $img0($F) [_rd $F 0x41]]
      if {$got eq $exp} { incr nl } else {
        # diagnostic: what the readback showed instead (a self-upset of the design's own
        # readback path shows as garbage here while dirty_est still counts the frames)
        puts [format "#   landing mismatch frame %06X: expected {%s} got {%s}%s" $F $exp [lrange $got 0 3] [expr {[llength $got] > 4 ? " ... [llength $got] words" : ""}]] } }
    drain
  } else { set nl [expr {[dict get $S dirty_est] < 0 ? 0 : min($nf, [dict get $S dirty_est])}] }
  dict set S nlanded $nl
  dict set S planted [expr {($rejn || $hof) ? ($nl ? "partial" : "no") : ($nl == $nf ? "yes" : ($nl ? "partial" : "no"))}]
  # release and watch
  drain; ctrl 0x1
  set t0 [clock milliseconds]; foreach F $frames { set last($F) -1 }
  set busy 0; set ns 0; set skipped 0; set alg 0
  while {[clock milliseconds] - $t0 < $o(-watch)} {
    set t [expr {[clock milliseconds] - $t0}]
    if {[capf] & 2} { set c [capfar]; foreach F $frames { if {$c == $F + 2} { set last($F) $t } }; cc }
    set lv [live]; incr ns; incr busy [expr {($lv >> 4) & 1}]; incr alg [expr {($lv >> 5) & 1}]
    if {($lv >> 3) & 1} { set skipped 1 }
    after 10 }
  set dirty {}; set lastl {}
  foreach F $frames { lappend lastl $last($F); if {$last($F) > $o(-dirty_after)} { lappend dirty [format %06X $F] } }
  dict set S dirty $dirty; dict set S last $lastl; dict set S skipped $skipped
  dict set S busy [expr {round(100.0 * $busy / $ns)}]; dict set S alg_samples $alg
  dict set S raw_d [raw_excl $r0 [raw_snap]]; dict set S ecdone_d [d32 [ecdone_now] $e0]
  vl_close S
  set nx 0; foreach F $frames { if {[llength [_diff $F $img0($F) [_rd $F 0x1]]] == 0} { incr nx } }; drain
  dict set S nexact $nx; dict set S exact [expr {$nx == $nf}]
  dict set S rej 0; dict set S detected [expr {$sh > 0 || [dict get $S raw_d] != 0}]
  dict set S corrected [expr {[llength $dirty] == 0 && !$skipped && [dict get $S busy] < $o(-busy_max)
      && [dict get $S clean] && [dict get $S scanning] && $nx == $nf}]
  set v [expr {[llength [dict get $S void]] ? "VOID" : ([dict get $S planted] ne "yes" ? "NOTLANDED"
      : (([dict get $S corrected] && [dict get $S init1] && [dict get $S drops_d] == 0 && [dict get $S wd_d] == 0) ? "CORRECTED" : "FAILED"))}]
  dict set S verdict $v
  return $S }
set ::VL_ECOLS {name nframes nups planted nlanded seen_held dirty_est handoff_fail detected corrected scanning void reprog busy skipped alg_samples dirty last clean nexact raw_d ecdone_d init1 drops_d wd_d verdict sf veto_d rc_d vsticky fbuf}
proc vl_event_header {} { puts "VLE,[join $::VL_ECOLS ,]" }
proc vl_event_row {name nups d} { set o [list $name]
  foreach c [lrange $::VL_ECOLS 1 end] {
    if {$c eq "nups"} { lappend o $nups; continue }
    if {[dict exists $d $c]} { set v [dict get $d $c] } else { set v "-" }   ;# no expr here: it would turn 0x401A84 into 4201092
   
    if {$c in {void dirty last}} { set v [expr {[llength $v] ? [join $v +] : "-"}] }
    lappend o $v }
  puts "VLE,[join $o ,]" }
# after a non-clean event the device is not trustworthy: reprogram, do not re-XOR
proc vl_recover_if {d} {
  if {[dict get $d verdict] in {FAILED VOID FAIL} || ([dict exists $d clean] && ![dict get $d clean])
      || ([dict exists $d scanning] && ![dict get $d scanning])} {
    puts "# verdict layer: reprogramming after [dict get $d verdict] (clean=[dict get $d clean] scanning=[dict get $d scanning])"
    board_up; after 2500; return 1 }
  return 0 }

# ---- vector lists ---------------------------------------------------------------
# vl_load_vectors: source a gen_vectors.py list and verify its body checksum (a
# hand-edited "the 150" is refused). Legacy lists without a checksum load with a warning.
proc vl_load_vectors {file} {
  uplevel #0 [list source $file]
  set fh [open $file]; set txt [read $fh]; close $fh
  if {![info exists ::VEC_SHA256]} { puts "# vectors: $file ([llength $::VEC] rows) - LEGACY list, no checksum"; return legacy }
  if {![regexp {set VEC \{\n(.*?)\n\}\nset VEC_SHA256} $txt -> body]} { error "vl_load_vectors: cannot find the body of $file" }
  set sha [lindex [exec sha256sum << $body] 0]
  if {$sha ne $::VEC_SHA256} { error "vl_load_vectors: $file body checksum $sha != recorded $::VEC_SHA256 - list was modified; regenerate it" }
  # 2026-11-24: the list's mask / essential-bit / class columns belong to ONE build. A list made
  # for another bitstream was accepted silently (its neg_masked and ess columns are then wrong).
  set lsha "?"; regexp {bit_sha256=([0-9a-f]+)} $txt -> lsha
  set bsha "?"; catch { set bsha [lindex [exec sha256sum $::BIT] 0] }
  if {$lsha ne "?" && $bsha ne "?" && ![string match "${lsha}*" $bsha]} {
    if {[info exists ::env(VL_ANYLIST)]} { puts "# vectors: WARNING list is for bit_sha256=$lsha, board bitstream is [string range $bsha 0 15] (VL_ANYLIST set)"
    } else { error "vl_load_vectors: $file was generated for bit_sha256=$lsha but the bitstream is [string range $bsha 0 15] - regenerate with gen_vectors.py for this build (or set env VL_ANYLIST=1)" } }
  puts "# vectors: $file rows=[llength $::VEC] sha256=[string range $sha 0 15] (verified) list_bit=$lsha board_bit=[string range $bsha 0 15]"
  return ok }
# what each vector kind must come out as (negative controls must come out negative)
proc vl_expected {kind} {
  switch -- $kind { sham { return SHAM_OK } ctrl { return CTRL_OK } neg_refuse { return REFUSED } neg_masked { return NOTLANDED } default { return PASS } } }
proc vl_arm_of {kind} { return [expr {$kind eq "sham" ? "sham" : ($kind eq "ctrl" ? "ctrl" : "inj")}] }
# run one row of a vector list through vl_single and attach kind / expectation
proc vl_run_vector {v args} {
  lassign $v F W M kind cap cls ess
  if {$kind eq ""} { set kind single }
  set F [expr {$F}]; set M [expr {$M}]
  set d [vl_single $F $W $M -arm [vl_arm_of $kind] -cap $cap {*}$args]
  dict set d kind $kind; dict set d class [expr {$cls eq "" ? "-" : $cls}]; dict set d ess [expr {$ess eq "" ? "-" : $ess}]
  dict set d expect_ok [expr {[dict get $d verdict] eq [vl_expected $kind]}]
  return $d }

# ---- supervisor trial (self-upset campaigns) ------------------------------------
# One trial = pre-checks, optional readback image, ONE injection (or sham / control),
# then a host-side monitor for $window ms:
#   heartbeat  frames_ctr must advance in 60 ms            -> DEAD
#   canary     every $canary_every ms a known-empty bit must be captured within
#              300 ms                                      -> BLIND
# No second injection of the target ever (the September script re-flipped every
# "alive" target unobserved). The window must exceed the slowest alarm seen (4.6 s)
# and the watchdog timeout (2.68 s): default 6000 ms. alarm_ms sits on the host
# poll grid: it is an upper bound on a JTAG monitor, not a property of the design.
# The canary injections are a second stressor: the sham and control arms run the
# same canaries, so their alarm rate is the false-alarm baseline.
# verdicts: VOID REFUSED DEAD BLIND NOTLANDED ALIVE_HEALED ALIVE_UNHEALED SHAM_OK CTRL_OK (+ _FP)
set ::VL(canary) {0x401A84 20 3}
proc heartbeat_ok {} { return [expr {[scan_rate 60] >= $::VL(scan_min)}] }
proc canary_ok {} { lassign $::VL(canary) F W B; drain; inject 0x1 $F $W [expr {1 << $B}]
  set h [first_hit_ack [expr {$F + 2}] 300]; if {$h < 0} { return 0 }; after 100; return 1 }
proc vl_sup_trial {far word bit args} {
  array set o {-arm inj -window 6000 -canary_every 1000}
  array set o $args
  set S [vl_pre 0x1]; dict set S arm $o(-arm)
  dict set S canary_before [canary_ok]
  if {![dict get $S canary_before]} { dict lappend S void canary_dead_before }
  set mask [expr {$o(-arm) eq "inj" ? (1 << $bit) : 0}]
  set img0 {}; set rej 0
  if {$o(-arm) ne "ctrl"} { set img0 [readframe $far]; set rej [rejflags]; drain }
  set r0 [raw_snap]   ;# canary-aware (2026-11-26): the fabric canary may run through the trial (::VL(canary_hw) 1)
  if {$o(-arm) ne "ctrl"} { inject 0x1 $far $word $mask; set rej [expr {$rej | [rejflags]}] } else { after 75 }
  set t0 [clock milliseconds]; set v alive; set ms $o(-window); set seen 0; set tc $t0
  # landing / false-positive evidence is taken BEFORE the first canary: the canaries are
  # real upsets and move the raw counter themselves
  after 80; if {[capf] & 2} { if {[capfar] == $far + 2} { set seen 1 }; cc }
  set raw_d [raw_excl $r0 [raw_snap]]
  while {[clock milliseconds] - $t0 < $o(-window)} {
    if {[capf] & 2} { if {[capfar] == $far + 2} { set seen 1 }; cc }
    if {![heartbeat_ok]} { set v DEAD; set ms [expr {[clock milliseconds] - $t0}]; break }
    if {[clock milliseconds] - $tc >= $o(-canary_every)} { set tc [clock milliseconds]
      if {![canary_ok]} { set v BLIND; set ms [expr {[clock milliseconds] - $t0}]; break } }
    after 40 }
  dict set S alarm_ms_ub $ms; dict set S rej $rej
  # 2026-11-26: canary page and the SELF_FAULT source at the end of the observation (before any recovery)
  dict set S can [canary_brief]; dict set S sf_src [sf_source]
  set healed -; set landed [expr {$seen || $raw_d != 0}]
  if {$v eq "alive"} {
    vl_close S
    if {$o(-arm) ne "ctrl" && $rej == 0} { set diff [framediff $img0 [readframe $far]]; drain
      set healed [expr {[llength $diff] == 0}]; if {!$healed} { set landed 1 } }
  } else { dict set S scanning [expr {$v ne "DEAD"}]; dict set S clean 0
    if {$::VL(jtag)} { dict lappend S void jtag_recovery } }
  dict set S planted [expr {$o(-arm) eq "ctrl" ? "none" : ($o(-arm) eq "sham" ? "sham" : ($rej ? "refused" : ($landed ? "yes" : ($v eq "alive" ? "no" : "unknown"))))}]
  dict set S healed $healed; dict set S raw_d $raw_d
  if {[llength [dict get $S void]]} { set vd VOID
  } elseif {$rej} { set vd REFUSED
  } elseif {$v ne "alive"} { set vd [expr {$o(-arm) eq "inj" ? $v : "[string toupper $o(-arm)]_FP_$v"}]
  } elseif {$o(-arm) eq "sham"} { set vd [expr {($raw_d != 0 || !$healed) ? "SHAM_FP" : "SHAM_OK"}]
  } elseif {$o(-arm) eq "ctrl"} { set vd [expr {$raw_d != 0 ? "CTRL_FP" : "CTRL_OK"}]
  } elseif {!$landed} { set vd NOTLANDED
  } else { set vd [expr {($healed && [dict get $S clean] && [dict get $S scanning]) ? "ALIVE_HEALED" : "ALIVE_UNHEALED"}] }
  dict set S verdict $vd
  return $S }
# 2026-11-26: + can (canary_brief) and sf_src (sf_source), appended so that older parsers keep their columns
set ::VL_SCOLS {idx far word bit arm kind class planted healed scanning clean void reprog rej raw_d canary_before alarm_ms_ub recover_ms verdict can sf_src}
proc vl_sup_header {} { puts "VLS,[join $::VL_SCOLS ,]" }
proc vl_sup_row {idx d} { set o {}
  foreach c [lrange $::VL_SCOLS 1 end] { if {[dict exists $d $c]} { set v [dict get $d $c] } else { set v "-" }   ;# no expr here: it would turn 0x401A84 into 4201092
   
    if {$c eq "void"} { set v [expr {[llength $v] ? [join $v +] : "-"}] }
    lappend o $v }
  puts "VLS,$idx,[join $o ,]" }
# recovery = reprogram over JTAG + canary. The time is a SCRIPT CONSTANT (fpga over
# JTAG, ps7_init, fixed sleeps); it is logged for completeness, not as a system figure.
proc vl_sup_recover {} { set t0 [clock milliseconds]; board_up
  for {set i 0} {$i < 20} {incr i} { if {[init] && [canary_ok]} { return [expr {[clock milliseconds] - $t0}] }; after 200 }
  return -1 }

# ---- Rev. 1.19 in-fabric canary (CANARY_NOTES.md) ---------------------------------------------
# AXI: CTRL b15 = canary enable; b16 rising = load the target from the FAR register and the WORD
# register ([6:0] word, [12:8] bit); b17 = canary page at 0x1C, sub-page in CTRL[9:8]:
#   0 status   [0] enabled [1] present [2] target valid [3] bit planted [4] canary_fail (-> SELF_FAULT)
#              [5] cause: misses [6] cause: dead-man [7] cycle running [11:8] consecutive misses
#              [15:12] last verdict [31:16] passes
#   1 target   [25:0] FAR [26] parity tainted; last cycle: [27] detected [28] foreign syndrome
#              [29] timed out [30] restored by the canary [31] aborted
#   2          [6:0] word [12:8] bit [31:13] last plant-to-clean latency, us
#   3 counters [15:0] raw error events of the canary's own frame [23:16] misses, total
#              [27:24] cycles not counted (foreign / aborted) [31:28] pre-emptions by the AXI path
# canary_fail is cleared by sf_ack (CTRL b14), which re-arms the canary too.
#
# What the harness does with it:
#  * ::VL(canary_hw) 0 (default): vl_pre switches the canary off (and waits until its bit is out)
#    for every trial, vl_close switches it back on - record injections are never disturbed.
#  * ::VL(canary_hw) 1: it keeps running through the trials. Then raw_now (dcnt 0) also counts the
#    canary's own frame: subtract the difference of [canary raw] over the same interval. The
#    capture latch (0x14/0x18) never shows the canary's frame while its bit is planted, so
#    first_hit / landing checks need no change; an upset of the trial that falls in the canary's
#    own frame is not captured during the canary window (pick targets elsewhere).
#  * readframe / readwords always suspend it: the canary shares the injector's frame buffer.
#  * after board_up the target register holds the build default again: board_up re-programs the
#    target and the enable if the host had the canary on (canary_after_boot).
if {![info exists ::VL(canary_hw)]} { set ::VL(canary_hw) 0 }
# Rev. 1.19c: env R119_CANARY="FAR WORD BIT" -> the fabric canary is wanted on from the first board_up
# (any script, e.g. pins_sup.tcl / campaign_v3.tcl); R119_CANARY_HW 0|1 -> ::VL(canary_hw) (default 0)
if {[info exists ::env(R119_CANARY)] && [llength $::env(R119_CANARY)] == 3} {
  set ::CANARY_ON 1; set ::CANARY_TGT $::env(R119_CANARY)
  if {[info exists ::env(R119_CANARY_HW)]} { set ::VL(canary_hw) $::env(R119_CANARY_HW) } }
set ::CANARY_VERDICT {none PASS MISS_TIMEOUT MISS_NOTDETECTED MISS_PRE_DIRTY MISS_PRE_UNREADABLE MISS_STUCK FOREIGN ABORTED SKIPPED RESOLVED MISS_LATE MISS_BUSY}
proc canpage {n} { set b [expr {$::CTRLBASE & ~0x33700}]
  mwr -force 0x43C0000C [expr {$b | 0x20000 | ($n << 8)}]; set v [mrd -force -value 0x43C0001C]
  mwr -force 0x43C0000C $::CTRLBASE; return $v }
proc canary_status {} {
  set a [canpage 0]; set b [canpage 1]; set c [canpage 2]; set d [canpage 3]
  set v [expr {($a >> 12) & 0xF}]
  return [dict create enabled [expr {$a & 1}] present [expr {($a >> 1) & 1}] valid [expr {($a >> 2) & 1}] \
    planted [expr {($a >> 3) & 1}] fail [expr {($a >> 4) & 1}] cause_miss [expr {($a >> 5) & 1}] \
    cause_dead [expr {($a >> 6) & 1}] busy [expr {($a >> 7) & 1}] misses [expr {($a >> 8) & 0xF}] \
    last [lindex $::CANARY_VERDICT $v] passes [expr {($a >> 16) & 0xFFFF}] \
    far [format 0x%06X [expr {$b & 0x3FFFFFF}]] tainted [expr {($b >> 26) & 1}] det [expr {($b >> 27) & 1}] \
    foreign [expr {($b >> 28) & 1}] timed_out [expr {($b >> 29) & 1}] restored [expr {($b >> 30) & 1}] \
    aborted [expr {($b >> 31) & 1}] word [expr {$c & 0x7F}] bit [expr {($c >> 8) & 0x1F}] \
    lat_us [expr {($c >> 13) & 0x1FFFF}] qsw [expr {($c >> 30) & 1}] fdirty [expr {($c >> 31) & 1}] raw [expr {$d & 0xFFFF}] miss_total [expr {($d >> 16) & 0xFF}] \
    not_counted [expr {($d >> 24) & 0xF}] preempted [expr {($d >> 28) & 0xF}]] }
proc canary_rest {{ms 400}} { set t [clock milliseconds]
  while {[clock milliseconds] - $t < $ms} { if {!([canpage 0] & 0x88)} { return 1 }; after 5 }; return 0 }
# switch the canary off for a while; returns what canary_resume needs
proc canary_suspend {} { if {!$::CANARY_KEEP} { return 0 }
  set ::CANARY_KEEP 0; ctrl [expr {$::CTRLBASE & ~0x8000}]
  if {![canary_rest]} { puts "  CANARY: bit still planted / cycle running 400 ms after disable: [canary_status]" }
  return 1 }
proc canary_resume {was} { if {$was} { set ::CANARY_KEEP 1; ctrl $::CTRLBASE } }
proc canary_after_boot {} {
  if {$::CANARY_ON && [info exists ::CANARY_TGT]} { set ::CANARY_KEEP 0; canary target {*}$::CANARY_TGT; canary on } }
# canary on | off | status | target FAR WORD BIT | raw | fail
proc canary {cmd args} {
  switch -- $cmd {
    on     { set ::CANARY_ON 1; set ::CANARY_KEEP 1; ctrl $::CTRLBASE; return 1 }
    off    { set ::CANARY_ON 0; set ::CANARY_KEEP 0; ctrl [expr {$::CTRLBASE & ~0x8000}]; return [canary_rest] }
    status { set d [canary_status]; if {[llength $args]} { return [dict get $d [lindex $args 0]] }; return $d }
    raw    { return [expr {[canpage 3] & 0xFFFF}] }
    fail   { return [expr {([canpage 0] >> 4) & 1}] }
    target { lassign $args far word bit
      if {$word == 50 || $word > 100 || $bit > 31} { error "canary target: word $word bit $bit is not a data bit" }
      set was [canary_suspend]
      set kf [mrd -force -value 0x43C00000]; set kw [mrd -force -value 0x43C00004]
      mwr -force 0x43C00000 $far; mwr -force 0x43C00004 [expr {$word | ($bit << 8)}]
      mwr -force 0x43C0000C [expr {$::CTRLBASE | 0x10000}]; after 2; mwr -force 0x43C0000C $::CTRLBASE
      mwr -force 0x43C00000 $kf; mwr -force 0x43C00004 $kw
      set d [canary_status]
      if {[dict get $d far] != [format 0x%06X $far] || [dict get $d word] != $word || [dict get $d bit] != $bit || ![dict get $d present]} {
        error "canary target: readback [dict get $d far] w[dict get $d word] b[dict get $d bit] present=[dict get $d present] - no canary in this bitstream?" }
      if {![dict get $d valid]} { error "canary target [format 0x%06X $far] w$word b$bit refused by the FAR guard (invalid minor, dynamic column 19-24, or word 50)" }
      set ::CANARY_TGT [list $far $word $bit]
      canary_resume $was; return $d }
    default { error "canary on|off|status ?key?|target FAR WORD BIT|raw|fail" } } }
if {[info commands ::_board_up_pre119] eq "" && [info commands board_up] ne ""} {
  rename board_up ::_board_up_pre119
  proc board_up {} { set ::CANARY_KEEP 0; set r [::_board_up_pre119]; canary_after_boot; return $r } }
