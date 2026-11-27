# vl_validate.tcl - validate the lib.tcl verdict layer ON SILICON.   env HBIT = bitstream.
# Every class of the verdict layer is driven by a named physical input and the script
# says whether the class came out. Frames are chosen for the s4g64 night build (empty,
# unmasked, non-essential: bottom columns 53/55, top column 54); on another build check
# them first with  selfupset_ebd.py --build <dir> --query FAR:W:B.
#   stage 1  positives            known-good bits                       -> PASS
#   stage 2  guard                column 19 / 20 / invalid FAR          -> REFUSED
#   stage 3  not landed           masked bits, a phantom column         -> NOTLANDED
#   stage 4  sham and control     mask-0 RMW / no injector activity     -> SHAM_OK / CTRL_OK
#   stage 5  "corrected" can fail HOLD_CORRECTION kept on               -> FAIL (re-captured, not clean)
#   stage 6  scan-alive           scan paused right after the capture   -> FAIL (old rule: PASS)
#   stage 7  VOID                 (a) leftover uncorrectable pair -> dirty_baseline
#                                 (c) host read path forced stale -> axi:far_wr...
#            (the ctrl_rb check fired for real in log B2_02: a script attached with the
#             wrong CTRL base and silently dropped HOLD - hence vl_attach)
#   stage 8  column ends          which FAR is captured for the last two minors
#   stage 9  counters             dirty_count calibration under HOLD; scan period
connect
source [file join [file dirname [file normalize [info script]]] lib.tcl]
vl_header vl_validate {*}$argv
board_up
after 2500
set nbad 0; set ntot 0
proc want {name d exp} { global nbad ntot; incr ntot; set v [dict get $d verdict]
  set ok [expr {$v eq $exp}]; if {!$ok} { incr nbad }
  puts [format "CHECK %-4s %-44s -> %-10s (want %-10s) planted=%s det=%s corr=%s scan=%s void=%s rehits=%s clean=%s exact=%s raw+%s rej=%s" \
    [expr {$ok ? "ok" : "BAD"}] $name $v $exp [dict get $d planted] [dict get $d detected] [dict get $d corrected] [dict get $d scanning] \
    [expr {[llength [dict get $d void]] ? [join [dict get $d void] +] : "-"}] [dict get $d rehits] [dict get $d clean] [dict get $d exact] [dict get $d raw_d] [dict get $d rej]] }
vl_csv_header
set i 0
proc run {name exp far word mask args} { global i; incr i
  set d [vl_single $far $word $mask {*}$args]; vl_row $i $d; want $name $d $exp; return $d }

puts "--- stage 1: positives"
run "good bottom col53 m4"        PASS 0x401A84 20 0x8 -rb 1
run "good bottom col55 m4"        PASS 0x401B84 30 0x10 -rb 1
run "good top col54 m4"           PASS 0x001B04 20 0x8 -rb 1
run "good bottom col53 CLB m34"   PASS 0x401AA2 18 0x00200000 -rb 1 -cap 0x401B00
run "good, no readback"           PASS 0x401A85 22 0x20
puts "--- stage 2: guard"
run "column 19 bottom (dynamic)"  REFUSED 0x400988 50 0x4 -rb 1
run "column 20 top (dynamic)"     REFUSED 0x000A23 20 0x8
run "top column 5 (invalid)"      REFUSED 0x000283 20 0x8
puts "--- stage 3: not landed"
run "masked 0x40111B w33 b27"     NOTLANDED 0x40111B 33 0x08000000 -rb 1
run "masked 0x001308 w50 b18"     NOTLANDED 0x001308 50 0x00040000 -rb 1
run "phantom bottom col5"         NOTLANDED 0x400283 20 0x8 -rb 1
run "phantom bottom col30"        NOTLANDED 0x400F03 20 0x8
puts "--- stage 4: sham and control arms"
foreach F {0x401A84 0x401B84 0x001B04} { run "sham $F" SHAM_OK $F 20 0x8 -arm sham -rb 1 }
foreach F {0x401A84 0x401B84 0x001B04} { run "ctrl $F" CTRL_OK $F 20 0x8 -arm ctrl }
puts "--- stage 5: 'corrected' can fail (HOLD_CORRECTION kept on through the trial)"
set d [run "held: detected, never repaired" FAIL 0x401A84 20 0x8 -base 0x41]
ctrl 0x1; after 500; drain
puts "   after releasing HOLD: clean=[raw_static 100] scan=[scan_rate 30]"
puts "--- stage 6: scan-alive (scan paused 0x21 right after the first capture)"
set ::VL(hook_detect) {ctrl 0x21}
set d [run "scan stops after first capture" FAIL 0x401A86 23 0x40]
puts "   old rule (detected && rehits <= 1): [expr {[dict get $d detected] && [dict get $d rehits] <= 1 ? {PASS} : {FAIL}}]"
unset ::VL(hook_detect); ctrl 0x1; after 300; drain
puts "--- stage 7a: VOID by dirty baseline (two even-multiplicity frames in one subgroup stay dirty)"
drain; ctrl 0x41; after 50
inject 0x41 0x401A84 20 0x18; after 40; inject 0x41 0x401A88 21 0x18; after 40
drain; ctrl 0x1; after 1500
puts "   leftover pair planted: raw_static=[raw_static 100] dirty_count=[dirty_count 200] live=[livestr [live]]"
set d [run "trial on a dirty device" VOID 0x401B84 30 0x10]
puts "   (reprogramming to clear the pair)"; board_up; after 2500
set d [run "same trial after reprogram" PASS 0x401B84 30 0x10]
puts "   reprog flag on that row: [dict get $d reprog]"
puts "--- stage 7c: VOID by a stale host read path (mrd forced to repeat its last word)"
rename mrd ::mrd_real
proc mrd args { if {![info exists ::STALE]} { set ::STALE [::mrd_real {*}$args] }; return $::STALE }
set d [run "stale reads" VOID 0x401A85 22 0x20]
rename mrd {}; rename ::mrd_real mrd; unset -nocomplain ::STALE
ctrl 0x1; after 500; drain
puts "   after restoring the read path: axi={[axi_sane]} clean=[raw_static 100] scan=[scan_rate 30]"
if {![raw_static 100]} { board_up; after 2500 }

