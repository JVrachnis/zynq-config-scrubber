# sem_build.tcl <name> <repair|enhanced_repair> [jobs]   - SEM 4.1 head-to-head build (NOT RUN YET).
#   nice -n 10 vivado -mode batch -nojournal -source sem_build.tcl -tclargs SEM_ER enhanced_repair 4
# Fresh project in sem-ip/proj_<name>/. PS7 configuration taken VERBATIM from the repo's
# vivado/scrubber_injection_bd.tcl (read only), so ps7_init / FCLK0 / 0x43C0_0000 are as in the scrubber builds.
# Output: sem-ip/out_<name>/{<name>.bit, utilization_hier.rpt, timing_summary.rpt, BUILD.txt}
set name [lindex $argv 0]; set mode [lindex $argv 1]
set jobs [expr {[llength $argv] > 2 ? [lindex $argv 2] : 4}]
if {$mode ni {repair enhanced_repair}} { error "mode must be repair|enhanced_repair (replace needs an SPI-flash retrieval shim: not on this board)" }
set here [file dirname [file dirname [file normalize [info script]]]]
set repo /home/jvra/Unipi/fpgaMaster-int
# 2026-11-27: all outputs under build_out/; host shared with a JTAG campaign -> 2 threads max
set proj $here/build_out/proj_$name; set out $here/build_out/out_$name
file mkdir $out
set_param general.maxThreads 2
create_project -force sem_$name $proj -part xc7z010clg400-1
set_property target_language Verilog [current_project]

# ---- SEM controller IP ----------------------------------------------------------------------
create_ip -name sem -vendor xilinx.com -library ip -version 4.1 -module_name sem_0
set_property -dict [list CONFIG.CORRECTION_METHOD $mode CONFIG.ENABLE_CORRECTION true \
  CONFIG.ENABLE_CLASSIFICATION false CONFIG.ENABLE_INJECTION true CONFIG.INJECTION_SHIM pins \
  CONFIG.RETRIEVAL_SHIM none CONFIG.CLOCK_FREQ 100] [get_ips sem_0]
foreach p {CORRECTION_METHOD ENABLE_CLASSIFICATION INJECTION_SHIM CLOCK_FREQ} { puts "SEMCFG $p=[get_property CONFIG.$p [get_ips sem_0]]" }
generate_target all [get_ips sem_0]
create_ip_run [get_ips sem_0]

# ---- block design: PS7 (verbatim config) + interconnect + reset, AXI-Lite port made external --
create_bd_design sem_bd
set src [open $repo/vivado/scrubber_injection_bd.tcl]; set txt [read $src]; close $src
if {![regexp {(set_property -dict \[list \\\n\s*CONFIG\.PCW_ACT_APU.*?\] \$processing_system7_0)} $txt -> ps7cmd]} {
  error "cannot find the PS7 property block in scrubber_injection_bd.tcl" }
set processing_system7_0 [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 processing_system7_0]
eval $ps7cmd
puts "PS7 FCLK0=[get_property CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ $processing_system7_0] GP0=[get_property CONFIG.PCW_USE_M_AXI_GP0 $processing_system7_0] (from [string length $ps7cmd] chars)"
create_bd_intf_port -mode Master -vlnv xilinx.com:interface:ddrx_rtl:1.0 DDR
create_bd_intf_port -mode Master -vlnv xilinx.com:display_processing_system7:fixedio_rtl:1.0 FIXED_IO
connect_bd_intf_net [get_bd_intf_ports DDR] [get_bd_intf_pins processing_system7_0/DDR]
connect_bd_intf_net [get_bd_intf_ports FIXED_IO] [get_bd_intf_pins processing_system7_0/FIXED_IO]
set ic [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 ps7_0_axi_periph]
set_property CONFIG.NUM_MI {1} $ic
create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_ps7_0_100M
set m [create_bd_intf_port -mode Master -vlnv xilinx.com:interface:aximm_rtl:1.0 M_AXI_SEM]
set fhz [get_property CONFIG.FREQ_HZ [get_bd_pins processing_system7_0/FCLK_CLK0]]
puts "FCLK0 FREQ_HZ=$fhz"
set_property -dict [list CONFIG.PROTOCOL AXI4LITE CONFIG.ADDR_WIDTH 32 CONFIG.DATA_WIDTH 32 CONFIG.FREQ_HZ $fhz] $m
create_bd_port -dir O -type clk FCLK
set_property -dict [list CONFIG.FREQ_HZ $fhz CONFIG.ASSOCIATED_BUSIF M_AXI_SEM CONFIG.ASSOCIATED_RESET ARESETN] [get_bd_ports FCLK]
create_bd_port -dir O -type rst ARESETN
connect_bd_intf_net [get_bd_intf_pins processing_system7_0/M_AXI_GP0] [get_bd_intf_pins ps7_0_axi_periph/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins ps7_0_axi_periph/M00_AXI] [get_bd_intf_ports M_AXI_SEM]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins processing_system7_0/M_AXI_GP0_ACLK] \
  [get_bd_pins ps7_0_axi_periph/S00_ACLK] [get_bd_pins ps7_0_axi_periph/M00_ACLK] [get_bd_pins ps7_0_axi_periph/ACLK] \
  [get_bd_pins rst_ps7_0_100M/slowest_sync_clk] [get_bd_ports FCLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins rst_ps7_0_100M/ext_reset_in]
