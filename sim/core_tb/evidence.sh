#!/bin/bash
# Rev. 1.17 - before/after evidence for the 2026-11-23 audit fixes.
# Copies rtl/ and sim/ to a scratch directory, puts ONE defect back (or one old
# bench stimulus), and runs the section of core_tb.vhd that is meant to catch
# it. The worktree itself is never edited. Expected result of every variant:
# the bench FAILS, with the line quoted in FIX1_NOTES.md.
#
# Usage:  ./evidence.sh <variant> [S] [ghdl -g options...]     one variant
#         ./evidence.sh list
#         EVDIR=/some/dir ./evidence.sh ...                    (default /tmp/fix1_ev)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
EVDIR="${EVDIR:-/tmp/fix1_ev}"
V="${1:-list}"; shift || true
S=""; case "${1:-}" in [0-9]*) S="$1"; shift ;; esac
if [ "$V" = list ]; then
  sed -n 's/^  \([a-z0-9_]*\))  *# \(.*\)$/\1\t\2/p' "$0"; exit 0
fi
D="$EVDIR/$V${S:+_S$S}"
rm -rf "$D"; mkdir -p "$D/sim"
cp -r "$ROOT/rtl" "$D/rtl"
cp -r "$HERE" "$D/sim/core_tb"; rm -rf "$D/sim/core_tb/work" "$D/sim/core_tb/core_tb" "$D/sim/core_tb"/*.o
mkdir -p "$D/sim/injector_tb"; cp "$ROOT/sim/injector_tb/unisim_stub.vhd" "$D/sim/injector_tb/"
IP="$D/rtl/v1.8/scrubber_ip.vhd"
PC="$D/rtl/modules/parity_calculator/parity_calculator.vhd"
TB="$D/sim/core_tb/core_tb.vhd"
sub() {  # sub <file> <python regex> <replacement> : exactly-one-or-more match required
  python3 - "$1" "$2" "$3" <<'EOF' || { echo "evidence.sh: patch did not apply: $2"; exit 3; }
import re,sys
p,a,b=sys.argv[1:4]
s=open(p,encoding='latin-1').read()
n,c=re.subn(a,b,s,flags=re.S)
if c==0: sys.exit(1)
open(p,'w',encoding='latin-1').write(n)
EOF
}
old_range() {  # D7 back: calculator and handler get end_frame_addr as it comes, FAR-output compare
  sub "$IP" 'end_frame_addr\s+=> scan_end_excl,' 'end_frame_addr => end_frame_addr,'
  sub "$IP" 'end_frame_addr\s+=> scan_last_addr,' 'end_frame_addr => end_frame_addr,'
  sub "$PC" 'locked_far = end_frame_addr[^\n]*\n\s+and \(initialized = .0. or pass_frames = conv_std_logic_vector\(0,20\)\) then' 'next_far = end_frame_addr then'
  sub "$PC" 'icap_grant,locked_far,end_frame_addr' 'icap_grant,next_far,locked_far,end_frame_addr'
}
no_d1() {      # D1 back: the three start_calc / phase hunks out
  sub "$PC" '(next_far_group_change <= .0.;   -- 2026: consume/clear the sticky flag.*?)start_calc      <= .0.;' '\1'
  sub "$PC" '(start_calc<=.1.;.*?)calc_word_rd_addr_i <= \(others => .0.\);' '\1'
  sub "$PC" '(parity_calc_done        <= .1.;\s+-- Rev. 1.17 \(audit D1\).*?)start_calc              <= .0.;' '\1'
}
r120_inj_cont() {    # Rev. 1.20 inj: continuous request/grant (cleared when the request drops)
  sub "$IP" "if scan_wrap = '1' then\n            inj_cnt <= \(others => '0'\); inj_tc <= '0';\n          elsif wd_inj = '1' and inj_tc = '0' then" "if wd_inj = '0' or scan_wrap = '1' then\n            inj_cnt <= (others => '0'); inj_tc <= '0';\n          elsif inj_tc = '0' then"
}
r120_scan_clear() {  # Rev. 1.20 scan / ep: cleared by any injector request or grant
  sub "$IP" "if prog = '1' then\n            ep_cnt" "if wd_inj = '1' or prog = '1' then\n            ep_cnt"
  sub "$IP" "if wd_epis = '1' or prog = '1' then\n            scan_cnt" "if wd_inj = '1' or wd_epis = '1' or prog = '1' then\n            scan_cnt"
}
case "$V" in
  none)        # control: no defect put back (must PASS)
    ;;
  d9_range)    # D9: counter width back to 24 bits -> elaboration assertion (Rev. 1.18 code: wd_w_c)
    sub "$IP" 'constant wd_w_c\s+: integer := wd_bits\(wd_timeout_cycles - 1\);' 'constant wd_w_c : integer := 24;' ;;
  d9_noassert) # D9: 24-bit counters AND no assertion -> the bench watchdog check must fail by itself
    sub "$IP" 'constant wd_w_c\s+: integer := wd_bits\(wd_timeout_cycles - 1\);' 'constant wd_w_c : integer := 24;'
    sub "$IP" 'assert wd_timeout_cycles = 0\s+or \(wd_w_c <= 31' 'assert true or (wd_w_c <= 31' ;;
  d1)          # D1 (+ old range end, as audited): start_calc left set by the end_frame_addr exit
    old_range; no_d1 ;;
  d1_only)     # D1 hunks out, D7 range fix kept
    no_d1 ;;
  d7)          # D7: old range end (FAR-output compare, end_frame_addr as it comes), D1 fix kept
    old_range ;;
  d8)          # D8: mark-and-skip keyed on "issued a write" again
    sub "$IP" 'if ep_changed = .1. then' "if ep_had_write = '1' then" ;;
  d10)         # D10: an episode holds off the episode timer again (Rev. 1.18 code)
    sub "$IP" "elsif ep_tc = '0' then" "elsif wd_epis = '1' then ep_cnt <= (others => '0'); ep_n <= (others => '0'); ep_tc <= '0'; elsif ep_tc = '0' then" ;;
  wd_freeze)   # watchdog: test_freeze not a hold-off (as before Rev. 1.17)
    sub "$IP" " or enable = '0' or test_freeze = '1' or v_armed = '0' then" " or enable = '0' or v_armed = '0' then" ;;   # Rev. 1.20 pattern
  # ---- Rev. 1.18 watchdog hardening (sections 9..13; WD_NOTES.md) ----
  wd_pcd_level)      # (a) progress = the LEVEL of parity_calc_done again (Rev. 1.17)
    sub "$IP" 'prog  := parity_calc_done and not pcd_d;' 'prog  := parity_calc_done;' ;;
  wd_inj_unbounded)  # (b)(c) the injector holds off every timer again, without bound (Rev. 1.17)
    sub "$IP" "if scan_wrap = '1' then\n            abs_cnt" "if scan_wrap = '1' or wd_inj = '1' then\n            abs_cnt"   # Rev. 1.20 pattern
    sub "$IP" "if scan_wrap = '1' then\n            inj_cnt" "if true then\n            inj_cnt" ;;
  wd_inj_nohold)     # (b) the injector is no hold-off at all (the 2026-09-01 defect)
    sub "$IP" "elsif wd_inj_g = '1' then\n            null;" "elsif false then\n            null;"   # Rev. 1.20b pattern
    sub "$IP" "elsif wd_inj_g = '1' then\n            ep_btc <= ep_btc;" "elsif false then\n            ep_btc <= ep_btc;" ;;
  wd_no_revoke)      # (b2) a standing injector request is not revoked by a fire (soft reset does not reach it)
    sub "$IP" 'inject_request and not inj_revoke;' 'inject_request;' ;;
  wd_no_escalate)    # (e) no escalation: soft resets for ever (Rev. 1.17)
    sub "$IP" 'if wd_max_fires /= 0 and to_integer\(v_consec\) >= wd_max_fires then' 'if false then' ;;
  wd_no_inhibit)     # (e) wd_unrecoverable does not inhibit corrections
    sub "$IP" 'and \(not wd_inhibit\);' ';' ;;
  wd_pass_recovers)  # (e2) any completed pass counts as a recovery (instead of a completed sweep)
    sub "$IP" "if to_integer\(v_swc\) >= wd_recover_sweeps_c then\n            consec_n" "if prog = '1' then\n            consec_n" ;;   # Rev. 1.20 pattern
  wd_no_consec_clear) # (f) a completed sweep does not clear the consecutive-fire count
    sub "$IP" "if to_integer\(v_swc\) >= wd_recover_sweeps_c then\n            consec_n" "if false then\n            consec_n" ;;   # Rev. 1.20 pattern
  wd_no_heartbeat)   # (g) the sweep counter / heartbeat does not count
    sub "$IP" "elsif scan_wrap = '1' then\n      pass_cnt <= pass_cnt \+ 1;" "elsif false then\n      pass_cnt <= pass_cnt + 1;" ;;
  wd_no_vote)        # (h) voters bypassed: every vote returns replica 0
    sub "$IP" 'return \(a and b\) or \(a and c\) or \(b and c\);' 'return a;' ;;
  d8_freeze)   # mark-and-skip: episodes aborted by test_freeze count
    sub "$IP" "if hold_correction = '1' or test_freeze = '1' then\n(\s+fail_cnt)" "if hold_correction = '1' then\n\\1" ;;
  d8_hold)     # mark-and-skip: episodes aborted by hold_correction count
    sub "$IP" "if hold_correction = '1' or test_freeze = '1' then\n(\s+fail_cnt)" "if test_freeze = '1' then\n\\1" ;;
  tb_mid)      # bench (d): mid-correction stimulus (a) keyed on scrub_diag(4) again
    sub "$TB" 'wait_busy\("\(a\)"\);\s+wait_far\(30, "\(a\)"\);' "if scrub_diag(4) /= '1' then wait until scrub_diag(4) = '1' for 3 ms; end if;" ;;
  # ---- Rev. 1.20 (sections 16, 17; campaign/2026-11-27_rev120/README.md) ----
  r120_abs_prog)        # 16 (a) abs cleared by a pass-done edge again (Rev. 1.18/1.19)
    sub "$IP" "if scan_wrap = '1' then\n            abs_cnt" "if scan_wrap = '1' or prog = '1' then\n            abs_cnt" ;;
  r120_no_inj_bound)    # 16 (b) no inj timer: the injector hold-off bounded by abs only (Rev. 1.18/1.19)
    sub "$IP" "if scan_wrap = '1' then\n            inj_cnt" "if true then\n            inj_cnt" ;;
  r120_first_sweep)     # 16 (c) the first completed sweep forgives the fire count again (Rev. 1.18/1.19)
    sub "$IP" "if to_integer\(v_swc\) >= wd_recover_sweeps_c then\n            consec_n" "if scan_wrap = '1' then\n            consec_n" ;;
  r120_hs_notest)       # 17 (a) the test limit is ignored (Rev. 1.19: hit_storm_limit only)
    sub "$IP" "storm_lim <= hit_storm_test_limit when" "storm_lim <= hit_storm_limit when" ;;
  r120_hs_sweepwin)     # 17 (a) rejected rule: writes per sweep window (count cleared at EVERY sweep end)
    sub "$IP" "elsif scan_wrap = '1' and pass_dirty = '0' then" "elsif scan_wrap = '1' then" ;;
  # ---- Rev. 1.20b (section 18; campaign/2026-11-28_rev120b/README.md) ----
  r120b_r120)           # 18 (a)+(b) the Rev. 1.20 timers back: inj continuous, scan and ep cleared by any request/grant
    r120_inj_cont; r120_scan_clear ;;
  r120b_inj_cont)       # 18 (b) inj continuous again: cleared whenever the request drops (Rev. 1.20)
    r120_inj_cont ;;
  r120b_scan_clear)     # 18 (a) scan and ep cleared by any injector request/grant again (Rev. 1.20)
    r120_scan_clear ;;
  r120b_pause_req)      # 18 (a) scan and ep paused by a pending REQUEST too (not only by the grant)
    sub "$IP" "elsif wd_inj_g = '1' then\n            ep_btc" "elsif wd_inj = '1' then\n            ep_btc"
    sub "$IP" "elsif wd_inj_g = '1' then\n            null;" "elsif wd_inj = '1' then\n            null;" ;;
  r120b_inj_nosweep)    # 18 (c) inj not cleared by a completed sweep (accumulates until the soft reset)
    sub "$IP" "if scan_wrap = '1' then\n            inj_cnt" "if false then\n            inj_cnt" ;;
  *) echo "unknown variant $V (try: $0 list)"; exit 2 ;;
esac
cd "$D/sim/core_tb"
if [ -n "$S" ]; then sed -i -E "s/(constant S_TB\s+: integer := )[0-9]+/\1$S/" core_tb.vhd; fi
GEN="$*" TAIL=${TAIL:-12} bash build.sh > "$D/out.txt" 2>&1
rc=$?
echo "== variant $V${S:+ S=$S} $* : exit $rc"
grep -aE "FAIL|XFAIL|PASS: (D|last|no-progress|episode|16-frame|watchdog fired|\([a-h][0-9]?\))|bound check|assertion (error|failure)|error:|KNOWN|ALL CHECKS|section [0-9]+ passed|cannot" "$D/out.txt" | sed -E 's/^.*\((report note|assertion [a-z]+)\): //' | sort -u | head -${HEAD:-8}
exit $rc
