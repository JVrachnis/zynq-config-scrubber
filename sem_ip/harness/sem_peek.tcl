# sem_peek.tcl (xsdb; env HBIT) - attach, print status/monitor; optional arg: idle|observe|S (send monitor status cmd in idle)
connect
source [file join [file dirname [file normalize [info script]]] sem_lib.tcl]
sem_attach
puts [format "STATUS=0x%08X (%s) hb_alive=%d N=0x%08X MON=%s" [rd 0x0C] [ststr] [hb_alive 100] [rd 0x28] [esc [mon_drain]]]
foreach a $argv {
  switch -- $a {
    idle { puts "idle=[sem_idle]" }
    observe { puts "observe=[sem_observe]" }
    S { foreach ch {S \r} { wr 0x30 [scan $ch %c] } }
    wait { after 2000 }
  }
  after 300
  puts [format "after %s: STATUS=0x%08X (%s) hb_alive=%d N=0x%08X MON=%s" $a [rd 0x0C] [ststr] [hb_alive 100] [rd 0x28] [esc [mon_drain]]]
}
