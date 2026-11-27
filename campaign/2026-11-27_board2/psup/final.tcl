# final.tcl - end state: PS supervisor halted (core stopped while in hold), fabric canary off, scrubber alive
connect
source /home/jvra/Unipi/fpgaMaster-int/vivado/lib.tcl; source /home/jvra/Unipi/fpgaMaster-int/vivado/pins.tcl
source /home/jvra/Unipi/thesis-extras/board-prep/A_ps_supervisor/host/psup_lib.tcl
select_arm
puts "before: [mb_brief] hold=[mb_rd 10] hold_ack=[mb_rd 11] running=[ps_running]"
catch {stop}; after 300
puts "A9 #0 state: [state] running=[ps_running]"
set c [mrd -force -value 0x43C0000C]
if {$c & 0x8000} { mwr -force 0x43C0000C [expr {$c & ~0x8000}]; after 600 }
set ::CTRLBASE [mrd -force -value 0x43C0000C]; set ::CANARY_ON 1
puts "CTRL=[format 0x%X [mrd -force -value 0x43C0000C]] canary=[canary_brief] sf_src=[sf_source] [wdinfo]"
pins_init; puts "pins: [pins_check] raw=[pins_raw] dc_ctrl=[format 0x%08X [mrd -force -value 0xF8007000]]"
puts "FINAL done"
