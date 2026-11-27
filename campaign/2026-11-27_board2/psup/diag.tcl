# diag.tcl - A9 #0 state for the PS supervisor (no programming)
connect
puts [targets]
targets -set -filter {name =~ "ARM*#0"}
puts "state: [state]"
catch {stop}; after 200
puts "state after stop: [state]"
foreach r {pc cpsr sp lr} { catch { puts "$r = [rrd $r]" } }
catch { puts "cp15 sctlr: [rrd cp15 c1]" }
puts "mbox: [mrd -force 0x0FF00000 25]"
puts "vectors@0x100000: [mrd -force 0x00100000 8]"
puts "devcfg ctrl: [mrd -force 0xF8007000]"
