connect
targets -set -filter {name =~ "ARM*#0"}
source /home/jvra/Unipi/fpgaMaster/vivado/scrubber2025/scrubber2025.gen/sources_1/bd/scrubber_injection/ip/scrubber_injection_processing_system7_0_0/ps7_init.tcl
fpga /home/jvra/Unipi/fpgaMaster/bitstream/scrubber_injection_wrapper.bit
ps7_init; ps7_post_config
mwr -force 0xF8007000 0x4600E07F
proc s4 {} { return [mrd -force -value 0x43C00010] }
proc s5 {} { return [mrd -force -value 0x43C00014] }
set states {idle read_mem parity_calc stop_read_mem}
proc show {t} { upvar states states; set a [s4]; set b [s5]; set p [expr {($b>>24)&0xFF}]
  puts [format "%s scrub=%s init=%d | scan_cnt=%d cap_flags=0x%X(0x14[2:0]) STATUS=0x%08X" \
    $t [lindex $states [expr {$p&7}]] [expr {($p>>3)&1}] [expr {($a>>8)&0xFF}] [expr {$b&7}] $a] }
# prime scrubber init
mwr -force 0x43C00008 0x0; mwr -force 0x43C0000C 0x1; after 5; mwr -force 0x43C0000C 0x7; after 30; mwr -force 0x43C0000C 0x1
after 200; show "primed(init):"
# INJECT a real single-bit fault into a frame the scrubber covers
mwr -force 0x43C00000 0x00000920; mwr -force 0x43C00004 0x0A; mwr -force 0x43C00008 0x1
mwr -force 0x43C0000C 0x1; after 5; mwr -force 0x43C0000C 0x7; after 40; mwr -force 0x43C0000C 0x1
after 200; show "after-inject:"
after 1000; show "+1s:         "
after 2000; show "+3s:         "
