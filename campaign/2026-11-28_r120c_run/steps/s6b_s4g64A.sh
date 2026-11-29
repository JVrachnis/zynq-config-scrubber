#!/usr/bin/env bash
# S6b: stratified list A on r120c_s4g64 (lists/campaign_vectors_r120c_s4g64.tcl, generated from the s4g64 archive; the
# 96-bank golden-store variant, TEST_MODE 1), fabric canary ON (default canary_hw 0), campaign_v3 ... 1 1; then canary
# off + whole-device JTAG readback (attach) vs bitstream/r120c_s4g64.bit under its .msk.
# The canary bit 0x401B81 w65 b15 was picked on r120c_test; if lib.tcl reports it refused / not working on this
# placement the block still runs (canary rows read '-'), and the supervisor notes it.
# Resumable: continues after the last VL row already logged.
. "$(dirname "$0")/common.sh"
VEC=$L/campaign_vectors_r120c_s4g64.tcl; NROWS=$(grep -c "^  {" "$VEC")
n=$(last_idx VL S6b_01_stratA_r120c_s4g64*.log)
if [ "$n" -lt "$NROWS" ]; then
  TMO=2700 $F run S6b_01_stratA_r120c_s4g64_from$((n + 1))$A r120c_s4g64 campaign_v3.tcl 400 r120c_s4g64A $((n + 1)) "$VEC" 1 1; echo "campaign rc=$?"
fi
n=$(last_idx VL S6b_01_stratA_r120c_s4g64*.log)
[ "$n" -ge "$NROWS" ] || { echo "S6b incomplete: $n of $NROWS rows"; exit 1; }
v=$(voidpct S6b_01_stratA_r120c_s4g64*.log); [ "$v" -gt 5 ] && P "ATTENTION S6b VOID $v % > 5 % (load $(load))"
rbcheck S6b_02_rb_after_stratA_r120c_s4g64$A r120c_s4g64 -; jr=$?
echo "S6b complete: $n rows on r120c_s4g64, VOID $v %; JTAG rc=$jr (0 clean, 1 residual bits, 2 no readback)"