puts "--- stage 8: column ends - captured FAR for the last two minors (under HOLD, one frame at a time)"
# Rev. 1.17b: env VLV_COLEND replaces the list (positions are placement-specific: check them with
# selfupset_ebd.py --query; row-end predictions measured 2026-11-24: 0x..1BA8 -> 0x..1BA9 (FAR holds),
# 0x001BA9 -> 0x400000, 0x401BA9 -> 0x800000)
set COLEND {0x401AA2 18 0x00200000 0x401B00  0x401AA3 20 0x8 0x401B01  0x400DA2 17 0x00002000 0x400E00  0x400DA3 20 0x8 0x400E01
                      0x001AA3 31 0x2 0x001B01  0x401B1D 35 0x00004000 0x401B81  0x401BA8 21 0x100 -1  0x401BA9 21 0x100 -1  0x001BA8 21 0x100 -1  0x001BA9 21 0x100 -1}
if {[info exists ::env(VLV_COLEND)]} { set COLEND $::env(VLV_COLEND) }
foreach {F W M pred} $COLEND {
  drain; ctrl 0x41; after 40
  set r0 [raw_now]; inject 0x41 $F $W $M; set rj [rejflags]
  set caps {}; foreach c [collect 300] { lappend caps [format 0x%06X $c] }
  set dr [d32 [raw_now] $r0]
  drain; ctrl 0x1; after 300
  puts [format "COLEND far=%s rej=%d raw+%d captured={%s} predicted=%s (far+2=0x%06X) clean_after=%d" $F $rj $dr $caps $pred [expr {$F+2}] [raw_static 60]]
  if {![raw_static 60]} { puts "   not clean - reprogramming"; board_up; after 2500 }
}
puts "--- stage 9: counters"
set u0 [us_now]; set f0 [frames_now]; after 500; set u1 [us_now]; set f1 [frames_now]
set fps [expr {double([d32 $f1 $f0]) / [d32 $u1 $u0]}]
puts [format "SCAN frames_ctr %.4f frames/us -> %d frames in %.1f us (one pass = %.3f ms)" $fps $::VL(frames_per_pass) [expr {$::VL(frames_per_pass) / $fps}] [expr {$::VL(frames_per_pass) / $fps / 1000.0}]]
set set_ {{0x401A84 20 0x8} {0x401B84 30 0x10} {0x001B04 20 0x8} {0x401A87 24 0x80}}
drain; ctrl 0x41; after 40
puts "DIRTYCOUNT k=0: [dirty_count 200]"
set k 0
foreach u $set_ { incr k; inject 0x41 {*}$u; after 40; puts "DIRTYCOUNT k=$k planted under HOLD: {estimate raw frames} = [dirty_count 300]" }
drain; ctrl 0x1; after 800
puts "DIRTYCOUNT after release: [dirty_count 200] clean=[raw_static 100]"
puts "--- timed injection (guard-refused re-Start)"
foreach F {0x401A84 0x001B04 0x401B84} { set d [run "timed $F" PASS $F 20 0x8 -timed 1]; puts "   hw_scan_us=[dict get $d hw_scan_us] hw_cor_us=[dict get $d hw_cor_us] timed_rej=$::VL(timed_rej)" }
puts ""
puts "=== VL_VALIDATE: $ntot checks, $nbad BAD; board_ups=$::VL(nboard_up) jtag_recoveries=$::VL(njtag) ==="
puts "final: axi={[axi_sane]} clean=[raw_static 100] scan=[scan_rate 30] [recword] [livestr [live]]"
