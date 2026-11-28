# sem_lib.tcl - xsdb library for the SEM 4.1 build (thesis-extras/sem-ip; NOT RUN YET). Source after `connect`.
# Self-contained on purpose: the repo's lib.tcl board_up writes scrubber CTRL words to 0x43C0000C, which in
# this build is SEM's CMD register (a stray strobe = an injection command). Register map: PLAN.md §2.
# env: HBIT = SEM bitstream (required), SEM_PS7 = ps7_init.tcl (default: the repo's scrubber one, identical
# config - run_builds.sh checks that), SEM_CALIB = calibration file written by sem_calibrate.
set ::SEMB 0x43C00000
set ::SEMH [file dirname [file dirname [file normalize [info script]]]]
if {![info exists ::env(HBIT)]} { error "set HBIT to the SEM bitstream" }
set BIT $::env(HBIT)
set PS7 [expr {[info exists ::env(SEM_PS7)] ? $::env(SEM_PS7) : "/home/jvra/Unipi/fpgaMaster-int/vivado/scrubber2025/scrubber2025.gen/sources_1/bd/scrubber_injection/ip/scrubber_injection_processing_system7_0_0/ps7_init.tcl"}]
source $PS7

# ---- SEM command encodings: UNVERIFIED reading of PG036 v4.1 "Error Injection Interface Commands" -------
# sem_calibrate (Friday F1) must confirm them before any campaign; sem_require_calib refuses otherwise.
array set ::SEM_CMD { idle 0xE000000000 observe 0xA000000000 reset 0xB000000000 inject 0xC000000000 }
# physical-address injection layout: field -> {lsb width}; alternatives tried by sem_calibrate if the
# controller's own report names another bit. block/half/row/col/minor = FAR fields (z7geom.py layout).
set ::SEM_LAYOUT { bit {0 5} word {5 7} minor {12 7} col {19 10} row {29 5} half {34 1} block {35 1} }
if {[info exists ::env(SEM_LAYOUT)]} { set ::SEM_LAYOUT $::env(SEM_LAYOUT) }

# ---- JTAG access with one DAP recovery (as lib.tcl) --------------------------------------------------
proc select_arm {} {
  if {[catch {targets -set -filter {name =~ "ARM*#0"}}]} {
    puts "DAP wedged - recovering"; catch {targets -set 1}; catch {rst -system}; after 2000
    targets -set -filter {name =~ "ARM*#0"} } }
proc rd {off} { if {[catch {set v [mrd -force -value [expr {$::SEMB + $off}]]}]} { select_arm; set v [mrd -force -value [expr {$::SEMB + $off}]] }; return $v }
proc wr {off v} { if {[catch {mwr -force [expr {$::SEMB + $off}] $v}]} { select_arm; mwr -force [expr {$::SEMB + $off}] $v } }
proc d32 {a b} { return [expr {($a - $b) & 0xFFFFFFFF}] }
proc semst {} { return [expr {[rd 0x0C] & 0xFF}] }
proc ststr {{s ""}} { if {$s eq ""} { set s [semst] }
  set o {}; foreach {b n} {0 hb 1 init 2 obs 3 corr 4 cls 5 inj 6 ess 7 unc} { if {($s >> $b) & 1} { lappend o $n } }
  return [join $o +] }
proc obs {}  { return [expr {([semst] >> 2) & 1}] }
proc hb_edges {} { return [expr {([rd 0x0C] >> 16) & 0xFFFF}] }
proc hb_alive {{ms 100}} { set a [hb_edges]; after $ms; return [expr {[hb_edges] != $a}] }

