# pins_sup.tcl N LIST WINDOW_MS SEED START         env HBIT = bitstream (r118e_*)          (2026-11-25)
# PINS-ONLY supervisor trial loop. Same trial as lib.tcl vl_sup_trial / sup118_block.tcl (one injection per fresh
# board, seeded shuffle of LIST, resume index START, the block ENDS after the first fatal trial so that the shell
# can take a reprogram + whole-device JTAG baseline) - but the ALARM DECISION UNDER TEST uses only the two EMIO
# pins, read from the PS GPIO controller (pins.tcl; nothing of the scrubber's AXI slave):
#     HB   heartbeat not alive (no second level in >= T ms and >= 16 reads; T = env PINS_T, default 100 ms)
#     SF   SELF_FAULT = 1 (two reads)
# For comparison only, the existing AXI-based supervisor runs in the same loop exactly as before (heartbeat = frame
# counter over 60 ms -> DEAD; host canary once a second -> BLIND); its verdict is the truth label of the trial
# ("fatal" = DEAD / BLIND / ALIVE_UNHEALED). It does NOT end the observation: after its alarm the pins are watched
# for POST more ms (3000 after BLIND, 13500 after DEAD = past the 10.7 s escalation; 46 s / 90 s if the stall holds
# an episode / the injector lines), so that a slower pin (wd_unrecoverable) can still answer. No canary after the
# host alarm (a canary is a second upset).
# Arms, 7 slots: 0-4 essential, 5 sham (mask-0 read-modify-write), 6 ctrl (no injector activity) -> N = 140 gives
# 100 : 20 : 20. The host canaries run in all arms: sham / ctrl give the false-alarm baseline of BOTH supervisors.
# Lines:  VLS  the verdict-layer row (as sup_block.tcl)
#         PSUP idx,far,word,bit,arm,kind,axi_verdict,axi_alarm_ms, pin_alarm (first pin: HB / SF / -), pin_alarm_ms_ub,
#              hb_ms_ub, sf_ms_ub (first time each pin alarmed, ms after the injection, host upper bounds; -1 never),
#              hb_back_ms_ub, checks (pin checks made), edge0 (pin checks whose GPIO edge latch saw NO edge),
#              ttc_d (TTC0 count over the trial), obs_ms, and at the end of the observation: sf_pin, CAPFLAGS, live word
#              then (2026-11-26) sf_src / sf_src_end = which source held SELF_FAULT when the SF pin was first seen /
#              at the end (hs = hit-storm CAPFLAGS b3, wdu = wd_unrecoverable b14, can = canary_fail; lib.tcl sf_source),
#              can_sf / can_end = canary page (lib.tcl canary_brief: status, consecutive misses, last verdict=code
#              incl. MISS_BUSY=12, passes, misses total, raw) at the same two moments, raw_d (canary events excluded)
#              - attribution only: the pin decision itself still reads nothing but the two pins
#         BLOCK start=<START> end=<n> stop=<none|verdict>
# Self-test without a board: tclsh pins_selftest.tcl
if {![info exists ::VL_MOCK]} { connect }
set ::PSUP_HERE [file dirname [file normalize [info script]]]
source [file join $::PSUP_HERE lib.tcl]
source [file join $::PSUP_HERE pins.tcl]
if {[info exists ::env(PINS_T)] && $::env(PINS_T) ne ""} { set ::PINS(T) $::env(PINS_T) }

