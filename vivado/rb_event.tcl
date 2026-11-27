# rb_event.tcl <bit|-> <held|full> <full|words> <events.tcl|-> <name|@F,W,M/F,W,M...>...
# Staging script for rb_cycle.sh (RB_PREP=rb_event.tcl): adjudicate the verdict layer's
# LANDING check and its EXACT-RESTORE check for multi-frame events with the independent
# JTAG readback (2026-11-24).
#   held : plant each event exactly as vl_event does (pre-image readback under HOLD, one
#          hand-off per upset, frozen injection 0x8C1, back to HOLD 0x41), run vl_event's
#          landing check, and LEAVE everything planted under HOLD. The JTAG readback that
#          follows shows what is really in the device; the EXPECT line is what was asked for.
#   full : run vl_event end to end (plant, release, 6 s watch, restore check) for each event,
#          WITHOUT the reprogram-after-failure, then freeze. The JTAG readback that follows
#          shows what the corrections left behind (expected: nothing).
# An event is a name from the events file or an inline "@far,word,mask/far,word,mask".
# Ends like rb_prep.tcl: frozen, hand-off asserted, "PREP handoff=1 frames_static=1".
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
lassign $argv b mode rbm evf
set names [lrange $argv 4 end]
if {$b ne "-"} { set BIT $b; board_up; after 3000 } else { vl_attach }
vl_header rb_event {*}$argv
if {$evf ne "-"} { source $evf }
proc event_ups {name} {
  if {[string index $name 0] eq "@"} { set ups {}
    foreach t [split [string range $name 1 end] /] { lappend ups [split $t ,] }; return $ups }
  foreach e $::EVENTS { if {[lindex $e 0] eq $name} { return [lrange $e 1 end] } }
  error "rb_event: no event $name" }
puts "pre: axi=[axi_sane] scan=[scan_rate 40] raw_static=[raw_static 100] [recword]"
set expect {}
if {$mode eq "held"} {
  drain; ctrl 0x41; after 60
  foreach name $names { set ups [event_ups $name]
    array unset want; array unset wl; array unset img0; set frames {}
    foreach u $ups { lassign $u F W K; set F [expr {$F}]
      if {[lsearch -exact $frames $F] < 0} { lappend frames $F }
      set key "$F,[expr {$W}]"; if {![info exists want($key)]} { set want($key) 0 }
      set want($key) [expr {$want($key) ^ $K}] }
    foreach F $frames { set wl($F) {}
      for {set w 0} {$w < 101} {incr w} { if {[info exists want($F,$w)] || $w == 50} { lappend wl($F) $w } } }
    set rej 0
    foreach F $frames { set img0($F) [expr {$rbm eq "full" ? [readframe $F 0x41] : [readwords $F $wl($F) 0x41]}]
      if {[rejflags]} { incr rej } }
    drain
    set r0 [raw_now]; set hof 0
    foreach u $ups { lassign $u F W K
      if {![freeze_held]} { incr hof; continue }
      inject 0x8C1 $F $W $K; if {[rejflags]} { incr rej }; ctrl 0x41; after 40 }
    set seen [collect 600]; set de [lindex [dirty_count 200] 0]
    set nl 0; set txt {}
    foreach F $frames { set exp {}
      for {set w 0} {$w < 101} {incr w} { if {[info exists want($F,$w)] && $want($F,$w)} {
        lappend exp [format "w%d:0x%08X" $w $want($F,$w)]; lappend expect [format "0x%06X:%d:0x%08X" $F $w $want($F,$w)] } }
      set now [expr {$rbm eq "full" ? [readframe $F 0x41] : [readwords $F $wl($F) 0x41]}]
      set got {}
      if {$rbm eq "full"} { set got [framediff $img0($F) $now] } else {
        foreach w $wl($F) x $img0($F) y $now { if {$x != $y} { lappend got [format "w%d:0x%08X" $w [expr {$x ^ $y}]] } } }
      if {$got eq $exp} { incr nl } else { lappend txt [format "%06X: expected {%s} got {%s}" $F $exp [lrange $got 0 5]] } }
    drain
    puts "HELD,$name,nframes=[llength $frames],nlanded=$nl,rej=$rej,hof=$hof,dirty_est_cumulative=$de,raw+[d32 [raw_now] $r0],axi=[axi_sane],scan=[scan_rate 30]"
    foreach t $txt { puts "#   landing mismatch $t" }
    if {[llength [axi_sane]] || [scan_rate 30] < $::VL(scan_min)} { puts "# design no longer sane after $name - no further plants"; break } }
  set base 0x41
} else {
  # env RBE_PLANT=plain : plant without the freeze (vl_event -mode plain); default frozen
  set pm [expr {[info exists ::env(RBE_PLANT)] ? $::env(RBE_PLANT) : "frozen"}]; puts "# planting mode: $pm"
  vl_event_header
  foreach name $names { set ups [event_ups $name]
    set d [vl_event $ups -land rb -rb $rbm -mode $pm]; vl_event_row $name [llength $ups] $d
    puts "POSTEV $name axi=[axi_sane] clean=[raw_static 100] scan=[scan_rate 30] [recword]" }
  set base 0x1
}
puts "EXPECT [join $expect]"
ctrl [expr {$base | 0x80}]
set ok [wait_free 1000]
if {$ok} { ctrl [expr {$base | 0x880}]; after 20 }
set f1 [frames_now]; after 200; set f2 [frames_now]
puts "PREP handoff=$ok frames_static=[expr {$f1==$f2}] ctrl=[format 0x%X $::CTRLBASE] devcfg=[format 0x%08X [mrd -force -value 0xF8007000]] us=[us_now]"
