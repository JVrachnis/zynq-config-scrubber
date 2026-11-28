# sem_calibrate.tcl <vecfile> [n=8] [program 0|1]   (xsdb; env HBIT=SEM bitstream)   - Friday step F1
# Confirms the UNVERIFIED command encodings / injection layout of sem_lib.tcl ON SILICON:
#   for n single-bit rows of the (SEM-converted) list, chosen so word, bit, minor, column, half all vary,
#   inject in Idle, enter Observation, and require SEM's OWN report to name exactly (FAR, word, bit).
# The independent landing proof is the held JTAG readback (sem_rb_event_cycle.sh held, same rows) - PLAN §6 F1.
# All OK -> appends "<bit sha256> layout=<SEM_LAYOUT>" to harness/calib_ok.txt. Any mismatch: prints SEM's raw
# report so the layout (env SEM_LAYOUT) / report parser can be corrected, and writes nothing.
connect
source [file join [file dirname [file normalize [info script]]] sem_lib.tcl]
lassign $argv vecf n prog
if {$n eq ""} { set n 8 }; if {$prog eq ""} { set prog 1 }
source $vecf
if {$prog} { board_up } else { sem_attach }
puts "# calibrate bit=$BIT layout={$::SEM_LAYOUT} cmds=[array get ::SEM_CMD]"
# smoke: idle/observe round trip and a sham trial (no strobe) must give no correction
puts "idle=[sem_idle] status=[ststr] ; observe=[sem_observe] status=[ststr]"
set d [sem_trial {} -arm sham]; puts "sham: [dict get $d verdict] ncorr=[dict get $d ncorr] mon=[dict get $d mon]"
set pick {}; array set seen {}
foreach v $VEC { lassign $v F W M kind
  if {$kind ni {single colend}} continue
  set F [expr {$F}]; set M [expr {$M}]; set b 0; while {!(($M >> $b) & 1)} { incr b }
  set key "[expr {$W % 4}],[expr {$b % 4}],[expr {($F>>22)&1}]"
  if {[info exists seen($key)]} continue; set seen($key) 1
  lappend pick [list $F $W $b]; if {[llength $pick] >= $n} break }
set ok 0
foreach p $pick { lassign $p F W b
  set d [sem_trial [list [list $F $W [expr {1 << $b}]]] -arm inj]
  set want [list [format 0x%06X $F] $W $b]
  set cl [dict get $d claims]
  set hit [expr {[lsearch -exact $cl $want] >= 0}]
  incr ok $hit
  puts [format "CALIB %s far=0x%06X word=%d bit=%d verdict=%s claims={%s} det_us=%s corr_us=%s" \
    [expr {$hit ? "OK" : "MISMATCH"}] $F $W $b [dict get $d verdict] $cl [dict get $d det_us] [dict get $d corr_us]]
  if {!$hit} { puts "  raw monitor: [dict get $d mon]" }
  if {[dict get $d verdict] in {UNCORRECTABLE HUNG}} { board_up } }
puts "CALIB SUMMARY $ok/[llength $pick]"
if {$ok == [llength $pick] && $ok > 0} {
  set f [open $::SEMH/harness/calib_ok.txt a]
  puts $f "[lindex [exec sha256sum $BIT] 0] addrmode=$::SEM_ADDRMODE layout={$::SEM_LAYOUT} [clock format [clock seconds]] rows=$ok"; close $f
  puts "calib_ok written" }
