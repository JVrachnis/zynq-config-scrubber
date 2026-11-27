# pins_probe.tcl [attach]   env HBIT   - first contact with the PS-side pins: access recipe, statistics, pause / resume.
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header pins_probe {*}$argv
if {[lindex $argv 0] eq "attach"} { puts "attach: CTRL found [format 0x%X [vl_attach]]" } else { board_up; after 2500 }
puts "pre: axi={[axi_sane]} scan=[scan_rate 40] [wdinfo]"
puts "regs before init: APER_CLK_CTRL=[format 0x%08X [mrd -force -value 0xF800012C]] DATA_2_RO=[format 0x%X [pins_rd 0x68]] DIRM_2=[format 0x%X [pins_rd 0x284]] OEN_2=[format 0x%X [pins_rd 0x288]] INT_MASK_2=[format 0x%X [pins_rd 0x28C]] INT_STAT_2=[format 0x%X [pins_rd 0x298]] INT_TYPE_2=[format 0x%X [pins_rd 0x29C]] INT_POL_2=[format 0x%X [pins_rd 0x2A0]] INT_ANY_2=[format 0x%X [pins_rd 0x2A4]]"
puts "PINS_INIT [pins_init]"
puts "regs after init: INT_MASK_2=[format 0x%X [pins_rd 0x28C]] INT_STAT_2=[format 0x%X [pins_rd 0x298]] INT_TYPE_2=[format 0x%X [pins_rd 0x29C]] INT_ANY_2=[format 0x%X [pins_rd 0x2A4]] TTC CLK_CNTRL=[format 0x%X [mrd -force -value 0xF8001000]] CNT_CNTRL=[format 0x%X [mrd -force -value 0xF800100C]]"
for {set k 0} {$k < 3} {incr k} { set s [pins_sample 1000]
  puts "SAMPLE $k {$s} frac1=[format %.3f [expr {[dict get $s hb1] / 1000.0}]] ms_per_read=[format %.3f [expr {[dict get $s ms] / 1000.0}]]" }
set al {}; for {set k 0} {$k < 20} {incr k} { pins_alive; lappend al [lrange $::PINS(last) 0 2] }; puts "ALIVE x20 (alive reads ms): $al"
set e {}; foreach ms {1 2 5 10 20 50} { lappend e "$ms:[pins_edge $ms]" }; puts "EDGE latch after clear + wait ms: $e"
for {set k 0} {$k < 3} {incr k} { lassign [pins_ttc_rate 1000] d ms; puts "TTC count in $ms ms: $d  ([format %.1f [expr {$d * 1000.0 / $ms}]] rising edges/s -> pass period [expr {$d ? [format %.3f [expr {$ms / (2.0 * $d)}]] : {-}}] ms); sweeps(AXI)=[sweeps]" }
# pause: CTRL b5 scan_pause
ctrl 0x21; after 50
set s [pins_sample 300]; set a [pins_alive]; set l $::PINS(last); lassign [pins_ttc_rate 500] d ms
puts "PAUSED (CTRL 0x21): sample={$s} alive=$a ($l) check={[pins_check]} edge50=[pins_edge 50] ttc=$d/${ms}ms scan60=[scan_rate 60] sweeps=[sweeps],[sweeps],[sweeps]"
ctrl 0x1; after 50
set s [pins_sample 300]; set a [pins_alive]; set l $::PINS(last); lassign [pins_ttc_rate 500] d ms
puts "RESUMED (CTRL 0x1): sample={$s} alive=$a ($l) check={[pins_check]} edge50=[pins_edge 50] ttc=$d/${ms}ms scan60=[scan_rate 60]"
# enable low
ctrl 0x0; after 50
set a [pins_alive]; set l $::PINS(last); puts "ENABLE LOW (CTRL 0x0): alive=$a ($l) check={[pins_check]} edge50=[pins_edge 50] scan60=[scan_rate 60]"
ctrl 0x1; after 200
set a [pins_alive]; set l $::PINS(last); puts "ENABLE HIGH (CTRL 0x1): alive=$a ($l) check={[pins_check]} edge50=[pins_edge 50] scan60=[scan_rate 60] canary=[canary_ok] raw_static=[raw_static 100]"
puts "end: axi={[axi_sane]} [recword] [guardstr] [wdinfo] pins=[pins_raw]"
# five timed pause / release cycles (added 17:22 for the r118e_test run): ms from the CTRL write to the decision
for {set k 1} {$k <= 5} {incr k} {
  set t [clock milliseconds]; ctrl 0x21; set a [pins_alive]; set td [expr {[clock milliseconds] - $t}]; set e [pins_edge 20]; set sw "[sweeps],[sweeps]"
  after [expr {300 * $k}]
  set a2 [pins_alive]; set t [clock milliseconds]; ctrl 0x1; set n 0; while {![pins_alive 20 4] && $n < 50} { incr n }; set tr [expr {[clock milliseconds] - $t}]
  puts "CYCLE $k: paused alive=$a after ${td} ms edge20=$e sweeps=$sw still_dead_after_[expr {300 * $k}]ms=[expr {!$a2}] | released: alive again after ${tr} ms (retries $n) edge20=[pins_edge 20] sf_pin=[pins_sf]" }
puts "end2: axi={[axi_sane]} canary=[canary_ok] raw_static=[raw_static 100] [wdinfo] pins=[pins_raw]"
