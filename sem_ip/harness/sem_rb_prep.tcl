# sem_rb_prep.tcl <bit|-> [F W M ...]   (xsdb; same contract as vivado/rb_prep.tcl)
# Programs (or attaches), optionally plants bits with SEM held in IDLE (it cannot correct them there),
# and leaves SEM in IDLE: no ICAP traffic while rb_jtag.tcl reads the device over JTAG.
# Ends with "EXPECT f:w:m ..." (planted words) and "PREP handoff=<idle ok> frames_static=<status stable>".
connect
set b [lindex $argv 0]
if {$b ne "-"} { set ::env(HBIT) $b }
source [file join [file dirname [file normalize [info script]]] sem_lib.tcl]
if {$b ne "-"} { board_up; after 1000 } else { sem_attach }
puts "pre: status=[ststr] hb=[hb_alive 100] id=[format 0x%08X [rd 0x3C]]"
set ok [sem_idle]
sem_clear
set expect {}
foreach {F W M} [lrange $argv 1 end] { set F [expr {$F}]; set M [expr {$M}]
  set fail 0; for {set i 0} {$i < 32} {incr i} { if {($M >> $i) & 1} { if {![sem_inject $F $W $i]} { incr fail } } }
  puts [format "PLANT far=0x%06X word=%d mask=0x%08X fail=%d status=%s" $F $W $M $fail [ststr]]
  lappend expect [format %06X:%d:%08X $F $W $M] }
puts "EXPECT [join $expect]"
# F0 finding 2026-11-27: SEM 4.1 does not survive readback_hw_device (it is left in status_initialization, silent,
# deaf to commands, until reprogrammed). So the "full" phase of an event cannot release SEM after the held readback;
# sem_rb.sh event re-programs, re-plants the same bits and lets SEM correct them HERE (env SEM_PREP_OBSERVE=1),
# then puts SEM back to Idle for the correction readback.
if {[info exists ::env(SEM_PREP_OBSERVE)] && $::env(SEM_PREP_OBSERVE)} {
  set ok2 [sem_observe]; set t0 [clock milliseconds]; set last [rd 0x28]; set tq $t0
  while {[clock milliseconds] - $t0 < 2000} { set s [semst]; set c [rd 0x28]
    if {($s >> 7) & 1} break
    if {$c != $last} { set last $c; set tq [clock milliseconds] }
    if {($c & 0xFFFF) > 0 && !(($s >> 3) & 1) && (($s >> 2) & 1) && [clock milliseconds] - $tq > 200} break
    after 5 }
  set c [rd 0x28]; set m [mon_drain]; set tobs [rd 0x14]
  puts [format "POSTOBS observe=%d status=%s ncorr=%d nunc=%d det_us=%s corr_us=%s claims={%s} mon=%s" $ok2 [ststr] \
    [expr {$c & 0xFFFF}] [expr {($c >> 16) & 0xFFFF}] \
    [expr {[rd 0x1C] ? [d32 [rd 0x1C] $tobs]/100.0 : "-"}] [expr {[rd 0x20] ? [d32 [rd 0x20] $tobs]/100.0 : "-"}] \
    [mon_claims $m] [esc $m]]
  if {(($c >> 16) & 0xFFFF) == 0} { set ok [sem_idle] } else { set ok 1 } }
set s1 [semst]; after 200; set s2 [semst]
set stable [expr {(($s1 & 0xFE) == ($s2 & 0xFE)) && !(($s2 >> 2) & 1) && !(($s2 >> 3) & 1)}]
puts "PREP handoff=$ok frames_static=$stable status=[ststr $s2] devcfg=[format 0x%08X [mrd -force -value 0xF8007000]]"
