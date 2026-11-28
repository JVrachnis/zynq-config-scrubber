# hs120.tcl LIST N_BELOW N_ABOVE REPS   env HBIT (r120_test), canary OFF. 2026-11-28 copy of followup/hitstorm.tcl:
# CTRL base per arm (0x40001 = CTRL b18 HS_TEST_SEL -> hit-storm limit 16; 0x1 = limit 64), HOLD = base|0x40,
# expected flag per arm; extra arm above64 (b18 = 0, expect no flag, as r119d).
# Deliberate hit storm: plant N single-bit upsets in N distinct frames under HOLD_CORRECTION (0x41: scan runs,
# no episode starts), then release (0x1). Every planted frame costs >= 1 WRITING episode and no pass can be clean
# until all are written, so N > 64 must raise the sticky hit-storm flag (CAPFLAGS b3) at the 64th episode
# (rtl/v1.8/scrubber_ip.vhd hit_storm_p, scrubber_ip_pkg.vhd hit_storm_limit_c = 64; synth log: bound to 64).
# Arms (fresh board each): ctrl (HOLD on/off, no injector) | sham (N_ABOVE mask-0 RMW plants) | below (N_BELOW) |
#   above x REPS (N_ABOVE). Per arm, after release: poll sf every JTAG round trip for 3 s; then inhibit check (1 s:
#   SCRUB_DIAG STATUS[22:17] frozen, frame counter moving), pins (EMIO b1) + GIC pending 61, per-frame audit
#   (each planted frame = pre-image (corrected) or pre-image ^ planted bit (untouched); anything else = WRONG
#   WRITE), then ack (CTRL b14) -> all frames must come clean, sf 0, pin 0.
# Rows: HS,arm,n_planted,sf,t_sf_ms_ub,diag0,diag1,scan_d,pin_sf,pend61,corrected,untouched,wrong,after_ack_clean,sf_after_ack,verdict
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
lassign $argv LIST NB NA REPS
vl_header hitstorm {*}$argv
# targets: list-A "single" rows (non-essential, value 0, unmasked by construction), distinct frames, distinct
# (half,row,column) first; bitstream-match check as pins_sup.tcl
set fh [open $LIST]; set body [read $fh]; close $fh
regexp {bit_sha256=(\w+)} $body -> lsha
if {![string match "$lsha*" [lindex [exec sha256sum $BIT] 0]]} { error "hitstorm: list built for another bitstream" }
set VEC {}; regexp {set VEC \{(.*)\}} $body -> vb
set T {}; set seenF {}; set seenC {}; set rest {}
foreach r $vb { lassign $r far w m kind cap cls ess
  if {$kind ne "single" || [dict exists $seenF $far]} continue; dict set seenF $far 1
  set col [expr {$far >> 7}]
  if {[dict exists $seenC $col]} { lappend rest [list $far $w $m] } else { dict set seenC $col 1; lappend T [list $far $w $m] } }
set T [concat $T $rest]
puts "# [llength $T] distinct single-bit frames available ([dict size $seenC] distinct columns); need $NA"
if {[llength $T] < $NA} { error "hitstorm: not enough targets" }
proc diag {} { return [expr {([stat] >> 17) & 0x3F}] }
proc pend61 {} { return [expr {([::_mrd -force -value 0xF8F01204] >> 29) & 1}] }
proc gic61_on {} { set d [::_mrd -force -value 0xF8F01000]; set p [::_mrd -force -value 0xF8F0183C]
  ::_mwr -force 0xF8F0183C [expr {($p & ~0xFF00) | 0x100}]; ::_mwr -force 0xF8F01104 0x20000000; ::_mwr -force 0xF8F01000 [expr {$d | 1}] }

