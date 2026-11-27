# candiag2.tcl FAR WORD BIT MS   env HBIT - fresh board, fabric canary ON; pages 1 and 2 sampled alternately as fast as
# JTAG allows (window flags det / foreign / timed_out are live in page 1, the plant->clean latency in page 2 counts
# until the bit is seen clean): when, inside a window, does the "foreign" event come - before or after "seen clean"?
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
vl_header candiag2 {*}$argv
lassign $argv CF CW CB MS
board_up; after 2500
puts "TARGET [canary target $CF $CW $CB]"
canary on
set b [expr {$::CTRLBASE & ~0x33700}]
set s1 [expr {$b | 0x20000 | (1 << 8)}]; set s2 [expr {$b | 0x20000 | (2 << 8)}]
set t0 [clock microseconds]; set last ""; set n 0
while {[set t [expr {([clock microseconds] - $t0) / 1000}]] < $MS} {
  mwr -force 0x43C0000C $s1; set p1 [mrd -force -value 0x43C0001C]
  mwr -force 0x43C0000C $s2; set p2 [mrd -force -value 0x43C0001C]
  incr n
  set k [format "det=%d foreign=%d tmo=%d restored=%d lat=%d qsw=%d fdirty=%d" [expr {($p1>>27)&1}] [expr {($p1>>28)&1}] \
    [expr {($p1>>29)&1}] [expr {($p1>>30)&1}] [expr {($p2>>13)&0x1FFFF}] [expr {($p2>>30)&1}] [expr {($p2>>31)&1}]]
  if {$k ne $last} { set last $k; puts [format "C2 t_us=%8d n=%5d %s" [expr {[clock microseconds] - $t0}] $n $k] }
}
mwr -force 0x43C0000C $::CTRLBASE
puts "OFF rest=[canary off] [canary_status]"
puts "C2RES samples=$n [wdinfo]"
