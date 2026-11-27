# edge_probe.tcl <file with {far word mask} ...> - how many correction cycles does one single-bit upset cost?
# Found 2026-11-23 on night_s4g64: frame 0x401B84 (bottom column 55, minor 4) needs
# ecdone+61 / raw+183 for ONE flipped bit where other frames need ecdone+1 / raw+3, three
# times out of three, and ends bit-exact (JTAG readback). This probe maps where that happens.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header edge_probe {*}$argv
board_up
after 2500
puts "EDGE,far,half,col,minor,word,mask,verdict,raw_d,ecdone_d,hw_cor_us,jtag_first_ms_ub,rehits,clean"
set fh [open [lindex $argv 0]]; set VECS [read $fh]; close $fh
foreach v $VECS { lassign $v F W K
  set d [vl_single [expr {$F}] $W [expr {$K}] -settle 800]
  puts [format "EDGE,%s,%d,%d,%d,%s,%s,%s,%s,%s,%s,%s,%s,%s" $F [expr {($F>>22)&1}] [expr {($F>>7)&0x3FF}] [expr {$F&0x7F}] $W $K [dict get $d verdict] [dict get $d raw_d] [dict get $d ecdone_d] [dict get $d hw_cor_us] [dict get $d jtag_first_ms_ub] [dict get $d rehits] [dict get $d clean]]
  vl_recover_if $d }
puts "final: [recword] [livestr [live]]"
