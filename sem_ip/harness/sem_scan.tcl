# sem_scan.tcl (xsdb; env HBIT) - SEM scan-period measurement (detection-latency artefact check).
# SEM's scan resumes at the frame of the LAST injection, so a plant followed directly by Observation is found in µs.
# Here: plant bit in F, then flip+unflip one bit of frame G (net zero, leaves SEM's FAR at G):
#   G = F+1 (scan must wrap the whole device to reach F) -> det ~ one full scan;  G = F-1 -> det ~ one frame.
connect
source [file join [file dirname [file normalize [info script]]] sem_lib.tcl]
board_up
proc one {tag F W b G} {
  sem_idle; sem_clear
  set ok [sem_inject $F $W $b]
  if {$G ne ""} { incr ok [sem_inject $G 10 3]; incr ok [sem_inject $G 10 3] }
  sem_observe
  set t0 [clock milliseconds]
  while {[clock milliseconds] - $t0 < 3000} { set c [rd 0x28]; if {($c & 0xFFFF) > 0 && !(([semst] >> 3) & 1)} break; after 2 }
  after 300
  set tc [rd 0x14]; set tr [rd 0x1C]; set tf [rd 0x20]; set c [rd 0x28]; set m [mon_drain]
  puts [format "SCAN %-8s F=0x%06X G=%s inj_ok=%d ncorr=%d nunc=%d det_us=%s corr_us=%s claims={%s}" $tag $F $G $ok \
    [expr {$c & 0xFFFF}] [expr {($c>>16)&0xFFFF}] [expr {$tr ? [d32 $tr $tc]/100.0 : "-"}] [expr {$tf ? [d32 $tf $tc]/100.0 : "-"}] [mon_claims $m]]
}
foreach {F W b} {0x401191 84 20  0x40150D 98 5  0x001410 74 7} {
  set F [expr {$F}]
  one self $F $W $b ""
  one behind $F $W $b [format 0x%06X [expr {$F + 1}]]
  one ahead $F $W $b [format 0x%06X [expr {$F - 1}]]
}
puts "SCAN done status=[ststr] hb=[hb_alive 100]"
