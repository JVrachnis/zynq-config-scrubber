# r117_build.tcl - worktree-relative rebuild (Rev. 1.17). Same steps as rebuild_force.tcl,
# plus (env R117_UPDATE_MREF=1) update_module_reference for the new wrapper ports
# (SELF_FAULT; the generics list is unchanged) before the runs are launched.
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
reset_run scrubber_injection_scrubber_wrapper_0_0_synth_1
reset_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "IMPL: [get_property STATUS [get_runs impl_1]]"
