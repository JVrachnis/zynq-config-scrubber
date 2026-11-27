# insert_ila15.tcl - Rev. 1.17b row-end ILA (2026-11-24): what the syndrome handler sees at the end
# of a bounded pass over bottom column 55 (FAR / pulse / flags / attribution / flush / fifo).
#   vivado -mode batch -source insert_ila15.tcl -tclargs <xpr>
# Synthesises the CURRENT tree (test configuration), inserts one ILA (every clock, depth 8192) and
# implements. Probes are looked up by pattern; a missing one is reported (MISS) and left out.
open_project [lindex $argv 0]
update_compile_order -fileset sources_1
generate_target all [get_files scrubber_injection.bd]
set_property -name {STEPS.SYNTH_DESIGN.ARGS.MORE OPTIONS} -value {-shreg_min_size 999} -objects [get_runs scrubber_injection_scrubber_wrapper_0_0_synth_1]
reset_run scrubber_injection_scrubber_wrapper_0_0_synth_1
reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1
puts "SYNTH: [get_property STATUS [get_runs synth_1]]"
open_run synth_1 -name netlist_1
set P scrubber_injection_i/scrubber_wrapper_0/inst
set S $P/scrubber; set H $S/syndr_handler
set probe_idx 0; set total_bits 0
proc addp {label nets} {
  global probe_idx total_bits
  set objs {}
  foreach nm $nets {
    set n [get_nets -quiet $nm]
    if {[llength $n] != 1} { set n [get_nets -quiet -hier -filter "NAME =~ \"*[string range $nm [string last / $nm] end]\" && NAME =~ \"*scrubber_wrapper_0*\""] 
      if {[llength $n] > 1} { set n [lindex [lsort -command {apply {{a b} {expr {[string length $a] - [string length $b]}}}} $n] 0] } }
    if {[llength $n] != 1} { puts "MISS: $label net $nm"; return }
    if {[get_property TYPE $n] ne "SIGNAL"} { puts "CONST: $label net $nm"; return }
    lappend objs $n }
  if {$probe_idx == 0} { set port [get_debug_ports u_ila_0/probe0]
  } else { create_debug_port u_ila_0 probe; set port [get_debug_ports u_ila_0/probe$probe_idx] }
  set_property PROBE_TYPE DATA_AND_TRIGGER $port
  set_property port_width [llength $objs] $port
  connect_debug_port $port $objs
  puts "PROBE$probe_idx: $label width=[llength $objs] first=[lindex $objs 0]"
  incr probe_idx; incr total_bits [llength $objs] }
proc bus {base hi lo} { set l {}; for {set i $lo} {$i <= $hi} {incr i} { lappend l "$base\[$i\]" }; return $l }
create_debug_core u_ila_0 ila
set_property C_DATA_DEPTH 8192         [get_debug_cores u_ila_0]
set_property C_TRIGIN_EN false         [get_debug_cores u_ila_0]
set_property C_TRIGOUT_EN false        [get_debug_cores u_ila_0]
set_property C_ADV_TRIGGER false       [get_debug_cores u_ila_0]
set_property C_INPUT_PIPE_STAGES 1     [get_debug_cores u_ila_0]
set_property C_EN_STRG_QUAL false      [get_debug_cores u_ila_0]
set_property ALL_PROBE_SAME_MU true    [get_debug_cores u_ila_0]
set_property ALL_PROBE_SAME_MU_CNT 1   [get_debug_cores u_ila_0]
set clknet [lindex [get_nets -hier -filter {NAME =~ "*FCLK_CLK0" && NAME !~ "*u_ila*" && NAME !~ "*dbg_hub*"}] 0]
set_property port_width 1 [get_debug_ports u_ila_0/clk]
connect_debug_port u_ila_0/clk [get_nets $clknet]
addp mem_write            $H/mem_write
addp fecc_syndromevalid   $P/fecc_syndromevalid
addp fecc_eccerror_raw    $P/fecc_eccerror
addp fecc_far             [bus $P/fecc_far 25 0]
addp fecc_eccerror_filt   $S/fecc_eccerror_filt
addp masked_hit           $S/masked_hit
addp attr_minor           [bus $S/attr_r 6 0]
addp attr_col             [bus $S/attr_r 16 7]
addp attr_half            "$S/attr_r\[22\]"
foreach s {sh_busy parity_calc_done start_error_correction error_correction_done skip_active icap_busy scan_wrap} { addp $s $S/$s }
foreach s {fifo_write_mem fifo_read_mem fifo_empty fifo_progempty start_parity_calc pass_accepted error_in_group} { addp $s $H/$s }
addp syndromes_in_group   [bus $H/syndromes_in_group 5 0]
addp err_timeout          [bus $H/error_timeout_counter 6 0]
set st [lsort -dictionary [get_nets -quiet -hier -filter "NAME =~ \"*syndr_handler/*current_state*\" && NAME !~ \"*_i_*\""]]
if {[llength $st]} { addp sh_state $st } else { puts "MISS: sh_state" }
addp pcalc_state          [bus $S/pcalc_dbg 2 0]
addp pcalc_req            "$S/pcalc_dbg\[7\]"
puts "TOTAL: $probe_idx probes, $total_bits bits"
save_constraints -force
reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "IMPL: [get_property STATUS [get_runs impl_1]]"
