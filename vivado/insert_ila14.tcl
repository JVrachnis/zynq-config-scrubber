# insert_ila14.tcl — cern0 hunt ILA (2026-11-23). Successor of insert_ila13.tcl.
#   vivado -mode batch -source insert_ila14.tcl -tclargs <xpr> [bit_budget]
# Differences from ila13:
#  * the seven probes ila13 lost now carry mark_debug in the RTL and are looked
#    up by exact net name (ila13 searched */scrubber/<sig> and silently MISSed);
#    a MISS on a "must" probe aborts BEFORE implementation instead of building a
#    blind bitstream;
#  * storage qualification on (C_EN_STRG_QUAL, 2 comparators per probe) so the
#    capture can store EVENTS (handler/algorithm transitions) plus a periodic
#    tick from the injector's free-running microsecond timer, i.e. several whole
#    correction episodes with timestamps instead of 41 us of one;
#  * every event source is its own 1-bit probe (a transition comparator works
#    per probe);
#  * constant nets are refused (they cannot be probed).
open_project [lindex $argv 0]
set BUDGET [expr {[llength $argv] > 1 ? [lindex $argv 1] : 171}]
open_run synth_1 -name netlist_1

set P scrubber_injection_i/scrubber_wrapper_0/inst
set probe_idx 0; set total_bits 0; set missing {}
# kind: must | want ; nets: explicit list of net names (bus order = list order)
proc addp {kind label nets} {
  global probe_idx total_bits missing BUDGET
  set objs {}
  foreach nm $nets {
    set n [get_nets -quiet $nm]
    if {[llength $n] != 1} { puts "MISS($kind): $label  net $nm"; if {$kind eq "must"} { lappend missing $nm }; return }
    if {[get_property TYPE $n] ne "SIGNAL"} { puts "CONST: $label net $nm type [get_property TYPE $n] - not probed"; return }
    lappend objs $n
  }
  set w [llength $objs]
  if {$total_bits + $w > $BUDGET} { puts "SKIP(budget): $label ($w)"; if {$kind eq "must"} { lappend missing $label }; return }
  if {$probe_idx == 0} { set port [get_debug_ports u_ila_0/probe0]
  } else { create_debug_port u_ila_0 probe; set port [get_debug_ports u_ila_0/probe$probe_idx] }
  set_property PROBE_TYPE DATA_AND_TRIGGER $port
  set_property port_width $w $port
  connect_debug_port $port $objs
  puts "PROBE$probe_idx: $label  width=$w  ($kind)"
  incr probe_idx; incr total_bits $w
}
proc bus {base hi lo} { set l {}; for {set i $lo} {$i <= $hi} {incr i} { lappend l "$base\[$i\]" }; return $l }

create_debug_core u_ila_0 ila
set_property C_DATA_DEPTH 4096         [get_debug_cores u_ila_0]
set_property C_TRIGIN_EN false         [get_debug_cores u_ila_0]
set_property C_TRIGOUT_EN false        [get_debug_cores u_ila_0]
set_property C_ADV_TRIGGER false       [get_debug_cores u_ila_0]
set_property C_INPUT_PIPE_STAGES 1     [get_debug_cores u_ila_0]
set_property C_EN_STRG_QUAL true       [get_debug_cores u_ila_0]
set_property ALL_PROBE_SAME_MU true    [get_debug_cores u_ila_0]
set_property ALL_PROBE_SAME_MU_CNT 2   [get_debug_cores u_ila_0]
set clknet [lindex [get_nets -hier -filter {NAME =~ "*FCLK_CLK0" && NAME !~ "*u_ila*" && NAME !~ "*dbg_hub*"}] 0]
puts "CLOCK NET: $clknet"
set_property port_width 1 [get_debug_ports u_ila_0/clk]
connect_debug_port u_ila_0/clk [get_nets $clknet]

