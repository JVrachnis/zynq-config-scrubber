# soak.tcl [minutes] [vecfile] [seed]
# Endurance run on the verdict layer (2026-11-23). Differences from the September "soak":
#   * every injection is a full vl_single trial (planted / detected / corrected /
#     scanning / void) - the old loop checked detection only
#   * the vector ORDER is reshuffled every pass from a logged seed (the old run replayed
#     the same 150 vectors 102 times in the same order)
#   * no periodic reprogram: the board is reprogrammed ONLY after a FAIL / VOID / dead
#     scan, each one logged; the summary prints the longest stretch without a reprogram
#     (September: never more than 7.2 min)
#   * NOTLANDED / REFUSED rows are counted as such, not as "misses"
# This is an injection-endurance exercise under JTAG control, not a beam soak.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
set MIN  [expr {[llength $argv] > 0 ? [lindex $argv 0] : 120}]
set VECF [expr {[llength $argv] > 1 ? [lindex $argv 1] : "/home/jvra/Unipi/fpgaMaster/vivado/campaign_vectors_reachable.tcl"}]
set seed [expr {[llength $argv] > 2 ? [lindex $argv 2] : 20261123}]
vl_header soak {*}$argv
vl_load_vectors $VECF
board_up
after 2000
proc shuffled {L} { global seed; set S {}
  foreach x $L { set seed [expr {($seed * 1103515245 + 12345) & 0x7FFFFFFF}]; lappend S [list $seed $x] }
  set o {}; foreach p [lsort -integer -index 0 $S] { lappend o [lindex $p 1] }; return $o }
set t0 [clock milliseconds]; set tlast $t0; set longest 0; set n 0; set pass 0; array set T {}
vl_csv_header
puts "SOAK,minute,pass,rows,since_reprog_s,tally"
while {[clock milliseconds] - $t0 < $MIN * 60000} {
  incr pass
  foreach v [shuffled $VEC] {
    if {[clock milliseconds] - $t0 >= $MIN * 60000} break
    set d [vl_run_vector $v -window 1500 -settle 100 -rehit 300]; incr n
    vl_tally T $d
    if {![dict get $d expect_ok] || [dict get $d reprog]} { vl_row $n $d }
    if {[vl_recover_if $d]} { set s [expr {[clock milliseconds] - $tlast}]; if {$s > $longest} { set longest $s }; set tlast [clock milliseconds] }
    if {$n % 40 == 0} { puts [format "SOAK,%d,%d,%d,%d,%s" [expr {([clock milliseconds] - $t0) / 60000}] $pass $n [expr {([clock milliseconds] - $tlast) / 1000}] [join [lmap k [lsort [array names T]] { format "%s=%d" $k $T($k) }] " "]] }
  }
}
set s [expr {[clock milliseconds] - $tlast}]; if {$s > $longest} { set longest $s }
vl_summary "SOAK $MIN min, $pass passes" T
puts [format "longest stretch without a reprogram: %.1f min; final: %s %s" [expr {$longest / 60000.0}] [recword] [livestr [live]]]
