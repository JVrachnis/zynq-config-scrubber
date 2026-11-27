# ila15_plant.tcl prog | plant far word mask      (env HBIT)  - the two xsdb halves of ila15_run.sh
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
if {[lindex $argv 0] eq "prog"} {
  board_up; after 2500
  puts "prog: axi={[axi_sane]} scan=[scan_rate 40] raw_static=[raw_static 100] [recword] live: [livestr [live]]"
} else {
  lassign $argv - F W M
  vl_attach
  drain; set r0 [raw_now]; set e0 [ecdone_now]
  inject 0x1 $F $W $M
  after 1500
  puts "plant: raw+[d32 [raw_now] $r0] ecdone+[d32 [ecdone_now] $e0] [guardstr] live: [livestr [live]]"
  ctrl 0x41; after 50; inject 0x41 $F $W $M; after 100; drain; puts "removed under HOLD: clean=[raw_static 150]"; ctrl 0x1
}
