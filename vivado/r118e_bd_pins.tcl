# r118e_bd_pins.tcl - route the two supervisor pins of scrubber_wrapper_0 to the processing system (2026-11-25).
#   vivado -mode batch -source vivado/r118e_bd_pins.tcl          (worktree-relative, idempotent: run it again after a
#                                                                 merge / update_module_reference that kept the pins)
# Block-design changes, stock parts only, NO RTL:
#   PS7  EMIO GPIO enabled, width 2 (bank 2 of the PS GPIO controller, DATA_2_RO 0xE000A068)
#        GPIO_I[0] <- scrubber_wrapper_0/HEARTBEAT      GPIO_I[1] <- scrubber_wrapper_0/SELF_FAULT
#        (GPIO_O / GPIO_T unconnected: the PS only reads)
#   PS7  fabric interrupts enabled, IRQ_F2P[0] <- SELF_FAULT  (SPI ID 61, level high: the flag is sticky until the ack)
#   PS7  TTC0 on EMIO, TTC0_CLK0_IN <- HEARTBEAT  (optional edge counter in PS hard logic: counter 0 with the external
#        clock source counts the rising edges of HEARTBEAT = one count per two passes; nothing behind the AXI slave)
#   one concat cell (pins_concat) for the two GPIO inputs.
# Nothing else of the PS7 configuration is touched (clocks, M_AXI_GP0, MIO, DDR); the script prints the PCW values it
# sets and fails if a pin is missing. The build scripts (r117_build.sh ... mref) are used unchanged afterwards.
set root [file dirname [file dirname [file normalize [info script]]]]
# Rev. 1.19: may be sourced from r117_build.tcl with the project and the block design already open
if {![info exists ::R118E_IN_SESSION]} {
  open_project $root/vivado/scrubber2025/scrubber2025.xpr
  open_bd_design [get_files scrubber_injection.bd]
}
set ps [get_bd_cells processing_system7_0]
set sw scrubber_wrapper_0
foreach p {HEARTBEAT SELF_FAULT} { if {[llength [get_bd_pins -quiet $sw/$p]] == 0} { error "r118e_bd_pins: $sw/$p missing (update_module_reference first)" } }
set want {CONFIG.PCW_GPIO_EMIO_GPIO_ENABLE 1 CONFIG.PCW_GPIO_EMIO_GPIO_IO 2 CONFIG.PCW_USE_FABRIC_INTERRUPT 1 CONFIG.PCW_IRQ_F2P_INTR 1 CONFIG.PCW_TTC0_PERIPHERAL_ENABLE 1 CONFIG.PCW_TTC0_TTC0_IO EMIO CONFIG.PCW_TTC0_CLK0_PERIPHERAL_CLKSRC External}
set_property -dict $want $ps
foreach {k v} $want { puts "PINS_BD: $k = [get_property $k $ps]" }
if {[llength [get_bd_cells -quiet pins_concat]] == 0} {
  if {[catch {create_bd_cell -type inline_hdl -vlnv xilinx.com:inline_hdl:ilconcat:1.0 pins_concat} e]} {
    puts "PINS_BD: inline concat not available ($e) - using the xlconcat IP"
    create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat pins_concat
  }
  set_property -dict {CONFIG.NUM_PORTS 2 CONFIG.IN0_WIDTH 1 CONFIG.IN1_WIDTH 1} [get_bd_cells pins_concat]
}
proc pins_net {src args} {
  foreach d $args {
    set n [get_bd_nets -quiet -of_objects [get_bd_pins $d]]
    if {[llength $n] && [lsearch [get_bd_pins -of_objects $n] [get_bd_pins $src]] >= 0} { puts "PINS_BD: $src -> $d already connected"; continue }
    connect_bd_net [get_bd_pins $src] [get_bd_pins $d]; puts "PINS_BD: $src -> $d"
  }
}
pins_net $sw/HEARTBEAT  pins_concat/In0
# the TTC0 clock-0 input exists only with CLKSRC = External; without it the design still has both GPIO pins
if {[llength [get_bd_pins -quiet processing_system7_0/TTC0_CLK0_IN]]} { pins_net $sw/HEARTBEAT processing_system7_0/TTC0_CLK0_IN
} else { puts "PINS_BD: WARNING no TTC0_CLK0_IN pin - HEARTBEAT edge counter in the TTC not available" }
pins_net $sw/SELF_FAULT pins_concat/In1 processing_system7_0/IRQ_F2P
pins_net pins_concat/dout processing_system7_0/GPIO_I
validate_bd_design
save_bd_design
puts "PINS_BD: PS7 pins now: [lsort [get_bd_pins processing_system7_0/* -filter {NAME =~ GPIO* || NAME =~ IRQ* || NAME =~ TTC*}]]"
generate_target all [get_files scrubber_injection.bd]
catch {create_ip_run [get_files scrubber_injection.bd]} e; puts "PINS_BD: create_ip_run: $e"
puts "PINS_BD: runs [get_runs]"
# the exported, reproducible block design (same form as vivado/export_bd.tcl, into THIS tree)
write_bd_tcl -force -make_local $root/vivado/scrubber_injection_bd.tcl
puts "PINS_BD: ok"