proc arm {name n cb expect_sf} { global T
  board_up; after 2500; pins_init; gic61_on; ctrl $cb; after 100; drain; set cbrb [mrd -force -value 0x43C0000C]
  set sel [lrange $T 0 [expr {$n - 1}]]; set img0 {}
  foreach t $sel { lappend img0 [readframe [lindex $t 0]] }          ;# pre-images (scrubber running, clean board)
  set pre [list [sf] [pins_sf] [pend61]]
  ctrl [expr {$cb | 0x40}]; after 50                                                ;# HOLD_CORRECTION: scan on, no episodes
  foreach t $sel { lassign $t far w m
    if {$name eq "ctrl"} { continue }
    inject [expr {$cb | 0x40}] $far $w [expr {$name eq "sham" ? 0 : $m}] }
  if {$name eq "ctrl"} { after [expr {$n * 75}] }
  set sfh [sf]                                                       ;# must be 0 under HOLD (no writing episode)
  drain; set d0 [diag]; set t0 [clock milliseconds]; ctrl $cb        ;# release
  set tsf -1
  while {[clock milliseconds] - $t0 < 3000} { if {[sf]} { set tsf [expr {[clock milliseconds] - $t0}]; break } }
  if {$tsf >= 0} { after 200 }
  set d1 [diag]; set f1 [frames_now]; after 1000; set d2 [diag]; set f2 [frames_now]
  set s [sf]; set psf [pins_sf]; set pd [pend61]; set src [sf_source]
  # per-frame audit (readframe does not start an episode; inhibit holds while sf = 1)
  set cor 0; set unt 0; set wrong 0; set i 0
  foreach t $sel { lassign $t far w m; set img1 [readframe $far]; set e [lindex $img0 $i]; incr i
    if {$img1 eq $e} { incr cor; continue }
    set exp [lreplace $e $w $w [format 0x%08X [expr {[lindex $e $w] ^ $m}]]]
    if {$name ne "sham" && $name ne "ctrl" && [framediff $img1 $exp] eq ""} { incr unt } else {
      incr wrong; puts "  WRONG [format 0x%06X $far] w$w: [framediff $e $img1]" } }
  # acknowledge and let the scrubber finish
  sf_ack; after 1500
  set clean 1; set i 0
  foreach t $sel { if {[readframe [lindex $t 0]] ne [lindex $img0 $i]} { set clean 0 }; incr i }
  set sfa [sf]; set pina [pins_sf]; set pda [pend61]
  ::_mwr -force 0xF8F01284 0x20000000; after 5; set pdc [pend61]
  # verdict
  set inhib [expr {!$s || ($d2 == $d1)}]
  set ok [expr {$s == $expect_sf && $psf == $s && $pd == $s && $wrong == 0 && $clean && !$sfa && !$pina && !$pdc && !$sfh && $inhib
                && [d32 $f2 $f1] > 0 && [lindex $pre 0] == 0}]
  if {$expect_sf} { set ok [expr {$ok && $unt > 0 && $cor <= 65 && $src eq "hs" && $tsf >= 0}] } else { set ok [expr {$ok && $unt == 0}] }
  set v [expr {$ok ? "PASS" : "FAIL"}]
  puts [format "HS,%s,%d,%d,%d,0x%02X,0x%02X,%d,%d,%d,%d,%d,%d,%d,%d,%s sf_src=%s inhib=%d sf_under_hold=%d pend_after_clear=%d pin_after_ack=%d pre={%s} ctrl_base=0x%X ctrl_rb=0x%X" \
    $name $n $s $tsf $d1 $d2 [d32 $f2 $f1] $psf $pd $cor $unt $wrong $clean $sfa $v $src $inhib $sfh $pdc $pina $pre $cb $cbrb]
  return $v }

puts "HS_HDR arm,n,sf,t_sf_ms_ub,diag1,diag2,frames_d_1s,pin_sf,pend61,corrected,untouched,wrong,after_ack_clean,sf_after_ack,verdict"
set res {}
lappend res [arm ctrl $NA 0x40001 0] [arm sham $NA 0x40001 0] [arm below $NB 0x40001 0]
for {set k 0} {$k < $REPS} {incr k} { lappend res [arm above $NA 0x40001 1] }
lappend res [arm above64 $NA 0x1 0]
ctrl 0x1
puts "=== HITSTORM [expr {[lsearch $res FAIL] < 0 ? "ALL PASS" : "FAIL"}] {$res} final: [recword] [livestr [live]] pins=[pins_raw] ==="