set S $P/scrubber; set H $S/syndr_handler; set A $S/algorithm/algorithm; set I $S/algorithm/icap_if
# --- the seven probes ila13 lost (FINDINGS 19.5) ------------------------------
addp must sh_busy                $S/sh_busy
addp must fifo_empty             $H/fifo_empty
addp must start_error_correction $S/start_error_correction
addp must error_correction_done  $S/error_correction_done
addp must alg_icap_req_i         $S/alg_icap_req_i
for {set i 0} {$i < 8} {incr i} { addp [expr {$i < 7 ? "must" : "want"}] alg_dbg$i "$S/alg_dbg\[$i\]" }
addp must skip_active            $S/skip_active
# --- time base: injector's free-running us timer (bit 6 = 64 us tick probe) ---
addp want ust_lo  [bus $P/injector/us_timer_reg 5 0]
addp want ust6    "$P/injector/us_timer_reg\[6\]"
addp want ust_hi  [bus $P/injector/us_timer_reg 17 7]
# --- handler events (1 bit each) ----------------------------------------------
foreach s {fifo_read_mem fifo_write_mem mem_write mem_read start_parity_calc pass_accepted fifo_progempty} { addp want $s $H/$s }
addp want ep_had_write           $S/ep_had_write
addp want fecc_eccerror_filt     $S/fecc_eccerror_filt
addp want fecc_syndromevalid     $S/fecc_syndromevalid
addp want parity_calc_done       $S/parity_calc_done
addp want err_corr_fifo_write    $A/err_corr_fifo_write
addp want err_corr_single_frame  $A/err_corr_single_frame
addp want correct_using_parity   $I/correct_using_parity
addp want icap_ctrl_start        $S/icap_ctrl/start
# --- variant "b" (3rd tclarg = b; built after the first capture, 2026-11-23): the test
# controls and the RAW Frame-ECC flag, to see what gated the first post-release pass.
# (The ila14 bitstreams of campaign/2026-11-23_ila were built WITHOUT these; ila14b with.)
if {[llength $argv] > 2 && [lindex $argv 2] eq "b"} {
  addp want hold_correction      $S/hold_correction
  addp want test_freeze          $S/test_freeze
  addp want fecc_eccerror_raw    $P/fecc_eccerror
  addp want masked_hit           $S/masked_hit
  addp want capture_ack          $P/injector/Next_framme_ecc
  addp want ecc_captured         $P/injector/ecc_captured
}
# --- handler / algorithm state ------------------------------------------------
addp want fail_cnt               [bus $S/fail_cnt 1 0]
# NB: this lookup lacks -hier and MISSes (kept as built; the handler state is
# reconstructible from sh_busy / pass_accepted / start_error_correction).
set st [lsort -dictionary [get_nets -quiet -filter "NAME =~ \"$H/*current_state_reg*\" && NAME !~ \"*_i_*\""]]
if {[llength $st]} { addp want sh_state $st } else { puts "MISS(want): sh_state" }
addp want sm_last_a              [bus $H/sm_last_a 6 0]
addp want sg_first_a             [bus $H/sg_first_a 6 0]
addp want syndromes_in_group     [bus $H/syndromes_in_group 5 0]
addp want single_frame_subgroup_flag   [bus $H/single_frame_subgroup_flag 1 0]
addp want multiple_frame_subgroup_flag [bus $H/multiple_frame_subgroup_flag 1 0]
addp want mem_wr_addr            [bus $H/mem_wr_addr 6 0]
addp want mem_wr_frame           [bus $H/mem_wr_data 31 26]
addp want mem_wr_syndrome        [bus $H/mem_wr_data 12 0]
addp want err_frame_address      [bus $H/err_frame_address 5 0]
addp want err_frame_count        [bus $H/err_frame_count 5 0]
addp want single_frame_in_subgr  [bus $H/single_frame_in_subgr 1 0]
addp want syndromes_mem_offset   [bus $S/syndromes_mem_offset 5 0]
addp want err_frame_synword      [bus $S/err_frame_synword 6 0]
addp want err_frame_synbit       [bus $S/err_frame_synbit 4 0]
addp want odd_errors_in_frame    $H/odd_errors_in_frame
addp want err_corr_frame_address [bus $A/err_corr_frame_address 5 0]
addp want frames_counter         [bus $A/frames_counter 5 0]
addp want attr_minor             [bus $S/attr_r 6 0]
addp want attr_col               [bus $S/attr_r 16 7]
addp want attr_half              "$S/attr_r\[22\]"
addp want icap_far_minor         [bus $S/icap_ctrl/frame_addr 6 0]
addp want icap_far_col           [bus $S/icap_ctrl/frame_addr 16 7]
addp want mem_rd_addr            [bus $H/mem_rd_addr 6 0]
addp want mem_rd_data            [lsort -dictionary [get_nets -quiet "$H/mem_rd_data\[*\]"]]
puts "TOTAL: $probe_idx probes, $total_bits bits"
if {[llength $missing]} { puts "ABORT: must-probes missing: $missing"; exit 2 }
save_constraints -force
reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "IMPL: [get_property STATUS [get_runs impl_1]]"
