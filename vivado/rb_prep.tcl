# rb_prep.tcl <bit|-> [far word mask]...   - stage the board for an independent JTAG readback.
#   bit != "-" : program it and let the scrubber settle; "-" : attach to the running design.
#   optional {far word mask} triples: planted under HOLD_CORRECTION (0x41) first, so the
#   readback shows whether an injector write took (they stay planted: correction is held).
# Leaves: TEST_FREEZE + HOLD (+FREEZE_CLK) with the hand-off ASSERTED, scrubber off the ICAP.
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
set b [lindex $argv 0]
if {$b ne "-"} { set BIT $b; board_up; after 3000 } else { vl_attach }
vl_header rb_prep $argv
puts "pre: axi=[axi_sane] scan=[scan_rate 40] raw_static=[raw_static 100] [recword]"
set base 0x1
# env RB_SETTLE=<ms>: first run free (CTRL 0x1) for that long - lets the scrubber
# correct whatever a previous step left planted under HOLD - and report what it did
if {[info exists ::env(RB_SETTLE)]} {
  set r0 [raw_now]; set e0 [ecdone_now]; drain; ctrl 0x1
  set caps {}; foreach f [collect $::env(RB_SETTLE)] { lappend caps [format %06X $f] }
  puts "SETTLE $::env(RB_SETTLE) ms free-running: raw+[d32 [raw_now] $r0] ecdone+[d32 [ecdone_now] $e0] captures={$caps} clean=[raw_static 100] scan=[scan_rate 30]"
}
if {[llength $argv] > 1} {
  set base 0x41; drain; ctrl 0x41; after 60
  foreach {far word mask} [lrange $argv 1 end] {
    set r0 [raw_now]; set f0 [frames_now]
    inject 0x41 $far $word $mask; after 60
    set rj [rejflags]; set dr [d32 [raw_now] $r0]; set cf [capfar]; set cg [expr {[capf]&7}]
    # the injector's OWN view of the frame after the plant (mask-0 RMW): what word $word reads
    set own "-"; if {$rj == 0 && ![info exists ::env(RB_NOSELF)]} { set own [format 0x%08X [lindex [readwords $far [list $word] 0x41] 0]] }
    puts [format "PLANT far=%s word=%s mask=%s rej=%s raw+%d capfar=0x%06X capf=0x%X injector_readback_word=%s" $far $word $mask [rejname $rj] $dr $cf $cg $own]
    drain
  }
}
ctrl [expr {$base | 0x80}]
set ok [wait_free 1000]
if {$ok} { ctrl [expr {$base | 0x880}]; after 20 }
set f1 [frames_now]; after 200; set f2 [frames_now]
puts "PREP handoff=$ok frames_static=[expr {$f1==$f2}] ctrl=[format 0x%X $::CTRLBASE] devcfg=[format 0x%08X [mrd -force -value 0xF8007000]] us=[us_now]"
