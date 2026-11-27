# ila_arm15.tcl - arm the insert_ila15 core (every clock, depth 8192) and upload a CSV.
# env: ILA_LTX ILA_CSV ILA_ARMED [ILA_TRIG=mem_write] [ILA_TVAL=1] [ILA_TPOS=1024] [ILA_TMO_MIN=2]
proc envd {n d} { return [expr {[info exists ::env($n)] ? $::env($n) : $d}] }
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
foreach p [get_hw_probes -of_objects $ila] { puts "HWPROBE [get_property NAME $p] w=[get_property WIDTH $p]" }
set tp [pr "/[envd ILA_TRIG mem_write]\$"]
set_property TRIGGER_COMPARE_VALUE eq1'b[envd ILA_TVAL 1] $tp
set_property CONTROL.TRIGGER_CONDITION AND $ila
set_property CONTROL.DATA_DEPTH 8192 $ila
set_property CONTROL.TRIGGER_POSITION [envd ILA_TPOS 1024] $ila
run_hw_ila $ila
set f [open $::env(ILA_ARMED) w]; puts $f armed; close $f
puts "armed trig=[envd ILA_TRIG mem_write]"
if {[catch {wait_on_hw_ila -timeout [envd ILA_TMO_MIN 2] $ila} err]} { puts "TRIGGER TIMEOUT: $err"; exit 1 }
set d [upload_hw_ila_data $ila]
write_hw_ila_data -csv_file $::env(ILA_CSV) -force $d
puts "CSV written $::env(ILA_CSV)"
