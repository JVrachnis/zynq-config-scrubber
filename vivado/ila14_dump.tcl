# list every MARK_DEBUG net (and a few name-matched ones) of the current synth_1 netlist
# usage: vivado -mode batch -source ila14_dump.tcl -tclargs <xpr> <outfile>
open_project [lindex $argv 0]
open_run synth_1 -name netlist_1
set fh [open [lindex $argv 1] w]
foreach n [lsort -dictionary [get_nets -hier -quiet -filter {MARK_DEBUG == 1 || MARK_DEBUG == true}]] {
  puts $fh "MD [get_property TYPE $n] $n" }
foreach pat {*syndr_handler/*current_state* *injector/us_timer* *scrubber/fail_cnt* *scrubber/ep_had_write* *syndr_handler/sm_last_a* *syndr_handler/sg_first_a* *syndr_handler/error_timeout_counter* *syndr_handler/pass_accepted* *scrubber/parity_calc_done *scrubber/fecc_syndromevalid *scrubber/core_live* *edc*/*current_state* *scrubber/alg_dbg*} {
  foreach n [lsort -dictionary [get_nets -hier -quiet -filter "NAME =~ \"$pat\""]] { puts $fh "PAT [get_property TYPE $n] $n" } }
close $fh
