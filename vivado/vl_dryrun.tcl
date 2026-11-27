# vl_dryrun.tcl <script.tcl> [args...]   - run a campaign script end to end WITHOUT a board.
#   tclsh vl_dryrun.tcl campaign_v3.tcl 20 dry 1 campaign_vectors_strat_s4g64.tcl 1 0
# The script's `connect`, `mrd`, `mwr`, `after`, `clock` go to the model in vl_mock.tcl; time is
# virtual, so a 6 s watch costs nothing. It proves the script parses, runs and prints its
# rows and summary; verdicts are the MODEL's (a perfect scrubber unless env VL_MOCK_KNOB is
# set, e.g. VL_MOCK_KNOB="nocorrect 1" or "die_at 20000"), not silicon results.
set here [file dirname [file normalize [info script]]]
source $here/vl_mock.tcl
mreset
if {[info exists ::env(VL_MOCK_KNOB)]} { foreach {k v} $::env(VL_MOCK_KNOB) { set M($k) $v } }
rename mreset mreset_model
set script [lindex $argv 0]; set argv [lrange $argv 1 end]; set argc [llength $argv]
puts "### DRY RUN of $script against vl_mock.tcl (no board) - verdicts below are the model's"
source [file join $here $script]
puts "### DRY RUN of $script completed"
