# sem_campaign.tcl <listfile> <vec|events> <START> <END> <tag> [program 0|1] [watch_ms]   (xsdb; env HBIT)
# Runs rows START..END of a SEM-converted list (sem_lists.py output) on the SEM build. One SEMROW line per row
# (PLAN §3 verdicts). Prints "RBNEXT" lines so the driver knows which rows need a JTAG readback.
# vec rows:    {FAR word mask kind cap class ess sem_pred_R sem_pred_ER}
# event rows:  {name {FAR word mask} ...}   (prediction in the list's PRED array)
connect
source [file join [file dirname [file normalize [info script]]] sem_lib.tcl]
lassign $argv lf form START END TAG prog watch
if {$prog eq ""} { set prog 0 }; if {$watch eq ""} { set watch 2000 }
set sha [sem_require_calib]
source $lf
if {![info exists ::SEM_LIST_BIT] || ![string match "$::SEM_LIST_BIT*" $sha]} { error "list $lf is not for this bitstream ($sha)" }
if {$prog} { board_up } else { sem_attach }
puts "# sem_campaign $argv bit_sha=$sha layout={$::SEM_LAYOUT} host=[exec hostname] load=[exec cat /proc/loadavg]"
sem_header
set i 0
set rows [expr {$form eq "vec" ? $VEC : $EVENTS}]
foreach r $rows { incr i; if {$i < $START} continue; if {$i > $END} break
  if {$form eq "vec"} {
    lassign $r F W M kind
    switch -- $kind { sham { set arm sham } ctrl { set arm ctrl } default { set arm inj } }
    if {$kind eq "self"} { puts "SEMROW,$TAG,$i,skip,self"; continue }
    set ups [list [list $F $W $M]]; set name "row$i:$kind"
  } else { set name [lindex $r 0]; set ups [lrange $r 1 end]; set arm inj; set kind event }
  set d [sem_trial $ups -arm $arm -watch $watch]
  sem_row "$TAG:$name" $i $d
  set v [dict get $d verdict]
  if {$v in {UNCORRECTABLE HUNG MISSED VOID NOTPLANTED}} {
    # adjudicate THIS row before anything else touches the device, then reprogram (next row reprog=1)
    puts "RBNEXT $i $v"
    puts "EXPECT_ROW $i [join [lmap u $ups {format %06X:%d:%08X [expr {[lindex $u 0]}] [lindex $u 1] [expr {[lindex $u 2]}]}]]"
    puts "STOP_FOR_RB $i"; break }
}
puts "# end i=$i status=[ststr] hb=[hb_alive 100]"