proc board_up {} {
  global BIT
  set ::SEM(reprog) 1; incr ::SEM(nboard_up)
  for {set attempt 0} {$attempt < 3} {incr attempt} {
    select_arm; fpga $BIT; ps7_init; ps7_post_config
    if {[catch { mwr -force 0xF8007000 0x4600E07F; set id [rd 0x3C] } e]} {
      puts "board_up: AXI failed ($e), DAP recovery"; catch {targets -set 1}; catch {rst -system}; after 3000; continue }
    if {$id != 0x5E4A0001} { error [format "board_up: harness ID 0x%08X - not a SEM build" $id] }
    # SEM initialises after configuration (CRC/ECC sweep), then enters observation by itself
    set t [clock milliseconds]
    while {![obs] && [clock milliseconds] - $t < 5000} { after 20 }
    set ::SEM(init_cyc) [rd 0x18]
    puts [format "board_up: observation=%d after %d ms host; T_OBS=%u cycles from FCLK start (%.3f ms) status=%s" \
      [obs] [expr {[clock milliseconds]-$t}] $::SEM(init_cyc) [expr {$::SEM(init_cyc)/1e5}] [ststr]]
    return }
  error "board_up: DAP did not recover" }
proc sem_attach {} { select_arm; set id [rd 0x3C]; if {$id != 0x5E4A0001} { error [format "attach: ID 0x%08X" $id] }; set ::SEM(reprog) 0 }
array set ::SEM {reprog 1 nboard_up 0 init_cyc 0}

# ---- commands ----------------------------------------------------------------------------------------
proc sem_cmd40 {a} { wr 0x00 [expr {$a & 0xFFFFFFFF}]; wr 0x04 [expr {($a >> 32) & 0xFF}]; wr 0x08 0x1 }
proc wait_st {bit val ms} { set t [clock milliseconds]
  while {[clock milliseconds] - $t < $ms} { if {(([semst] >> $bit) & 1) == $val} { return 1 }; after 5 }
  return 0 }
proc sem_idle {} {
  sem_cmd40 $::SEM_CMD(idle)
  set ok [expr {[wait_st 2 0 500] && [wait_st 3 0 2000]}]
  return $ok }
proc sem_observe {} { wr 0x08 0x0; sem_cmd40 $::SEM_CMD(observe); return [wait_st 2 1 500] }
proc sem_clear {} { wr 0x08 0x6; set ::MONBUF "" }          ;# clear stamps/counters/sticky + flush monitor FIFO
# F1a/F1b 2026-11-27 (silicon): the C0.. form with fields below bit 29 is decoded by SEM 4.1 as the LINEAR frame
# address form {1100 0000000 LFA[16:0] WORD[6:0] BIT[4:0]}: it echoed "N C000D23A96" and reported LA 00000D23 /
# PA 0040148D. The physical form with half/row bits set (bit 34) was echoed but injected nothing. So the harness
# now uses the LINEAR form; LFA = index of the frame in the FDRI frame order INCLUDING the 2 pad frames per row
# (z7geom.far_sequence): verified PA 0x40148D <-> LA 0xD23 and PA 0x401614 <-> LA 0xD8E from SEM's own reports.
set ::SEM_ADDRMODE [expr {[info exists ::env(SEM_ADDRMODE)] ? $::env(SEM_ADDRMODE) : "linear"}]
set ::Z7_CLB_COLS {42 30 36 36 36 36 28 36 36 28 36 36 36 36 28 36 36 28 36 36 36 36 28 36 36 28 36 36 36 36 36 36 36 36 30 36 36 36 36 30 36 36 28 36 36 36 28 36 36 28 36 36 36 36 30 42}
proc lfa_build {} { set j 0
  foreach {blk cols} [list 0 $::Z7_CLB_COLS 1 {128 128 128 128 128}] { foreach h {0 1} {
    set c 0; foreach n $cols { for {set m 0} {$m < $n} {incr m} {
      set ::LFA([expr {($blk << 23) | ($h << 22) | ($c << 7) | $m}]) $j; incr j }; incr c }
    incr j 2 } } }
lfa_build
proc sem_addr_linear {far word bit} {
  set far [expr {$far}]
  if {![info exists ::LFA($far)]} { error [format "sem_addr: FAR 0x%06X not in the frame map" $far] }
  return [expr {0xC000000000 | ($::LFA($far) << 12) | ($word << 5) | $bit}] }
