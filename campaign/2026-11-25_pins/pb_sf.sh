#!/usr/bin/env bash
# 4b(ii): find one WD_UNRECOVERABLE bit of this placement (quick screen of the hamming2-state candidates, stall window
# 13 s, stop after 5 stalls), then pins_sf.tcl on it (SELF_FAULT on EMIO bit 1: same event as CAPFLAGS b14, latched, ack),
# then reprogram + JTAG baseline.
cd "$(dirname "$0")"; F=./fl.sh; L=$PWD/lists; B=${1:-r118e_test}
cand=$(grep '^0x' $L/wd_candidates_hamming2_$B.txt | awk '{print $1, $2, $3}' | tr '\n' ' ')
echo "PB start $(date '+%F %T') $(uptime)"
WDS_WIN=13000 TMO=480 $F run PB_02_wd_screen_$B $B wd_screen.tcl 5 $cand; echo "PB_02 rc=$? $(date '+%T') $(grep -a '^SCREEN done' PB_02_wd_screen_$B.log)"
grep -a '^SCR .* STALL ' PB_02_wd_screen_$B.log | cut -c1-200
bit=$(grep -a '^SCR .* STALL .*wd+3 .*unrec=1 .*axi={}' PB_02_wd_screen_$B.log | head -1 | awk '{print $3, substr($4, 2), substr($5, 2)}')
if [ -n "$bit" ]; then echo "WD_UNRECOVERABLE bit: $bit"; echo "$bit" > $L/wd_unrec_bit_$B.txt
  TMO=200 $F run PB_03_pins_sf_$B $B $PWD/pins_sf.tcl $bit; echo "PB_03 rc=$? $(date '+%T') $(uptime)"
  $F rb PB_04_rb_after_sf_$B $B; echo "PB_04 rc=$?"
else echo "no WD_UNRECOVERABLE bit among the candidates screened"; fi
echo "PB done $(date '+%F %T') $(uptime)"
