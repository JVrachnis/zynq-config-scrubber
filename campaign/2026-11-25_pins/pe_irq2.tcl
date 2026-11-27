# pe_irq2.tcl   env HBIT (r118e_test)                                                            (2026-11-25, 4e)
# Second IRQ_F2P[0] look (pe_irq.tcl: pending of ID 61 stayed 0 with the distributor on but ID 61 disabled). Here
# SELF_FAULT is raised WITHOUT a configuration upset (CTRL held 0 for 12 s after programming -> wd_unrecoverable,
# PE_03), then ID 61 is ENABLED in the distributor (ICDISER1 b29) and targeted at CPU0 (ICDIPTR byte 61); the CPU
# interface (ICCICR 0xF8F00100) is left disabled, so no interrupt reaches a core. Pending / active read via
# ICDISPR1 / ICDABR1 (0xF8F01304) b29 and ICCHPIR (0xF8F00118, highest pending).
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header pe_irq2 {*}$argv
proc g {a} { set v -1; catch { set v [::_mrd -force -value $a] }; return $v }
proc w {a v} { catch { ::_mwr -force $a $v } }
proc gic {} { return [format "ICDDCR=0x%X ISER1=0x%08X ISPR1=0x%08X pend61=%d ABR1=0x%08X IPTR61=0x%08X ICCICR=0x%X HPIR=0x%X pin_sf=%d" \
  [g 0xF8F01000] [g 0xF8F01104] [g 0xF8F01204] [expr {([g 0xF8F01204] >> 29) & 1}] [g 0xF8F01304] [g 0xF8F0183C] [g 0xF8F00100] [g 0xF8F00118] [pins_sf]] }
select_arm; fpga $BIT; ps7_init; ps7_post_config; ::_mwr -force 0xF8007000 0x4600E07F; set ::CTRLBASE 0x0; pins_init
puts "I2 programmed, CTRL 0: [gic]"
set d0 [g 0xF8F01000]; set p0 [g 0xF8F0183C]
w 0xF8F0183C [expr {($p0 & ~0x0000FF00) | 0x00000100}]; w 0xF8F01104 0x20000000; w 0xF8F01000 [expr {$d0 | 1}]; after 20
puts "I2 ID61 enabled, CPU0 target, distributor on, SELF_FAULT 0 (expected): [gic]"
set t0 [clock milliseconds]; while {![pins_sf] && [clock milliseconds] - $t0 < 16000} { after 200 }
puts "I2 SELF_FAULT pin = [pins_sf] after [expr {[clock milliseconds] - $t0}] ms (unrec=[wdunrec]): [gic]"; set p1 [expr {([g 0xF8F01204] >> 29) & 1}]
::_mwr -force 0x43C0000C 0x1; set ::CTRLBASE 0x1; after 100; sf_ack; after 20
puts "I2 enabled + acknowledged: [gic]"; set pa [expr {([g 0xF8F01204] >> 29) & 1}]
w 0xF8F01284 0x20000000; after 5
puts "I2 after ICDICPR1 b29 (clear pending): [gic]"; set pc [expr {([g 0xF8F01204] >> 29) & 1}]
w 0xF8F01184 0x20000000; w 0xF8F01000 $d0; w 0xF8F0183C $p0
puts "=== PE_IRQ2 pend61: SELF_FAULT=1 $p1; after ack $pa; after clear-pending $pc; GIC restored: [gic] ==="
