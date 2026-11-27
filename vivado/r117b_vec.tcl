# r117b_vec.tcl <far,word,mask[,cap]>...   (env HBIT = bitstream; VEC_REP = repeats per vector, default 1)
# Rev. 1.17b ground-truth / last-column probe: each vector through vl_single -rb 1 (PLAIN planting,
# injector readback before/after), one VL row per trial; the board is reprogrammed after a
# non-clean trial (vl_recover_if). Ends with a per-vector tally and the guard counters.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header r117b_vec {*}$argv
board_up; after 2500
puts "pre: axi={[axi_sane]} scan=[scan_rate 40] raw_static=[raw_static 100] [recword] [guardstr] live: [livestr [live]]"
set rep [expr {[info exists ::env(VEC_REP)] ? $::env(VEC_REP) : 1}]
vl_csv_header
set i 0
foreach v $argv { lassign [split $v ,] F W M CAP    ;# CAP: capture FAR expected (row end: not far+2), optional
  set extra {}; if {$CAP ne ""} { set extra [list -cap $CAP] }
  set np 0; set nt 0; set nl 0; set verd {}
  for {set k 0} {$k < $rep} {incr k} { incr i
    set d [vl_single [expr {$F}] $W [expr {$M}] -rb 1 {*}$extra]; vl_row $i $d
    set vd [dict get $d verdict]; lappend verd $vd; incr nt
    if {$vd eq "PASS"} { incr np }; if {[dict get $d planted] eq "yes"} { incr nl }
    vl_recover_if $d }
  puts [format "TALLY %s w%s m%s : PASS %d / landed %d / trials %d  {%s}" $F $W $M $np $nl $nt $verd] }
puts "post: axi={[axi_sane]} scan=[scan_rate 40] raw_static=[raw_static 100] [recword] [guardstr] live: [livestr [live]]"
