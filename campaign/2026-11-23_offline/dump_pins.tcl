# Read-only: leaf-pin connectivity of the s4g64 routed checkpoint copy (for structural matching of nets).
# run: cd /tmp/offline_1123/s4 && vivado -mode batch -source dump_pins.tcl -nojournal -log pins.log
open_checkpoint /tmp/offline_1123/s4g64_routed.dcp
set f [open /tmp/offline_1123/s4/pins.txt w]
foreach p [get_pins -hier -filter {IS_LEAF}] {
    set n [get_nets -quiet -top_net_of_hierarchical_group -of $p]
    puts $f "$p [get_property DIRECTION $p] [get_property REF_NAME [get_cells -of $p]] $n"
}
close $f
puts "PINS_DONE"
