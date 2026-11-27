# canstat.tcl [attach]   env HBIT   - fabric canary status of the board as found (Rev. 1.19c)
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
vl_header canstat {*}$argv
if {[lindex $argv 0] eq "attach"} { puts "attach: CTRL found [format 0x%X [vl_attach]]" } else { board_up; after 2500 }
puts "CANSTAT [canary_status]"
puts [format "CANPAGES p0=0x%08X p1=0x%08X p2=0x%08X p3=0x%08X capf=0x%08X live=0x%08X %s" \
  [canpage 0] [canpage 1] [canpage 2] [canpage 3] [capf] [live] [wdinfo]]
puts "CANSTAT_DONE"
