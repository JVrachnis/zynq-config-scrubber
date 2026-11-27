# rb_jtag.tcl - INDEPENDENT configuration readback over JTAG (Vivado hw_manager).
#   vivado -mode batch -source rb_jtag.tcl -tclargs <out_prefix>
# Path: host -> JTAG TAP of the PL (CFG_IN/CFG_OUT) -> configuration logic. It does not
# use the ICAP, the scrubber, the injector, the AXI bus or the PS: the only thing it
# shares with the design under test is the configuration memory itself.
# The scrubber MUST be off the configuration port while this runs (TEST_FREEZE with
# the hand-off asserted, see rb_prep.tcl): JTAG and ICAP drive the same packet processor.
# Output: <out_prefix>.bin (raw readback data, FAR order).
set out [lindex $argv 0]
open_hw_manager
connect_hw_server
open_hw_target
set dev [lindex [get_hw_devices xc7z010*] 0]
current_hw_device $dev
puts "RB device=$dev idcode=[get_property IDCODE_HEX $dev]"
set t0 [clock milliseconds]
readback_hw_device $dev -force -bin_file $out.bin
puts "RB done in [expr {[clock milliseconds]-$t0}] ms: [file size $out.bin] bytes"
close_hw_target
disconnect_hw_server
close_hw_manager
