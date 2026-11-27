# r117b_live.tcl far word mask [samples]     env HBIT          (Rev. 1.17b diagnosis aid)
# One PLAIN flip, then the live core word and CAPFLAGS sampled as fast as JTAG allows: a histogram
# of the distinct live words (handler busy, algorithm / calculator request+grant, scan state, skip,
# alg_dbg handshake counters) and the first 40 changes. Ends by removing the flip with the same XOR
# under HOLD and reprogramming if the device is not clean.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header r117b_live {*}$argv
lassign $argv F W M N; if {$N eq ""} { set N 400 }
board_up; after 2500
puts "pre: axi={[axi_sane]} scan=[scan_rate 40] raw_static=[raw_static 100] [recword] [guardstr] live: [livestr [live]]"
drain; set r0 [raw_now]; set e0 [ecdone_now]; set f0 [filt_now]
inject 0x1 $F $W $M
set t0 [clock milliseconds]; array unset H; set prev ""; set nch 0
for {set i 0} {$i < $N} {incr i} {
  set l [live]; set k [format "%s" [livestr $l]]
  if {![info exists H($k)]} { set H($k) 0 }; incr H($k)
  if {$k ne $prev && $nch < 40} { puts [format "t=%5d ms %s" [expr {[clock milliseconds] - $t0}] $k]; incr nch; set prev $k } }
puts "window [expr {[clock milliseconds] - $t0}] ms: raw+[d32 [raw_now] $r0] filt+[d32 [filt_now] $f0] ecdone+[d32 [ecdone_now] $e0] [guardstr] [recword]"
foreach k [lsort [array names H]] { puts [format "HIST %4d  %s" $H($k) $k] }
set caps {}; for {set i 0} {$i < 8} {incr i} { set c [capf]; if {$c & 2} { lappend caps [format "%06X/syn%04X" [capfar] [expr {[mrd -force -value 0x43C0001C] & 0x1FFF}]]; cc }; after 10 }
puts "captures: $caps"
ctrl 0x41; after 50; inject 0x41 $F $W $M; after 100; drain; set cl [raw_static 150]; ctrl 0x1; after 300
puts "restored under HOLD: clean=$cl ; after release: raw_static=[raw_static 150] scan=[scan_rate 40] live: [livestr [live]]"
