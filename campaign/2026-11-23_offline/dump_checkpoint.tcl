# Read-only dump of the s4g64 routed checkpoint (a COPY in the scratch dir; nothing in the project is touched).
# run:  cd /tmp/offline_1123/s4 && vivado -mode batch -source <this> -nojournal -log dump.log
set D /tmp/offline_1123/s4
open_checkpoint /tmp/offline_1123/s4g64_routed.dcp
set_property BITSTREAM.SEU.ESSENTIALBITS yes [current_design]
write_bitstream -force -logic_location_file -mask_file $D/design.bit

# nets -> pips
set f [open $D/net_pips.txt w]
foreach n [get_nets -hier -top_net_of_hierarchical_group -filter {ROUTE_STATUS != INTRASITE && ROUTE_STATUS != NOLOADS}] {
    puts $f "NET $n [get_property TYPE $n]"
    foreach p [get_pips -quiet -of $n] { puts $f "P $p" }
}
close $f
# cells -> placement
set f [open $D/cells.txt w]
foreach c [get_cells -hier -filter {IS_PRIMITIVE && LOC != ""}] {
    puts $f "$c [get_property REF_NAME $c] [get_property LOC $c] [get_property BEL $c]"
}
close $f
# used site pins -> net, node
set f [open $D/sitepins_used.txt w]
foreach n [get_nets -hier -top_net_of_hierarchical_group -filter {ROUTE_STATUS != INTRASITE && ROUTE_STATUS != NOLOADS}] {
    foreach sp [get_site_pins -quiet -of $n] {
        puts $f "$sp [get_property DIRECTION $sp] [get_nodes -quiet -of $sp] $n"
    }
}
close $f
# fixed sites of interest
set f [open $D/sites.txt w]
foreach s [get_sites -filter {SITE_TYPE =~ ICAP* || SITE_TYPE =~ FRAME_ECC* || SITE_TYPE =~ RAMB* || SITE_TYPE =~ BUFG* || SITE_TYPE =~ STARTUP* || SITE_TYPE =~ BSCAN* || SITE_TYPE =~ CAPTURE* || SITE_TYPE =~ USR_ACCESS* || SITE_TYPE =~ DNA* || SITE_TYPE =~ XADC* || SITE_TYPE =~ FIFO*}] {
    set t [get_tiles -of $s]
    puts $f "$s [get_property SITE_TYPE $s] $t col=[get_property COLUMN $t] row=[get_property ROW $t] used=[get_property IS_USED $s] cells=[get_cells -quiet -of $s]"
}
close $f
puts "DUMP_S4_DONE"