connect_bd_net [get_bd_pins rst_ps7_0_100M/peripheral_aresetn] [get_bd_pins ps7_0_axi_periph/S00_ARESETN] \
  [get_bd_pins ps7_0_axi_periph/M00_ARESETN] [get_bd_pins ps7_0_axi_periph/ARESETN] [get_bd_ports ARESETN]
assign_bd_address -offset 0x43C00000 -range 0x00010000 -target_address_space [get_bd_addr_spaces processing_system7_0/Data] [get_bd_addr_segs M_AXI_SEM/Reg] -force
validate_bd_design
save_bd_design
set bdf [get_files sem_bd.bd]
generate_target all $bdf
set wrap [make_wrapper -files $bdf -top]

# ---- top level: generated from the BD wrapper's port list (PS DDR/FIXED_IO pass through) -----
set fh [open $wrap]; set wtxt [read $fh]; close $fh
set ports {}; set internal {}
foreach line [split $wtxt "\n"] {
  if {[regexp {^\s*(input|output|inout)\s*(\[[0-9]+:[0-9]+\])?\s*([A-Za-z0-9_]+)\s*;} $line -> dir rng nm]} {
    if {[string match M_AXI_SEM_* $nm] || $nm in {FCLK ARESETN}} { lappend internal [list $nm $rng] } else { lappend ports [list $dir $rng $nm] }
  }
}
set top $here/rtl/gen_${name}_sem_top.v
set o [open $top w]
puts $o "// GENERATED by sem_build.tcl from [file tail $wrap] - do not edit"
puts $o "`timescale 1 ps / 1 ps\nmodule sem_top ("
set pl {}; foreach p $ports { lassign $p d r n; lappend pl "  $d $r $n" }
puts $o "[join $pl ",\n"]\n);"
foreach p $internal { lassign $p n r; puts $o "  wire $r $n;" }
set conn {}; foreach p $ports { lappend conn ".[lindex $p 2]([lindex $p 2])" }; foreach p $internal { lappend conn ".[lindex $p 0]([lindex $p 0])" }
puts $o "  sem_bd_wrapper u_bd (\n    [join $conn ",\n    "]\n  );"
puts $o "  sem_harness_top u_semh (.clk(FCLK), .aresetn(ARESETN),
    .s_awaddr(M_AXI_SEM_awaddr\[5:0\]), .s_awvalid(M_AXI_SEM_awvalid), .s_awready(M_AXI_SEM_awready),
    .s_wdata(M_AXI_SEM_wdata), .s_wstrb(M_AXI_SEM_wstrb), .s_wvalid(M_AXI_SEM_wvalid), .s_wready(M_AXI_SEM_wready),
    .s_bresp(M_AXI_SEM_bresp), .s_bvalid(M_AXI_SEM_bvalid), .s_bready(M_AXI_SEM_bready),
    .s_araddr(M_AXI_SEM_araddr\[5:0\]), .s_arvalid(M_AXI_SEM_arvalid), .s_arready(M_AXI_SEM_arready),
    .s_rdata(M_AXI_SEM_rdata), .s_rresp(M_AXI_SEM_rresp), .s_rvalid(M_AXI_SEM_rvalid), .s_rready(M_AXI_SEM_rready));"
puts $o "endmodule"; close $o
puts "TOP generated: $top ([llength $ports] pass-through ports, [llength $internal] internal nets)"

add_files -norecurse [list $wrap $here/rtl/sem_axi_harness.vhd $here/rtl/sem_harness_top.v $top]
add_files -fileset constrs_1 -norecurse $here/constr/sem.xdc
set_property top sem_top [current_fileset]
update_compile_order -fileset sources_1

# ---- runs ------------------------------------------------------------------------------------
# no SRL/LUTRAM inference in our own logic (configuration-frame content must stay static)
set_property -name {STEPS.SYNTH_DESIGN.ARGS.MORE OPTIONS} -value {-shreg_min_size 999} -objects [get_runs synth_1]
set t0 [clock seconds]
launch_runs impl_1 -to_step route_design -jobs $jobs
wait_on_run impl_1
set st [get_property STATUS [get_runs impl_1]]
puts "IMPL: $st ([expr {([clock seconds]-$t0)/60}] min)"
if {![string match "*Complete*" $st]} { error "impl_1 did not complete: $st" }
open_run impl_1
# bitstream written here (not as a run step) so .msk/.ll come out next to it; ESSENTIALBITS (sem.xdc) -> .ebc/.ebd
set_property BITSTREAM.SEU.ESSENTIALBITS YES [current_design]
write_bitstream -force -mask_file -logic_location_file $out/$name.bit
puts "BITGEN done: [glob -nocomplain $out/$name.*]"
report_utilization -hierarchical -hierarchical_depth 4 -file $out/utilization_hier.rpt
report_utilization -file $out/utilization.rpt
report_timing_summary -file $out/timing_summary.rpt
report_ram_utilization -file $out/ram.rpt -quiet
set rundir [get_property DIRECTORY [get_runs impl_1]]
set bit $out/$name.bit
write_checkpoint -force $out/${name}_routed.dcp
set f [open $out/BUILD.txt w]
puts $f "name=$name mode=$mode status=$st run=$rundir bit=[file tail $bit] date=[clock format [clock seconds]]"
puts $f "dcp=[lindex [glob -nocomplain $rundir/*_routed.dcp] 0]"
puts $f "WNS=[get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]"
close $f
puts "SEMBUILD DONE $name"
