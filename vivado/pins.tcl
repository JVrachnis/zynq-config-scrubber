# pins.tcl - the two supervisor pins read from the PS side, over JTAG (2026-11-25, builds r118e_*).
# Source AFTER lib.tcl (uses its mrd / mwr with DAP recovery). Nothing here touches the scrubber's AXI slave
# (0x43C0_0000): only PS hard registers. This emulates a PS supervisor before there is software on the ARM.
#
#   EMIO GPIO = bank 2 of the PS GPIO controller (UG585 ch. 14, register map B.19), base 0xE000A000
#     DATA_2_RO    +0x068  pin levels            bit 0 = HEARTBEAT   bit 1 = SELF_FAULT
#     DIRM_2/OEN_2 +0x284 / +0x288               0 after reset = inputs: nothing to set up
#     INT_DIS_2    +0x294  mask (no interrupt is taken; the status register latches all the same)
#     INT_STAT_2   +0x298  event latch, write 1 to clear
#     INT_TYPE_2   +0x29C  1 = edge   INT_POLARITY_2 +0x2A0   INT_ANY_2 +0x2A4  1 = both edges
#   GPIO clock: APER_CLK_CTRL 0xF800012C bit 22 (already 1 from ps7_init: 0x01EC044D; checked, set if not,
#     after SLCR unlock 0xF8000008 = 0xDF0D).
#   TTC0 counter 0 (base 0xF8001000) with the external clock = HEARTBEAT (EMIO): CLK_CNTRL +0x00 = 0x20 (C_Src),
#     CNT_CNTRL +0x0C = 0x30 then 0x20 (reset, run, waveform off), CNT_VALUE +0x18 (16 bit): one count per rising
#     edge of HEARTBEAT = one per TWO passes.
#
# procs: pins_init  pins_raw  pins_hb  pins_sf  pins_sample N  pins_alive ?T_ms? ?minN?  pins_edge ?ms?  pins_ttc
set ::PINS(gpio) 0xE000A000
set ::PINS(ttc)  0xF8001000
set ::PINS(T)    100      ;# ms without both heartbeat levels = "not alive" (30 pass periods)
set ::PINS(minN) 16       ;# ... and at least this many samples in that time (a stalled host must not alarm)
proc pins_rd {off} { return [mrd -force -value [expr {$::PINS(gpio) + $off}]] }
proc pins_wr {off v} { mwr -force [expr {$::PINS(gpio) + $off}] $v }
# one-time setup after every (re)program + ps7_init. Returns a short status string.
proc pins_init {} {
  set a [mrd -force -value 0xF800012C]; set fix 0
  if {!($a & 0x400000)} { mwr -force 0xF8000008 0xDF0D; mwr -force 0xF800012C [expr {$a | 0x400000}]; mwr -force 0xF8000004 0x767B; set fix 1 }
  pins_wr 0x294 0x3                                   ;# both pins masked: no IRQ from the GPIO controller
  pins_wr 0x29C [expr {[pins_rd 0x29C] | 0x1}]        ;# bit 0 edge sensitive
  pins_wr 0x2A4 [expr {[pins_rd 0x2A4] | 0x1}]        ;# ... on both edges
  pins_wr 0x298 0x3                                   ;# clear the latches
  set ::PINS(ttc_ok) 0
  catch { mwr -force $::PINS(ttc) 0x20; mwr -force [expr {$::PINS(ttc) + 0x0C}] 0x30; mwr -force [expr {$::PINS(ttc) + 0x0C}] 0x20; set ::PINS(ttc_ok) 1 }
  return "aper=[format 0x%08X $a] gpio_clk_fixed=$fix dirm2=[format 0x%X [pins_rd 0x284]] ttc=$::PINS(ttc_ok)" }
proc pins_raw {} { return [expr {[pins_rd 0x68] & 3}] }
proc pins_hb {}  { return [expr {[pins_raw] & 1}] }
proc pins_sf {}  { return [expr {([pins_raw] >> 1) & 1}] }
# N reads as fast as the link allows. dict: n hb0 hb1 (counts of each level) trans (level changes between consecutive
# reads) sf (1 if SELF_FAULT was ever 1) sfn (reads with it 1) ms
proc pins_sample {N} { set c0 0; set c1 0; set tr 0; set sfn 0; set last -1; set t [clock milliseconds]
  for {set i 0} {$i < $N} {incr i} { set v [pins_raw]; set h [expr {$v & 1}]
    if {$h} { incr c1 } else { incr c0 }; if {$last >= 0 && $h != $last} { incr tr }; set last $h
    if {$v & 2} { incr sfn } }
  return [dict create n $N hb0 $c0 hb1 $c1 trans $tr sf [expr {$sfn > 0}] sfn $sfn ms [expr {[clock milliseconds] - $t}]] }
# heartbeat alive = both levels seen. Returns as soon as they are (a few ms on a healthy board); returns 0 only after
# T ms AND minN samples all at one level. ::PINS(last) = {alive n ms sf}: sf = SELF_FAULT seen 1 in any of the reads.
proc pins_alive {{T ""} {minN ""}} { if {$T eq ""} { set T $::PINS(T) }; if {$minN eq ""} { set minN $::PINS(minN) }
  set t [clock milliseconds]; set seen 0; set n 0; set sf 0
  while 1 { set v [pins_raw]; incr n; set seen [expr {$seen | (1 << ($v & 1))}]; if {$v & 2} { set sf 1 }
    if {$seen == 3} { set ::PINS(last) [list 1 $n [expr {[clock milliseconds] - $t}] $sf]; return 1 }
    if {$n >= $minN && [clock milliseconds] - $t >= $T} break }
  set ::PINS(last) [list 0 $n [expr {[clock milliseconds] - $t}] $sf]; return 0 }
# edge latch of the GPIO controller: clear, wait ms, read. 1 = at least one HEARTBEAT edge in the window. This is
# what a SLOW PS tick can use (it needs no fast sampling): clear-and-test once per tick.
proc pins_edge {{ms 10}} { pins_wr 0x298 0x1; after $ms; return [expr {[pins_rd 0x298] & 1}] }
proc pins_edge_get {} { set v [expr {[pins_rd 0x298] & 1}]; pins_wr 0x298 0x1; return $v }   ;# test-and-clear (since the last call)
# TTC0 counter 0 = rising edges of HEARTBEAT (16 bit). -1 if the TTC was not set up.
proc pins_ttc {} { if {!$::PINS(ttc_ok)} { return -1 }; return [expr {[mrd -force -value [expr {$::PINS(ttc) + 0x18}]] & 0xFFFF}] }
proc pins_ttc_rate {{ms 200}} { set a [pins_ttc]; set t [clock milliseconds]; after $ms; set b [pins_ttc]
  set dt [expr {[clock milliseconds] - $t}]; return [list [expr {($b - $a) & 0xFFFF}] $dt] }
# --- the pins-only supervisor decision (pure function of pin reads; unit-tested offline in pins_selftest.tcl) ------
# pins_check -> {alarm hb_alive sf}: alarm = "SF" if SELF_FAULT reads 1 twice, "HB" if the heartbeat is not alive
# for T ms, "" if neither. SELF_FAULT has priority in the name when both hold ("SF+HB").
proc pins_check {{T ""}} { set a [pins_alive $T]; set sf [lindex $::PINS(last) 3]
  if {!$sf} { set sf [pins_sf] }
  if {$sf} { set sf [pins_sf] }                        ;# sticky flag: a second read must agree
  set al [join [concat [expr {$sf ? "SF" : ""}] [expr {$a ? "" : "HB"}]] +]
  return [list $al $a $sf] }
