# sem_scan2.tcl (xsdb; env HBIT) - scan-order probe: two single bits in frames far apart (LFA 0x39B and 0xC55),
# planted in both orders; host polls N_CORR (CYC_NOW stamp per increment) to see the gap between the two corrections.
connect
source [file join [file dirname [file normalize [info script]]] sem_lib.tcl]
board_up
proc probe {tag ups} {
  sem_idle; sem_clear
  foreach u $ups { lassign $u F W b; sem_inject $F $W $b }
  set ti [rd 0x18]
  sem_observe; set tc [rd 0x14]
  set n 0; set ev {}; set t0 [clock milliseconds]
  while {[clock milliseconds] - $t0 < 1500} { set c [expr {[rd 0x28] & 0xFFFF}]
    if {$c != $n} { set n $c; lappend ev "$c@[expr {[d32 [rd 0x10] $tc]/100.0}]us" } }
  set m [mon_drain]
  puts [format "SCAN2 %-6s inj2obs_us=%.1f det_us=%.2f corr1_us=%.2f ncorr=%d polled={%s} order={%s}" $tag [expr {[d32 $tc $ti]/100.0}] \
    [expr {[d32 [rd 0x1C] $tc]/100.0}] [expr {[d32 [rd 0x20] $tc]/100.0}] $n $ev [regexp -all -inline {PA [0-9A-F]+} $m]]
}
probe AB {{0x000D23 84 22} {0x401191 84 20}}
probe BA {{0x401191 84 20} {0x000D23 84 22}}
probe AB {{0x000D23 84 22} {0x401191 84 20}}
puts "SCAN2 done status=[ststr]"
