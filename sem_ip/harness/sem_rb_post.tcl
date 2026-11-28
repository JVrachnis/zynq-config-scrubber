# sem_rb_post.tcl [keephold|release]   (xsdb) - after rb_jtag.tcl. keephold: SEM stays IDLE (planted bits stay);
# release: SEM back to OBSERVATION; reports what it then corrected (held plants are corrected here = "full" phase).
connect
source [file join [file dirname [file normalize [info script]]] sem_lib.tcl]
sem_attach
puts "POST idle-state survived readback: status=[ststr] hb=[hb_alive 100]"
if {[lindex $argv 0] ne "keephold"} {
  sem_clear; set ok [sem_observe]; after 1500
  set c [rd 0x28]; set m [mon_drain]
  puts [format "POST observe=%d status=%s ncorr=%d nunc=%d det_us=%s corr_us=%s claims={%s} mon=%s" $ok [ststr] \
    [expr {$c & 0xFFFF}] [expr {($c >> 16) & 0xFFFF}] \
    [expr {[rd 0x1C] ? [d32 [rd 0x1C] [rd 0x14]]/100.0 : "-"}] [expr {[rd 0x20] ? [d32 [rd 0x20] [rd 0x14]]/100.0 : "-"}] \
    [mon_claims $m] [esc $m]]
}
