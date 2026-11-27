# t2_paths.tcl <dcp> <out.txt> - worst 10 setup paths of a routed checkpoint (Stage 2)
lassign $argv dcp out
open_checkpoint $dcp
set fh [open $out w]
puts $fh "# worst 10 setup paths of $dcp"
foreach p [get_timing_paths -setup -max_paths 10 -nworst 1 -sort_by slack] {
  puts $fh [format "slack %+.3f  lvls %2d  req %.3f  data %.3f  skew %+.3f  %s -> %s  (%s)" [get_property SLACK $p] \
    [get_property LOGIC_LEVELS $p] [get_property REQUIREMENT $p] [get_property DATAPATH_DELAY $p] [get_property SKEW $p] \
    [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p] [get_property GROUP $p]] }
close $fh
report_timing -setup -max_paths 3 -nworst 1 -sort_by slack -file [file rootname $out]_detail.rpt
