# diagnostic: open the hw target (device refresh, status register reads) WITHOUT readback
open_hw_manager; connect_hw_server; open_hw_target
set dev [lindex [get_hw_devices xc7z010*] 0]; current_hw_device $dev
puts "OPENONLY dev=$dev done=[get_property REGISTER.CONFIG_STATUS.BIT14_DONE_PIN $dev]"
close_hw_target; disconnect_hw_server; close_hw_manager
