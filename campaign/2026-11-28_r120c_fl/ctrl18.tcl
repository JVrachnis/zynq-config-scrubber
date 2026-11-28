# ctrl18.tcl   env HBIT (r120_test) - CTRL bit 18 (HS_TEST_SEL) write/readback; must change nothing else.
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
vl_header ctrl18
board_up; after 2500
set c0 [capf]; set s0 [scan_rate 30]; set l0 [live]
puts [format "before CTRL=0x%X capf=0x%08X sf=%d scan=%d live={%s}" [mrd -force -value 0x43C0000C] $c0 [sf] $s0 [livestr $l0]]
ctrl 0x40001; after 1000
set rb [mrd -force -value 0x43C0000C]; set c1 [capf]; set s1 [scan_rate 30]; set l1 [live]
puts [format "b18  CTRL=0x%X capf=0x%08X sf=%d scan=%d live={%s}" $rb $c1 [sf] $s1 [livestr $l1]]
set dif [expr {($c0 ^ $c1) & 0x00F87FFF}]
ctrl 0x1; after 500
set rb2 [mrd -force -value 0x43C0000C]; set c2 [capf]; set s2 [scan_rate 30]
puts [format "back CTRL=0x%X capf=0x%08X sf=%d scan=%d" $rb2 $c2 [sf] $s2]
set ok [expr {$rb == 0x40001 && $rb2 == 0x1 && $dif == 0 && [sf] == 0 && $s1 >= $::VL(scan_min) && $s2 >= $::VL(scan_min) && ($l1 & 7) == 0}]
puts "=== CTRL18 rb=[format 0x%X $rb] rb2=[format 0x%X $rb2] capf_diff=[format 0x%X $dif] verdict=[expr {$ok ? {PASS} : {FAIL}}] ==="