proc sem_addr {far word bit} {
  if {$::SEM_ADDRMODE eq "linear"} { return [sem_addr_linear $far $word $bit] }
  set f [dict create bit $bit word $word minor [expr {$far & 127}] col [expr {($far >> 7) & 1023}] \
           row [expr {($far >> 17) & 31}] half [expr {($far >> 22) & 1}] block [expr {($far >> 23) & 7}]]
  set a $::SEM_CMD(inject)
  foreach {k lw} $::SEM_LAYOUT { lassign $lw lsb w; set v [dict get $f $k]
    if {$v >= (1 << $w)} { error "sem_addr: $k=$v does not fit $w bits" }
    set a [expr {$a | ($v << $lsb)}] }
  return $a }
# one bit; SEM must be idle. Waits for the injection to complete (status_injection falls: N_INJ_DONE +1).
# F1a 2026-11-27: harness RTL bug - N_INJ_DONE (0x34) counts falling edges of st(2)=status_observation, not of
# st(5)=status_injection (sem_axi_harness.vhd line 118). Not rebuilt (would change the bit sha / lists); instead
# completion is taken from SEM's own monitor: every accepted injection echoes "N <addr>\rSC 10\rSC 00\rI> ".
set ::MONBUF ""
proc mon_raw {{max 4096}} { set s ""
  for {set i 0} {$i < $max} {incr i} { set v [rd 0x2C]; if {!(($v >> 8) & 1)} { break }; append s [format %c [expr {$v & 0xFF}]] }
  return $s }
proc sem_inject {far word bit} {
  set a [sem_addr $far $word $bit]; set tok [format "N %010X" $a]
  sem_cmd40 $a
  set t [clock milliseconds]; set s ""
  while {[clock milliseconds] - $t < 300} { append s [mon_raw]
    set k [string first $tok $s]
    if {$k >= 0 && [regexp {SC 10\s+SC 00\s+I>} [string range $s $k end]] && !(([semst] >> 5) & 1)} { append ::MONBUF $s; return 1 }
    after 2 }
  append ::MONBUF $s; return 0 }
proc mon_drain {{max 4096}} { set s $::MONBUF; set ::MONBUF ""; append s [mon_raw $max]; return $s }
# SEM's own claims: per correction block "PA <hex> LA <hex> WD xx BT xx(detected) COR WD xx BT xx ... END",
# one {PA word bit} per bit SEM says it corrected (WD/BT hex). Verified format at F1b.
proc mon_claims {txt} { set c {}
  # (Tcl AREs take greediness from the first quantifier, so split on "PA " instead of a non-greedy block regexp)
  foreach part [lrange [split [string map {"PA " "\x01"} $txt] "\x01"] 1 end] {
    if {![regexp {^([0-9A-Fa-f]+)} $part - pa]} continue
    set k [string first COR $part]; if {$k < 0} continue
    set e [string first END $part $k]; if {$e < 0} { set e end }
    foreach {- wd bt} [regexp -all -inline {WD\s+([0-9A-Fa-f]+)\s+BT\s+([0-9A-Fa-f]+)} [string range $part $k $e]] {
      lappend c [list [format 0x%06X [expr {"0x$pa" & 0x3FFFFFF}]] [scan $wd %x] [scan $bt %x]] } }
  return $c }
proc esc {s} { return [string map {"\n" "\\n" "\r" "\\r" "," ";"} $s] }

