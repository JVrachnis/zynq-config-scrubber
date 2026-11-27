# pe_irq.tcl far word bit   env HBIT   - is SELF_FAULT visible as SPI 61 (IRQ_F2P[0]) in the GIC? Read-only on the scrubber
# side apart from the one plain flip of a WD_UNRECOVERABLE bit and the acknowledge. GIC: distributor ICDDCR 0xF8F01000,
# ICDISPR1 0xF8F01204 b29 = pending of ID 61, ICDICFR3 0xF8F01C0C [27:26] = sensitivity of ID 61 (01 level high,
# 11 rising edge), ICDISER1 0xF8F01104 b29 = enable. The interrupt is NOT enabled (no handler exists): only the
# distributor's pending status is looked at, first as ps7_init leaves the GIC, then with the distributor enabled.
connect
source [file join [file dirname [file normalize [info script]]] .. .. vivado lib.tcl]
source [file join [file dirname [file normalize [info script]]] .. .. vivado pins.tcl]
vl_header pe_irq {*}$argv
lassign $argv F W B; set F [expr {$F}]
proc g {a} { set v -1; catch { set v [::_mrd -force -value $a] }; return $v }
proc gic {} { return [format "ICDDCR=0x%X ICDISER1=0x%08X ICDISPR1=0x%08X pend61=%d ICDICFR3=0x%08X cfg61=%d" [g 0xF8F01000] [g 0xF8F01104] [g 0xF8F01204] [expr {([g 0xF8F01204] >> 29) & 1}] [g 0xF8F01C0C] [expr {([g 0xF8F01C0C] >> 26) & 3}]] }
board_up; after 2500; puts "PINS_INIT [pins_init]"
puts "idle, GIC as found: [gic] pin_sf=[pins_sf]"
inject 0x1 $F $W [expr {1 << $B}]
set t0 [clock milliseconds]; while {![pins_sf] && [clock milliseconds] - $t0 < 16000} { after 100 }
puts "SELF_FAULT pin = [pins_sf] after [expr {[clock milliseconds] - $t0}] ms, unrec=[wdunrec]; GIC as found: [gic]"
set d0 [g 0xF8F01000]
catch { ::_mwr -force 0xF8F01000 [expr {$d0 | 1}] }; after 20
puts "distributor enabled (ICDDCR b0 = 1), SELF_FAULT 1: [gic]"; set p1 [expr {([g 0xF8F01204] >> 29) & 1}]
sf_ack; after 20
puts "after the acknowledge (pin_sf=[pins_sf]): [gic]"; set p0 [expr {([g 0xF8F01204] >> 29) & 1}]
catch { ::_mwr -force 0xF8F01284 0x20000000 }; after 5
puts "after ICDICPR1 b29 written (clear pending): [gic]"; set p0c [expr {([g 0xF8F01204] >> 29) & 1}]
catch { ::_mwr -force 0xF8F01000 $d0 }
puts "=== PE_IRQ pend61 with SELF_FAULT=1: $p1; after ack: $p0; after clear-pending: $p0c; distributor restored to [format 0x%X [g 0xF8F01000]] ==="
