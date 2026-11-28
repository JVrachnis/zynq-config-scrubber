# sem_idle.tcl <seconds> [program 0|1]  (xsdb; env HBIT) - F0 idle soak: SEM in Observation, nothing injected.
# N_CORR / N_UNC must stay 0, heartbeat alive, observation held; monitor text logged.
connect
source [file join [file dirname [file normalize [info script]]] sem_lib.tcl]
lassign $argv secs prog
if {$prog eq ""} { set prog 1 }
if {$prog} { board_up } else { sem_attach }
sem_clear; mon_drain
if {![obs]} { sem_observe }
set t0 [clock seconds]; set bad 0
while {[clock seconds] - $t0 < $secs} {
  after 10000
  set c [rd 0x28]; set s [semst]; set al [hb_alive 60]; set m [mon_drain]
  if {($c != 0) || !(($s >> 2) & 1) || !$al || $m ne ""} { incr bad }
  puts [format "IDLE t=%4ds ncorr=%d nunc=%d status=%s hb=%d mon=%s" [expr {[clock seconds]-$t0}] [expr {$c & 0xFFFF}] [expr {($c>>16)&0xFFFF}] [ststr $s] $al [esc $m]] }
puts "IDLE SUMMARY secs=$secs bad_samples=$bad final_ncorr=[expr {[rd 0x28] & 0xFFFF}] final_nunc=[expr {([rd 0x28]>>16) & 0xFFFF}]"
