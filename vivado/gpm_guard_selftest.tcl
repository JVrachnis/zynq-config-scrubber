# gpm_guard_selftest.tcl - prove the Rev. 1.20c guard catches the BANK.md mis-synthesis.
#   vivado -mode batch -log <L> -source gpm_guard_selftest.tcl -tclargs <golden_parity_mem.vhd> <pchk_dualportmem.vhd> <log2_pkg.vhd> <S> <L>
# OOC-synthesises golden_parity_mem alone from the given sources, reads the generics back from
# this session's own log <L> (as the hook does from the run log) and prints GPM_GUARD_SELFTEST
# PASS/FAIL. Expected: pre-1.20b RTL (run-time col/5) -> FAIL 32 (S2) / 64 (S4); fixed -> PASS.
set_param general.maxThreads 2
lassign $argv gpm pchk l2 S L
set ::GPM_GUARD_STANDALONE 1
source [file join [file dirname [file normalize [info script]]] gpm_guard.tcl]
read_vhdl $l2
read_vhdl -vhdl2008 $pchk
read_vhdl $gpm
synth_design -top golden_parity_mem -part xc7z010clg400-1 -mode out_of_context -generic subgroups_per_group=$S -generic top_rows=1 -generic bot_rows=1 -generic cols_per_row=56 -generic cols_per_group=1 -generic frames_per_mem=5 -shreg_min_size 999
lassign [gpm_guard_generics [list $L]] g src
puts "GPM_GUARD_SELFTEST [file tail [file dirname $gpm]] S$S: [gpm_guard_check $g *]"
