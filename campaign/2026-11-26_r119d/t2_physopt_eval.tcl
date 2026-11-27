# t2_physopt_eval.tcl <dcp> <out.txt> - EVALUATION ONLY (Stage 2): post-route phys_opt AggressiveExplore on a copy
# of the routed checkpoint, report WNS before / after. Writes no bitstream and no checkpoint into builds/.
lassign $argv dcp out
open_checkpoint $dcp
set w0 [get_property SLACK [get_timing_paths -setup -max_paths 1]]
phys_opt_design -directive AggressiveExplore
set w1 [get_property SLACK [get_timing_paths -setup -max_paths 1]]
set fh [open $out w]
puts $fh "post-route phys_opt_design -directive AggressiveExplore on $dcp: WNS before [format %+.3f $w0] ns, after [format %+.3f $w1] ns"
foreach p [get_timing_paths -setup -max_paths 3 -nworst 1] {
  puts $fh [format "  after: slack %+.3f %s -> %s" [get_property SLACK $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]] }
close $fh
