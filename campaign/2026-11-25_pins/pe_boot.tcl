# pe_boot.tcl NREP        env HBIT (r118e_test)                                                    (2026-11-25, 4e)
# Where does the ONE watchdog fire seen on many freshly programmed boards come from (live b2:0 = 1 before any
# injection in pe_hold HPRE and in about half of the 4d trials)? board_up step by step, live b2:0 / frame counter /
# CAPFLAGS sweeps read after each step and then every 250 ms for 8 s. Lines BOOT <rep> <step> t=<ms> fires=<n> ...
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
vl_header pe_boot {*}$argv
proc st {r tag t0} { set l 0; set c 0; set f -1
  catch { set l [live]; set c [capf]; set f [frames_now] }
  puts [format "BOOT %d %-10s t=%6d fires=%d unrec=%d sweeps=%d frames=%d ctrl=0x%X" $r $tag [expr {[clock milliseconds] - $t0}] \
    [expr {$l & 7}] [wdunrec $c] [sweeps $c] $f [mrd -force -value 0x43C0000C]] }
for {set r 1} {$r <= [lindex $argv 0]} {incr r} {
  select_arm; set t0 [clock milliseconds]
  fpga $BIT;                                     set tf [expr {[clock milliseconds] - $t0}]
  ps7_init; ps7_post_config;                     set tp [expr {[clock milliseconds] - $t0}]
  ::_mwr -force 0xF8007000 0x4600E07F; set ::CTRLBASE 0x0
  st $r ps7_done $t0
  ::_mwr -force 0x43C0000C 0x1; set ::CTRLBASE 0x1; after 4; st $r enable $t0
  ::_mwr -force 0x43C0000C 0x7; after 60; ::_mwr -force 0x43C0000C 0x1; st $r pulse07 $t0
  for {set i 0} {$i < 32} {incr i} { after 250; st $r idle $t0 }
  puts "BOOTRES $r fpga_ms=$tf ps7_ms=$tp [wdinfo] load=[lindex [exec cat /proc/loadavg] 0]"
}
puts "BOOT_DONE"