# ---- one trial: ups = {{FAR word mask} ...}; arm inj|sham|ctrl ---------------------------------------
proc sem_trial {ups args} {
  array set o {-arm inj -watch 2000 -settle 300}; array set o $args
  set d [dict create arm $o(-arm) reprog $::SEM(reprog) nbits 0 planted no inj_fail 0 verdict VOID]
  set ::SEM(reprog) 0
  if {![hb_alive 60] || ![obs]} { dict set d why "not observing before trial ([ststr])"; return $d }
  if {![sem_idle]} { dict set d why "no idle"; return $d }
  sem_clear
  set n 0; set fail 0
  if {$o(-arm) eq "inj"} {
    foreach u $ups { lassign $u F W M; set F [expr {$F}]; set M [expr {$M}]
      for {set b 0} {$b < 32} {incr b} { if {($M >> $b) & 1} { incr n; if {![sem_inject $F $W $b]} { incr fail } } } } }
  dict set d nbits $n; dict set d inj_fail $fail
  dict set d planted [expr {$o(-arm) ne "inj" ? "n/a" : ($fail == 0 && $n > 0 ? "yes" : "no")}]
  set t0 [clock milliseconds]
  if {![sem_observe]} { dict set d verdict HUNG; dict set d why "no observation after command"; return $d }
  # wait: uncorrectable, or correction(s) finished and quiet for -settle ms, or the window
  set last [rd 0x28]; set tq [clock milliseconds]
  while {[clock milliseconds] - $t0 < $o(-watch)} {
    set s [semst]; set c [rd 0x28]
    if {($s >> 7) & 1} { break }
    if {$c != $last} { set last $c; set tq [clock milliseconds] }
    if {($c & 0xFFFF) > 0 && !(($s >> 3) & 1) && (($s >> 2) & 1) && [clock milliseconds] - $tq > $o(-settle)} { break }
    after 5 }
  set s [semst]; set c [rd 0x28]; set st [rd 0x0C]
  set tobs [rd 0x18]; set tcmd [rd 0x14]; set tcr [rd 0x1C]; set tcf [rd 0x20]; set tun [rd 0x24]
  dict set d ncorr [expr {$c & 0xFFFF}]; dict set d nunc [expr {($c >> 16) & 0xFFFF}]
  # F1b 2026-11-27: harness RTL swaps two edge detectors - 0x18 "T_OBS" actually stamps the last RISING
  # status_injection (st(5)), 0x34 "N_INJ_DONE" counts FALLING status_observation (st(2)). Latencies are therefore
  # referenced to T_CMD (0x14) = cycle of the last strobe = the Enter-Observation command, issued after the plant.
  dict set d inj2obs_us [expr {[d32 $tcmd $tobs] / 100.0}]
  dict set d det_us  [expr {$tcr ? [d32 $tcr $tcmd] / 100.0 : "-"}]
  dict set d corr_us [expr {$tcf ? [d32 $tcf $tcmd] / 100.0 : "-"}]
  dict set d unc_us  [expr {$tun ? [d32 $tun $tcmd] / 100.0 : "-"}]
  dict set d txfull [expr {($st >> 10) & 1}]; dict set d ovf [expr {($st >> 11) & 1}]
  dict set d status [ststr $s]; dict set d host_ms [expr {[clock milliseconds] - $t0}]
  set m [mon_drain]; dict set d mon [esc $m]; dict set d claims [mon_claims $m]
  set alive [hb_alive 60]
  if {[dict get $d nunc] > 0} { set v UNCORRECTABLE
  } elseif {$o(-arm) ne "inj"} { set v [expr {[dict get $d ncorr] == 0 ? "[string toupper $o(-arm)]_OK" : "[string toupper $o(-arm)]_FP"}]
  } elseif {[dict get $d planted] ne "yes"} { set v NOTPLANTED
  } elseif {!$alive || !(($s >> 2) & 1)} { set v HUNG
  } elseif {[dict get $d ncorr] == 0} { set v MISSED
  } else { set v CORRECTED }
  dict set d verdict $v
  return $d }
set ::SEM_COLS {arm reprog nbits planted inj_fail verdict ncorr nunc inj2obs_us det_us corr_us unc_us host_ms txfull ovf status claims mon}
proc sem_row {tag idx d} { set o [list $tag $idx]
  foreach k $::SEM_COLS { lappend o [expr {[dict exists $d $k] ? [string map {"," ";"} [dict get $d $k]] : "-"}] }
  puts "SEMROW,[join $o ,]" }
proc sem_header {} { puts "SEMROW,tag,idx,[join $::SEM_COLS ,]" }
# calibration record: refuse campaigns on a bitstream whose command layout was not confirmed on silicon
proc sem_require_calib {} { global BIT
  set sha [lindex [exec sha256sum $BIT] 0]; set f $::SEMH/harness/calib_ok.txt
  if {![file exists $f] || ![string match "*$sha*" [read [open $f]]]} { error "no calib_ok for $sha (run sem_calibrate.tcl first)" }
  return $sha }
