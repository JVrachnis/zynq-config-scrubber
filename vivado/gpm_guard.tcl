# gpm_guard.tcl - Rev. 1.20c build-time guard against a silent mis-synthesis of the golden
# parity store (BANK.md: Vivado 2025.2 sized conv_integer(col)/5 as 3 bits and pruned
# banks 8..11 of every set without an error or a "RAM removed" message).
#
# Used as STEPS.SYNTH_DESIGN.TCL.POST of the out-of-context synthesis run of the scrubber
# wrapper (r120c_build.tcl): after synth_design, it
#   1. reads the generics golden_parity_mem was ELABORATED with from this run's synthesis
#      log ("Parameter <g> bound to: <v>" after "synthesizing module 'golden_parity_mem'"),
#   2. computes the expected bank count
#        S * (top_rows + bot_rows) * ((cols_per_row/cols_per_group - 1)/frames_per_mem + 1)
#      (one 512x36 RAMB18 per bank: 5 frames x 101 words + byte parity),
#   3. counts the RAMB18E1 (and RAMB36E1, which must be 0) under */golden_par_mem/*,
#   4. writes one line to gpm_guard.log (run directory) and the run log, and raises a Tcl
#      error on any difference - the run, and therefore the build, fails.
# A generic it cannot find is a failure too (an unverifiable store is not accepted).
#
# Standalone / self-test:  source gpm_guard.tcl ; gpm_guard_check <dict of generics> <hier pattern>
#   e.g. after an OOC synth of golden_parity_mem alone:
#   gpm_guard_check [dict create subgroups_per_group 2 top_rows 1 bot_rows 1 cols_per_row 56 \
#                    cols_per_group 1 frames_per_mem 5] *

proc gpm_guard_generics {logfiles} {
  set want {subgroups_per_group top_rows bot_rows cols_per_row cols_per_group frames_per_mem}
  foreach lf $logfiles {
    if {![file readable $lf]} continue
    set fh [open $lf r]; set txt [read $fh]; close $fh
    # the backslash keeps this line itself (echoed into logs when sourced) from matching
    set i [string first "\[Synth 8-638\] synthesizing module 'golden_parity_mem'" $txt]
    if {$i < 0} continue
    set g [dict create]
    foreach line [lrange [split [string range $txt $i end] "\n"] 1 40] {
      if {[regexp {Parameter (\w+) bound to: (\d+)} $line -> k v]} { dict set g $k $v } \
      elseif {[string match "*synthesizing module*" $line]} break
    }
    set ok 1; foreach k $want { if {![dict exists $g $k]} { set ok 0 } }
    if {$ok} { return [list $g $lf] }
  }
  return [list {} {}]
}

proc gpm_guard_expected {g} {
  set S [dict get $g subgroups_per_group]
  set halves [expr {[dict get $g top_rows] + [dict get $g bot_rows]}]
  set groups [expr {[dict get $g cols_per_row] / [dict get $g cols_per_group]}]
  set banks  [expr {($groups - 1) / [dict get $g frames_per_mem] + 1}]
  return [list [expr {$S * $halves * $banks}] $banks]
}

# returns "PASS ..." or "FAIL ..." (no error) - the caller decides
proc gpm_guard_check {g pattern} {
  if {[dict size $g] == 0} { return "FAIL generics of golden_parity_mem not found in the synthesis log" }
  lassign [gpm_guard_expected $g] exp banks
  set n18 [llength [get_cells -quiet -hier -filter "REF_NAME==RAMB18E1 && NAME=~$pattern"]]
  set n36 [llength [get_cells -quiet -hier -filter "REF_NAME==RAMB36E1 && NAME=~$pattern"]]
  set desc "golden parity RAMB18 = $n18 (RAMB36 = $n36), expected $exp = S [dict get $g subgroups_per_group] x halves [expr {[dict get $g top_rows] + [dict get $g bot_rows]}] x $banks banks (cols_per_row [dict get $g cols_per_row], cols_per_group [dict get $g cols_per_group], frames_per_mem [dict get $g frames_per_mem])"
  if {$n18 == $exp && $n36 == 0} { return "PASS $desc" }
  return "FAIL $desc"
}

proc gpm_guard_hook {} {
  set logs [concat [glob -nocomplain *.vds] [glob -nocomplain runme.log]]
  lassign [gpm_guard_generics $logs] g src
  set res [gpm_guard_check $g {*golden_par_mem/*}]
  set line "GPM_GUARD: $res \[[clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}], generics from [file tail $src], run [file tail [pwd]]\]"
  puts $line
  set fh [open gpm_guard.log a]; puts $fh $line; close $fh
  if {[string match "FAIL*" $res]} {
    error "GPM_GUARD: golden parity store mis-synthesised or unverifiable - build stopped ($res)"
  }
}

# run as a hook only when sourced inside a synthesis run (a design is open and no
# standalone flag is set)
if {![info exists ::GPM_GUARD_STANDALONE] && [llength [current_design -quiet]] > 0} { gpm_guard_hook }
