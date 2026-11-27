# candiag.tcl FAR WORD BIT MS   env HBIT - fresh board, fabric canary ON, raw canary pages every ~20 ms while they
# change (diagnosis of the FOREIGN verdicts seen at first light), then OFF
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
vl_header candiag {*}$argv
lassign $argv CF CW CB MS
board_up; after 2500
puts "TARGET [canary target $CF $CW $CB]"
set r0 [raw_now]; set cr0 [canary raw]
canary on; set t0 [clock milliseconds]; set last ""
while {[set t [expr {[clock milliseconds] - $t0}]] < $MS} {
  set p0 [canpage 0]; set p1 [canpage 1]; set p2 [canpage 2]; set p3 [canpage 3]
  set k [format "%08X %08X %08X %08X" $p0 $p1 $p2 $p3]
  if {$k ne $last} { set last $k
    puts [format "CD t=%5d p0=0x%08X p1=0x%08X p2=0x%08X p3=0x%08X | v=%s miss=%d run=%d planted=%d | det=%d foreign=%d tmo=%d restored=%d aborted=%d | lat=%d qsw=%d fdirty=%d | raw=%d nc=%d capf=0x%08X capfar=0x%06X" \
      $t $p0 $p1 $p2 $p3 [lindex $::CANARY_VERDICT [expr {($p0>>12)&0xF}]] [expr {($p0>>8)&0xF}] [expr {($p0>>7)&1}] [expr {($p0>>3)&1}] \
      [expr {($p1>>27)&1}] [expr {($p1>>28)&1}] [expr {($p1>>29)&1}] [expr {($p1>>30)&1}] [expr {($p1>>31)&1}] \
      [expr {($p2>>13)&0x1FFFF}] [expr {($p2>>30)&1}] [expr {($p2>>31)&1}] [expr {$p3&0xFFFF}] [expr {($p3>>24)&0xF}] [capf] [capfar]] }
  after 15 }
puts "OFF rest=[canary off] [canary_status]"
puts "CDRES raw_d=[d32 [raw_now] $r0] can_raw_d=[expr {([canary raw] - $cr0) & 0xFFFF}] [wdinfo]"
