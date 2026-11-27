# rb_post.tcl [keephold]  - after rb_jtag.tcl: did the JTAG readback disturb anything?
# Attaches WITHOUT reprogramming. Checks the frozen state survived, thaws, and reports
# scan-alive / raw-error activity / recovery word. With "keephold" the thaw goes to 0x41.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
set c [vl_attach]
vl_header rb_post $argv
set f1 [frames_now]; after 200; set f2 [frames_now]
puts "POST frozen: ctrl=[format 0x%X $c] frames_static=[expr {$f1==$f2}] free=[free] devcfg=[format 0x%08X [mrd -force -value 0xF8007000]] axi=[axi_sane]"
set base [expr {[llength $argv] && [lindex $argv 0] eq "keephold" ? 0x41 : 0x1}]
drain; thaw $base; after 300
set r1 [raw_now]; after 300; set r2 [raw_now]
puts "POST thawed(base=[format 0x%X $base]): scan=[scan_rate 40] raw_delta_300ms=[expr {$r2-$r1}] capf=[format 0x%X [expr {[capf]&7}]] capfar=[format 0x%06X [capfar]] axi=[axi_sane] [recword] [livestr [live]]"
