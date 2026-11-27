# campaign_v3.tcl [N] [tag] [START] [vecfile] [rb 0|1] [timed 0|1]
# Single-vector acceptance campaign on the lib.tcl VERDICT LAYER (2026-11-23).
# Supersedes the September v3 verdict (kept in git history); what changed:
#   * every row: planted / detected / corrected / scanning / void / reprog (lib.tcl)
#   * "corrected" needs the scan alive and the raw ECC counter quiet at the end;
#     re-captures are counted after the first capture is acked (zero allowed)
#   * VOID (stale AXI, JTAG recovery, dirty baseline), REFUSED (guard) and NOTLANDED
#     (masked / unimplemented position) are classes of their own - never PASS or FAIL
#   * vector lists from gen_vectors.py carry sham / ctrl / neg_refuse / neg_masked
#     rows; each kind has an expected verdict and the summary says whether the
#     negative controls came out negative
#   * after a FAIL / VOID / unclean / dead-scan row the board is reprogrammed and
#     the NEXT row carries reprog=1 (no silent reprogramming, no hidden vectors)
#   * latency: jtag_first_ms_ub is a host poll figure (upper bound, 4-6 ms floor);
#     hw_det_us includes the host's ~33 ms hold of the ICAP request; with timed=1
#     hw_scan_us = request-release -> capture in hardware us (Rev >= 1.15 guard)
# Default vector file: campaign_vectors_reachable.tcl (September list, legacy format).
# PASS rate must be quoted per list (name + checksum are in the log header).
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
set N     [expr {[llength $argv] > 0 ? [lindex $argv 0] : 150}]
set TAG   [expr {[llength $argv] > 1 ? [lindex $argv 1] : "v3"}]
set START [expr {[llength $argv] > 2 ? [lindex $argv 2] : 1}]
set VECF  [expr {[llength $argv] > 3 ? [lindex $argv 3] : "/home/jvra/Unipi/fpgaMaster/vivado/campaign_vectors_reachable.tcl"}]
set RB    [expr {[llength $argv] > 4 ? [lindex $argv 4] : 1}]
set TIMED [expr {[llength $argv] > 5 ? [lindex $argv 5] : 0}]
vl_header campaign_v3 {*}$argv
vl_load_vectors $VECF
board_up
after 2000
puts "# canary (2026-11-26; '-' = no fabric canary wanted): canary_hw=$::VL(canary_hw) start [canary_brief]"
vl_csv_header
set i 0; set n 0; array set T {}; array set K {}; set bad {}
foreach v $VEC {
  incr i; if {$i < $START} continue; if {$i > $N} break
  set d [vl_run_vector $v -rb $RB -timed $TIMED]
  vl_row $i $d; vl_tally T $d; incr n
  set k "[dict get $d kind]:[dict get $d verdict]"; if {![info exists K($k)]} { set K($k) 0 }; incr K($k)
  if {![dict get $d expect_ok]} { lappend bad "row $i [lrange $v 0 3] -> [dict get $d verdict] (expected [vl_expected [dict get $d kind]]) planted=[dict get $d planted] det=[dict get $d detected] corr=[dict get $d corrected] scan=[dict get $d scanning] void=[dict get $d void] rehits=[dict get $d rehits] clean=[dict get $d clean] exact=[dict get $d exact] ess=[dict get $d ess]" }
  if {$TIMED && [dict get $d arm] eq "inj" && [dict get $d rej] == 0 && [info exists ::VL(timed_rej)] && $::VL(timed_rej) != 1} {
    puts "# ABORT: timed injection needs the Rev 1.15 guard (refused re-Start read $::VL(timed_rej), not 1)"; break }
  vl_recover_if $d
}
puts ""
vl_summary $TAG T
set pk {}; foreach k [lsort [array names K]] { lappend pk "$k=$K($k)" }
puts "per kind: [join $pk {  }]"
foreach kind {sham ctrl neg_refuse neg_masked} { set tot 0; set ok 0
  foreach k [array names K "$kind:*"] { incr tot $K($k); if {$k eq "$kind:[vl_expected $kind]"} { incr ok $K($k) } }
  if {$tot} { puts [format "control arm %-10s : %d/%d as expected (%s)" $kind $ok $tot [vl_expected $kind]] } }
puts "rows not as expected: [llength $bad] of $n"
foreach b $bad { puts "  $b" }
puts "final: [recword] [livestr [live]]"
puts "canary end: [canary_brief] sf_src=[sf_source] raw_snap_retries=$::VL(raw_retries)"
