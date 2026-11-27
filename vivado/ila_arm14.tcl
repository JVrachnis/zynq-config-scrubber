# ila_arm14.tcl — arm the ila14 core for the cern0 hunt and upload a CSV.
# env: ILA_LTX ILA_CSV ILA_ARMED [ILA_MODE=events|full] [ILA_TRIG=sh_busy] [ILA_TVAL=R]
#      [ILA_TPOS] [ILA_TICKBIT=7] [ILA_TMO_MIN=3]
# events: storage-qualified capture - one sample per handler/algorithm event plus a
#         tick every 2^TICKBIT us (TICKBIT 6 = the 1-bit ust6 probe; 7..17 = a bit
#         of ust_hi), so the buffer always fills and carries a time base.
# full  : every clock, classic window around the trigger.
# NB: a bus split over several probes is renamed by Vivado in the .ltx:
# alg_dbg[i] -> alg_dbg_<i+1> (i=0..6; bit 7 = plain alg_dbg), us_timer_reg[5:0] -> us_timer_reg_1,
# [6] -> us_timer_reg_2, [17:7] -> us_timer_reg; attr_r_1 = minor, attr_r_2 = column, attr_r = half;
# icap_ctrl/frame_addr_1 = minor, frame_addr = column; mem_wr_data_1 = frame[5:0], mem_wr_data = syndrome.
proc envd {n d} { return [expr {[info exists ::env($n)] ? $::env($n) : $d}] }
set MODE [envd ILA_MODE events]; set TRIG [envd ILA_TRIG sh_busy]; set TVAL [envd ILA_TVAL R]
set TICK [envd ILA_TICKBIT 7]
open_hw_manager
connect_hw_server
open_hw_target
set dev [lindex [get_hw_devices xc7z010*] 0]
current_hw_device $dev
set_property PROBES.FILE      $::env(ILA_LTX) $dev
set_property FULL_PROBES.FILE $::env(ILA_LTX) $dev
refresh_hw_device $dev
set ila [lindex [get_hw_ilas] 0]
proc pr {re} { global ila
  foreach p [get_hw_probes -of_objects $ila] { if {[regexp -- $re [get_property NAME $p]]} { return $p } }
  error "no hw probe matches $re" }
if {[info exists ::env(ILA_LIST)]} { foreach p [get_hw_probes -of_objects $ila] { puts "HWPROBE [get_property NAME $p] w=[get_property WIDTH $p]" } }
set tp [pr "/$TRIG\$"]
set_property TRIGGER_COMPARE_VALUE eq1'b$TVAL $tp
set_property CONTROL.TRIGGER_CONDITION AND $ila
set_property CONTROL.DATA_DEPTH 4096 $ila
if {$MODE eq "events"} {
  set_property CONTROL.CAPTURE_MODE BASIC $ila
  set_property CONTROL.CAPTURE_CONDITION OR $ila
  foreach {re v} {/scrubber/sh_busy$ B /fifo_empty$ B /scrubber/start_error_correction$ B /scrubber/error_correction_done$ B
      /alg_icap_req_i$ B {/alg_dbg_1(\[0\])?$} B {/alg_dbg_2(\[1\])?$} B {/alg_dbg_3(\[2\])?$} B {/alg_dbg_4(\[3\])?$} B {/alg_dbg_5(\[4\])?$} B
      {/alg_dbg_6(\[5\])?$} B {/alg_dbg_7(\[6\])?$} B /skip_active$ B /pass_accepted$ B /fifo_progempty$ B /ep_had_write$ B
      /syndr_handler/start_parity_calc$ B /correct_using_parity$ B /err_corr_single_frame$ B
      /fifo_read_mem$ 1 /fifo_write_mem$ 1 /mem_write$ 1 /err_corr_fifo_write$ 1 /mem_read$ R /scrubber/parity_calc_done$ R /icap_ctrl/start$ R /fecc_eccerror_filt$ R} {
    set_property CAPTURE_COMPARE_VALUE eq1'b$v [pr $re] }
  # ila14b extras (absent in the plain ila14 build): test controls and the raw flag
  foreach {re v} {/scrubber/hold_correction$ B /scrubber/test_freeze$ B /inst/fecc_eccerror$ R /Next_framme_ecc$ B} {
    if {![catch {pr $re} p]} { set_property CAPTURE_COMPARE_VALUE eq1'b$v $p } }
  if {$TICK == 6} { set_property CAPTURE_COMPARE_VALUE eq1'bB [pr {/us_timer_reg_2$}]
  } else { set v [string repeat X [expr {17-$TICK}]]B[string repeat X [expr {$TICK-7}]]
    set_property CAPTURE_COMPARE_VALUE eq11'b$v [pr {/us_timer_reg$}] }
  set_property CONTROL.TRIGGER_POSITION [envd ILA_TPOS 4] $ila
} else {
  set_property CONTROL.CAPTURE_MODE ALWAYS $ila
  set_property CONTROL.TRIGGER_POSITION [envd ILA_TPOS 512] $ila
}
run_hw_ila $ila
set f [open $::env(ILA_ARMED) w]; puts $f armed; close $f
puts "armed mode=$MODE trig=$TRIG/$TVAL"
if {[catch {wait_on_hw_ila -timeout [envd ILA_TMO_MIN 3] $ila} err]} { puts "TRIGGER TIMEOUT / buffer not full: $err"
  puts "status: [get_property STATUS.CORE_STATUS $ila] samples=[get_property STATUS.DATA_DEPTH $ila]"; exit 1 }
set d [upload_hw_ila_data $ila]
write_hw_ila_data -csv_file $::env(ILA_CSV) -force $d
puts "CSV written $::env(ILA_CSV)"
