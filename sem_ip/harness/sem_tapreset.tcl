# sem_tapreset.tcl (xsdb) - put the PL TAP into Test-Logic-Reset (IR -> IDCODE), releasing CFG_IN/CFG_OUT held by a JTAG readback
connect
puts "jtag targets: [jtag targets]"
jtag targets -set -filter {name =~ "xc7z010*"}
set s [jtag sequence]; $s state RESET 5; $s state IDLE 5; $s run; $s delete
puts "TAPRESET done"
