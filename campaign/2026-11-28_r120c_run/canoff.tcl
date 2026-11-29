# canoff.tcl   env HBIT - attach (no reprogram), switch the fabric canary OFF, wait until its bit is out (r120c run)
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
vl_header canoff
puts "attach: CTRL found [format 0x%X [vl_attach]]"
set ::CANARY_ON 1; set ::CANARY_KEEP [expr {($::CTRLBASE >> 15) & 1}]
puts "before: [canary_brief] sf_src=[sf_source] [wdinfo]"
puts "off: rest=[canary off]"
set ::CANARY_ON 1; puts "after: [canary_brief]"; set ::CANARY_ON 0
puts "CANOFF done CTRL=[format 0x%X [mrd -force -value 0x43C0000C]]"
