# candiag3.tcl FAR WORD BIT MS   env HBIT = bitstream/r119_diag.bit (DIAGNOSTIC build: canary page 3 = the first
# foreign event of the last window: [31] det seen before it [30] clean seen before it [29] sh_busy [28] valid
# [27:15] its FRAME_ECC syndrome [14:0] us since the plant; page 2 [29:13] = plant -> seen-clean us)
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
vl_header candiag3 {*}$argv
lassign $argv CF CW CB MS
set wo [expr {$CW <= 6 ? $CW + 25 : ($CW <= 37 ? $CW + 26 : $CW + 27)}]
puts [format "EXPECTED syndrome 0x%04X" [expr {0x1000 | ($wo << 5) | $CB}]]
board_up; after 2500
puts "TARGET [canary target $CF $CW $CB]"
canary on; set t0 [clock milliseconds]; set last ""
while {[clock milliseconds] - $t0 < $MS} {
  set p0 [canpage 0]; set p2 [canpage 2]; set p3 [canpage 3]
  if {"$p3/$p2" ne $last} { set last "$p3/$p2"
    puts [format "D3 t=%5d v=%s p3=0x%08X det_before=%d clean_before=%d sh_busy=%d valid=%d syn=0x%04X at_us=%d | clean_lat_us=%d" \
      [expr {[clock milliseconds] - $t0}] [lindex $::CANARY_VERDICT [expr {($p0>>12)&0xF}]] $p3 [expr {($p3>>31)&1}] [expr {($p3>>30)&1}] \
      [expr {($p3>>29)&1}] [expr {($p3>>28)&1}] [expr {($p3>>15)&0x1FFF}] [expr {$p3&0x7FFF}] [expr {($p2>>13)&0x1FFFF}]] }
  after 100 }
puts "OFF rest=[canary off] [canary_status]"
puts "D3RES [wdinfo]"
