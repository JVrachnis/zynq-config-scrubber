# r120b_build.tcl - r120_build.tcl for Rev. 1.20b (identical; optional env R120B_PLACE_DIRECTIVE): maxThreads 2, launch_runs -jobs 2 (shared host). Otherwise identical.
# plus (env R117_UPDATE_MREF=1) update_module_reference for the new wrapper ports
# (SELF_FAULT; the generics list is unchanged) before the runs are launched.
set_param general.maxThreads 2
set root [file dirname [file dirname [file normalize [info script]]]]
open_project $root/vivado/scrubber2025/scrubber2025.xpr
# Rev. 1.19: the canary module (instantiated by the AXI slave); idempotent
set canf [file normalize $root/rtl/modules/canary/scrubber_canary.vhd]
if {[llength [get_files -quiet $canf]] == 0} { add_files -fileset sources_1 $canf; puts "R119: added $canf" }
update_compile_order -fileset sources_1
if {[info exists ::env(R117_UPDATE_MREF)] && $::env(R117_UPDATE_MREF) eq "1"} {
  open_bd_design [get_files scrubber_injection.bd]
  update_module_reference scrubber_injection_scrubber_wrapper_0_0
  puts "MREF pins: [lsort [get_bd_pins scrubber_wrapper_0/*]]"
  validate_bd_design
  save_bd_design
  # Rev. 1.19: re-apply the supervisor pins (r118e) after every module-reference update
  set ::R118E_IN_SESSION 1
  source $root/vivado/r118e_bd_pins.tcl
  close_bd_design [current_bd_design]
}
generate_target all [get_files scrubber_injection.bd]
# a fresh checkout (or a module-reference update) has no out-of-context runs yet
if {[llength [get_runs -quiet scrubber_injection_scrubber_wrapper_0_0_synth_1]] == 0} {
  create_ip_run [get_files scrubber_injection.bd]
}
puts "RUNS: [get_runs]"
# no SRLs in the scrubber core (SRL contents are dynamic config-frame bits)
set_property -name {STEPS.SYNTH_DESIGN.ARGS.MORE OPTIONS} -value {-shreg_min_size 999} -objects [get_runs scrubber_injection_scrubber_wrapper_0_0_synth_1]
# Rev. 1.20: the child runs do not inherit the parameter - a tcl.pre hook on every step
set hf [file normalize [file join [pwd] r120_threads.tcl]]
set fh [open $hf w]; puts $fh "set_param general.maxThreads 2"; close $fh
foreach r [list scrubber_injection_scrubber_wrapper_0_0_synth_1 synth_1] {
  set_property STEPS.SYNTH_DESIGN.TCL.PRE $hf [get_runs $r]
}
foreach s {OPT_DESIGN PLACE_DESIGN PHYS_OPT_DESIGN ROUTE_DESIGN WRITE_BITSTREAM} {
  set_property STEPS.$s.TCL.PRE $hf [get_runs impl_1]
}
# Rev. 1.20c: golden parity bank guard (gpm_guard.tcl, BANK.md) as the TCL.POST of the
# wrapper's out-of-context synthesis: the run fails if the golden_par_mem RAMB18 count differs
# from S x halves x banks computed from the elaborated generics. Its result line goes to
# <run dir>/gpm_guard.log (r120c_build.sh copies it to the log dir and the archive).
set gpmg [file normalize $root/vivado/gpm_guard.tcl]
set_property STEPS.SYNTH_DESIGN.TCL.POST $gpmg [get_runs scrubber_injection_scrubber_wrapper_0_0_synth_1]
file delete -force [file join [get_property DIRECTORY [get_runs scrubber_injection_scrubber_wrapper_0_0_synth_1]] gpm_guard.log]
puts "R120C: gpm guard $gpmg"
# Rev. 1.20b: optional placer directive (thesis-extras/prod-timing: ExtraTimingOpt) when prod WNS < +0.2 ns
if {[info exists ::env(R120B_PLACE_DIRECTIVE)] && $::env(R120B_PLACE_DIRECTIVE) ne ""} {
  set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE $::env(R120B_PLACE_DIRECTIVE) [get_runs impl_1]
  puts "R120B: place directive $::env(R120B_PLACE_DIRECTIVE)"
}
reset_run scrubber_injection_scrubber_wrapper_0_0_synth_1
reset_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 2
wait_on_run impl_1
puts "IMPL: [get_property STATUS [get_runs impl_1]]"
