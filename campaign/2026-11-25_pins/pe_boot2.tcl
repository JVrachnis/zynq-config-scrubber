# pe_boot2.tcl D1 D2 ...   env HBIT (r118e_test)                                                   (2026-11-25, 4e)
# The watchdog runs from the end of configuration (wrapper: enable => not scan_pause), the scan only after software
# writes CTRL b0 (icap_ready). Hold CTRL at 0 for D s after fpga + ps7_init (the host / PS software that is slow to
# start the scrubber), poll fires / unrec / SELF_FAULT pin every 250 ms, then enable (CTRL 0x1, as board_up), 4 s,
# canary, acknowledge (CTRL b14), canary again. Lines B2 <D> ...; B2RES per delay.
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header pe_boot2 {*}$argv
foreach D $argv {
  select_arm; fpga $BIT; set t0 [clock milliseconds]
  ps7_init; ps7_post_config; ::_mwr -force 0xF8007000 0x4600E07F; set ::CTRLBASE 0x0; pins_init
  set tps [expr {[clock milliseconds] - $t0}]; set last ""; set tf {}; set tun -1; set tpin -1
  while {[set t [expr {[clock milliseconds] - $t0}]] < $D * 1000 || $t < $tps + 300} {
    set l [live]; set c [capf]; set f [expr {$l & 7}]; set u [wdunrec $c]; set p [pins_sf]
    if {$u && $tun < 0} { set tun $t }; if {$p && $tpin < 0} { set tpin $t }
    if {"$f/$u/$p" ne $last} { set last "$f/$u/$p"; lappend tf "$t:$f/$u/$p"
      puts [format "B2 %s t=%6d fires=%d unrec=%d PIN_SF=%d frames=%d ctrl=0x%X" $D $t $f $u $p [frames_now] [mrd -force -value 0x43C0000C]] }
    after 250 }
  set ten [expr {[clock milliseconds] - $t0}]
  ::_mwr -force 0x43C0000C 0x1; set ::CTRLBASE 0x1; after 4; ::_mwr -force 0x43C0000C 0x7; after 60; ::_mwr -force 0x43C0000C 0x1
  after 4000
  set s1 "scan=[scan_rate 40] hb_alive=[pins_alive] PIN_SF=[pins_sf] canary=[canary_ok] [wdinfo]"
  sf_ack; after 200
  set s2 "PIN_SF=[pins_sf] canary=[canary_ok] [wdinfo]"
  puts "B2RES D=$D ps7_ms=$tps enable_at_ms=$ten changes={$tf} unrec_ms=$tun pin_ms=$tpin | after enable: $s1 | after ack: $s2 | load=[lindex [exec cat /proc/loadavg] 0]"
}
puts "B2_DONE"
