# sem_f1a.tcl  (xsdb; env HBIT) - F1a smoke test: program, ID, STATUS, idle/observe round trip, heartbeat, monitor text
connect
source [file join [file dirname [file normalize [info script]]] sem_lib.tcl]
board_up
puts [format "ID=0x%08X CYC_NOW=%u STATUS=0x%08X (%s) hb_edges=%d" [rd 0x3C] [rd 0x10] [rd 0x0C] [ststr] [hb_edges]]
after 500
puts [format "after 500ms: CYC_NOW=%u STATUS=0x%08X (%s) hb_alive=%d" [rd 0x10] [rd 0x0C] [ststr] [hb_alive 100]]
set m [mon_drain]; puts "MON_INIT=[esc $m]"
puts "idle=[sem_idle] status=[ststr] hb_alive=[hb_alive 100]"
set m [mon_drain]; puts "MON_IDLE=[esc $m]"
puts "observe=[sem_observe] status=[ststr] hb_alive=[hb_alive 100]"
set m [mon_drain]; puts "MON_OBS=[esc $m]"
# monitor-interface status command 'S' while observing is not accepted in observation (PG036: only in idle) -> go idle, send S
sem_idle; mon_drain
foreach ch {S \r} { wr 0x30 [scan $ch %c] }; after 300
puts "MON_S=[esc [mon_drain]]"
sem_observe; after 200; puts "final status=[ststr] hb=[hb_alive 100] MON=[esc [mon_drain]]"