# one trial. Returns the verdict-layer dict + keys pin_* (see PSUP above).
proc ps_trial {far word bit args} {
  array set o {-arm inj -window 6000 -canary_every 1000}
  array set o $args
  set S [vl_pre 0x1]; dict set S arm $o(-arm)
  dict set S canary_before [canary_ok]
  if {![dict get $S canary_before]} { dict lappend S void canary_dead_before }
  # pins before the trial: alive, SELF_FAULT 0 - else the trial says nothing about the pins
  lassign [pins_check] al0 a0 sf0
  if {$al0 ne ""} { dict lappend S void pins_pre:$al0 }
  set mask [expr {$o(-arm) eq "inj" ? (1 << $bit) : 0}]
  set img0 {}; set rej 0
  if {$o(-arm) ne "ctrl"} { set img0 [readframe $far]; set rej [rejflags]; drain }
  set r0 [raw_snap]; set ttc0 [pins_ttc]; pins_edge_get   ;# 2026-11-26: canary-aware, consistent pair (lib.tcl raw_snap)
  if {$o(-arm) ne "ctrl"} { inject 0x1 $far $word $mask; set rej [expr {$rej | [rejflags]}] } else { after 75 }
  set t0 [clock milliseconds]; set v alive; set ms $o(-window); set seen 0; set tc $t0; set tend $o(-window)
  set thb -1; set tsf -1; set tback -1; set first -; set tfirst -1; set nchk 0; set nedge0 0; set holds -; set sfsrc -; set cansf -
  after 80; if {[capf] & 2} { if {[capfar] == $far + 2} { set seen 1 }; cc }
  set raw_d [raw_excl $r0 [raw_snap]]
  while {[set t [expr {[clock milliseconds] - $t0}]] < $tend} {
    # --- the supervisor under test: pins only ---
    lassign [pins_check] al a sf; incr nchk; set tp [expr {[clock milliseconds] - $t0}]
    if {![pins_edge_get]} { incr nedge0 }
    if {$sf && $tsf < 0} { set tsf $tp; set sfsrc [sf_source]; set cansf [canary_brief] }   ;# attribution: logged, not used by the pin decision
    if {!$a && $thb < 0} { set thb $tp }
    if {$a && $thb >= 0 && $tback < 0} { set tback $tp }
    if {$al ne "" && $tfirst < 0} { set tfirst $tp; set first [lindex [split $al +] 0] }
    # --- for comparison: the AXI-based host supervisor, until its own alarm ---
    if {$v eq "alive"} {
      if {[capf] & 2} { if {[capfar] == $far + 2} { set seen 1 }; cc }
      if {![heartbeat_ok]} { set v DEAD; set ms [expr {[clock milliseconds] - $t0}]
      } elseif {[clock milliseconds] - $tc >= $o(-canary_every)} { set tc [clock milliseconds]
        if {![canary_ok]} { set v BLIND; set ms [expr {[clock milliseconds] - $t0}] } }
      if {$v ne "alive"} { set holds [wdholds]; set post [expr {$v eq "DEAD" ? 13500 : 3000}]
        if {$v eq "DEAD" && [string match *episode* $holds]} { set post 46000 }
        if {$v eq "DEAD" && [string match *inj_* $holds]} { set post 90000 }
        set tend [expr {$ms + $post}] }
    } elseif {$tsf >= 0 && $thb >= 0 && $tp + 1500 < $tend} { set tend [expr {$tp + 1500}] }   ;# both pins have answered
    after 40 }
  set obs [expr {[clock milliseconds] - $t0}]
  dict set S alarm_ms_ub $ms; dict set S rej $rej
  set ttc1 [pins_ttc]
  dict set S pin_first $first; dict set S pin_ms $tfirst; dict set S pin_hb_ms $thb; dict set S pin_sf_ms $tsf
  dict set S pin_back_ms $tback; dict set S pin_checks $nchk; dict set S pin_edge0 $nedge0; dict set S pin_obs_ms $obs
  dict set S pin_ttc_d [expr {$ttc0 < 0 ? -1 : (($ttc1 - $ttc0) & 0xFFFF)}]; dict set S axi $v; dict set S holds $holds
  dict set S pin_sf_end [pins_sf]; dict set S capf_end [capf]; dict set S live_end [live]
  dict set S sf_src $sfsrc; dict set S can_sf $cansf; dict set S can_end [canary_brief]; dict set S sf_src_end [sf_source]; dict set S can [dict get $S can_end]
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
proc ps_row {idx d} {
  set l [dict get $d live_end]; set c [dict get $d capf_end]
  puts [format "PSUP,%d,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,sf_pin=%s,capf=0x%08X,live=0x%08X,holds=%s,{%s},sf_src=%s,sf_src_end=%s,can_sf=%s,can_end=%s,raw_d=%s" $idx \
    [dict get $d far] [dict get $d word] [dict get $d bit] [dict get $d arm] [dict get $d kind] [dict get $d verdict] [dict get $d axi] [dict get $d alarm_ms_ub] \
    [dict get $d pin_first] [dict get $d pin_ms] [dict get $d pin_hb_ms] [dict get $d pin_sf_ms] [dict get $d pin_back_ms] \
    [dict get $d pin_checks] [dict get $d pin_edge0] [dict get $d pin_ttc_d] [dict get $d pin_obs_ms] [dict get $d pin_sf_end] $c $l [dict get $d holds] [livestr $l] \
    [dict get $d sf_src] [dict get $d sf_src_end] [dict get $d can_sf] [dict get $d can_end] [dict get $d raw_d]] }
proc ps_fatal {v} { return [expr {$v in {DEAD BLIND ALIVE_UNHEALED} || [string match *_FP* $v]}] }
if {[info exists ::PSUP_NORUN]} { return }

lassign $argv N LIST WIN seed START
vl_header pins_sup {*}$argv
if {$LIST eq "" || ![file exists $LIST]} { error "pins_sup: need a target list from selfupset_ebd.py (argv 2)" }
# 2026-11-26: env PINS_ARMS=6211 -> the three-arm scheme of sup_block.tcl (10 slots: 6 essential, 2 true-control =
# non-essential bit of a used frame (list kind ebd0), 1 sham, 1 ctrl; N = 500 -> 300 : 100 : 50 : 50); default = the
# 7-slot pins scheme above
set ARMS [expr {[info exists ::env(PINS_ARMS)] && $::env(PINS_ARMS) eq "6211" ? 6211 : 7}]
set fh [open $LIST]; set E {}; set C {}; set listsha ""
while {[gets $fh line] >= 0} {
  if {[string match "#*" $line]} { regexp {bit_sha256=(\w+)} $line -> listsha; continue }
  lassign $line far word bit kind cls
  if {$kind eq "ebd1"} { lappend E [list $far $word $bit $kind $cls] } elseif {$kind eq "ebd0"} { lappend C [list $far $word $bit $kind $cls] } }
close $fh
set bitsha [lindex [exec sha256sum $BIT] 0]
puts "# list $LIST: [llength $E] essential targets; list bit_sha256=[string range $listsha 0 15] board bit_sha256=[string range $bitsha 0 15]; pins T=$::PINS(T) ms minN=$::PINS(minN)"
if {$listsha ne $bitsha} { error "pins_sup: the list was built for another bitstream ($listsha != $bitsha)" }
proc shuffled {L} { global seed; set S {}
  foreach x $L { set seed [expr {($seed * 1103515245 + 12345) & 0x7FFFFFFF}]; lappend S [list $seed $x] }
  set o {}; foreach p [lsort -integer -index 0 $S] { lappend o [lindex $p 1] }; return $o }
set E [shuffled $E]; set C [shuffled $C]
puts "# arms scheme $ARMS ([llength $C] control targets); fabric canary_hw=$::VL(canary_hw) canary=[expr {[info exists ::env(R119_CANARY)] ? $::env(R119_CANARY) : "-"}]"
proc ps_slot {n} { global ARMS
  if {$ARMS == 6211} { set s [expr {$n % 10}]
    if {$s in {3 7}} { return control } elseif {$s == 5} { return sham } elseif {$s == 9} { return ctrl } else { return essential } }
  set s [expr {$n % 7}]; if {$s == 5} { return sham } elseif {$s == 6} { return ctrl } else { return essential } }
proc ps_up {} { board_up; after 2500; set s [pins_init]; after 30; return $s }
puts "PINS_INIT [ps_up]"
set s [pins_sample 400]; lassign [pins_ttc_rate 500] td tms
puts "HBREF healthy board: sample={$s} alive=[pins_alive] ($::PINS(last)) edge10=[pins_edge 10] ttc=$td/${tms}ms scan60=[scan_rate 60] [wdinfo]"
vl_sup_header
set n 0; set ie 0; set ic 0; array set T {}; array set A {}; set stop none; set first 1
while {$n < $START} { set k [ps_slot $n]; if {$k eq "essential"} { incr ie } elseif {$k eq "control"} { incr ic }; incr n }
while {$n < $N} {
  set kind [ps_slot $n]
  if {$kind eq "sham"}        { set t [lindex $E $ie]; set arm sham
  } elseif {$kind eq "ctrl"}  { set t [lindex $E $ie]; set arm ctrl
  } elseif {$kind eq "control"} { set t [lindex $C $ic]; incr ic; set arm inj
  } else                      { set t [lindex $E $ie]; incr ie; set arm inj }
  if {$t eq ""} break
  lassign $t far w b k0 cls
  if {!$first && !$::VL(reprog)} { ps_up }
  set first 0
  set d [ps_trial $far $w $b -arm $arm -window $WIN]
  dict set d far $far; dict set d word $w; dict set d bit $b; dict set d kind $kind; dict set d class $cls
  set rec -; set v [dict get $d verdict]
  if {$v ni {ALIVE_HEALED SHAM_OK CTRL_OK NOTLANDED REFUSED}} { set rec [vl_sup_recover]; pins_init }
  dict set d recover_ms $rec
  incr n; vl_sup_row $n $d; ps_row $n $d; vl_tally T $d
  set key "$kind:$v"; if {![info exists A($key)]} { set A($key) 0 }; incr A($key)
  if {[ps_fatal $v] || [dict get $d pin_first] ne "-"} { set stop [expr {[ps_fatal $v] ? $v : "PINALARM_[dict get $d pin_first]"}]; break }
}
vl_summary "PINS-SUPERVISED block window=$WIN start=$START" T
foreach kind {essential control sham ctrl} { set tot 0; set s {}
  foreach k [lsort [array names A "$kind:*"]] { incr tot $A($k); lappend s "[lindex [split $k :] 1]=$A($k)" }
  if {$tot} { puts [format "arm %-9s n=%-4d %s" $kind $tot [join $s {  }]] } }
puts "final: [recword] [livestr [live]] pins=[pins_raw]"
puts "BLOCK start=$START end=$n stop=$stop"
