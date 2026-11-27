# r117_probe.tcl - idle counter rates right after programming (env HBIT). Diagnosis aid.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header r117_probe {*}$argv
board_up; after 2500
puts "axi={[axi_sane]} stat=[format 0x%08X [stat]] capf=[format 0x%08X [capf]] [guardstr] rec=[recword]"
puts "live: [livestr [live]]"
foreach k {1 2} {
  set t [us_now]; set f [frames_now]; set r [raw_now]; set d1 [dbgw 4]; set fl [filt_now]; set d3 [dbgw 6]; set e [ecdone_now]
  after 1000
  puts [format "1s: us+%d frames+%d raw(d0)+%d d1+%d filt(d2)+%d d3+%d ecdone(d4)+%d" [d32 [us_now] $t] [d32 [frames_now] $f] [d32 [raw_now] $r] [d32 [dbgw 4] $d1] [d32 [filt_now] $fl] [d32 [dbgw 6] $d3] [d32 [ecdone_now] $e]] }
# what does the capture path hold?
set caps {}
for {set i 0} {$i < 12} {incr i} { set c [capf]; if {$c & 2} { lappend caps [format "%06X/syn%04X/f%X" [capfar] [expr {[mrd -force -value 0x43C0001C] & 0x1FFF}] [expr {$c & 7}]]; cc } else { lappend caps - }; after 20 }
puts "captures: $caps"
puts "live: [livestr [live]]   capf=[format 0x%08X [capf]] [guardstr] rec=[recword]"
