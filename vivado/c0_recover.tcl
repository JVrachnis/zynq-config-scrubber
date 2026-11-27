# c0_recover.tcl [bit] — DAP-wedge recovery (rst -system) then program; leaves the scrubber running
connect
after 1000
catch {targets -set 1}
catch {rst -system}
after 4000
source [file join [file dirname [file normalize [info script]]] lib.tcl]
if {[llength $argv] > 0} { set BIT [lindex $argv 0] }
board_up
puts "programmed [file tail $BIT]; [recword] [livestr [live]]"
