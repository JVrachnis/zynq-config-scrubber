#!/bin/bash
# run_audit.sh <variant> <scen> [S] [G] [stop] [extra ghdl -g options...]
#
#   variant : base      - RTL exactly as in the working tree
#             fixB      - + one line: start_calc cleared on the end_frame_addr exit
#             skipfast  - skip timer shortened to 2^14 cycles (simulation speed only)
#             skipfast_fixB
#   scen    : see audit_stim.vhd
#
# Nothing in the repository is modified: RTL is copied to a scratch directory,
# variant patches are applied to the copy, the bench is generated there.
# Full log: $SCRATCH/<variant>/scen<scen>_S<S>G<G>.log ; AUDIT lines go to stdout.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
SCRATCH="${SCRATCH:-/tmp/claude-1000/rtl_audit/runs}"
V=${1:?variant}; SCEN=${2:?scenario}; S=${3:-2}; G=${4:-64}; STOP=${5:-40ms}; shift 5 2>/dev/null || shift $#
D="$SCRATCH/$V"
if [ ! -f "$D/.built" ] || [ "$HERE/audit_stim.vhd" -nt "$D/.built" ] || [ "$HERE/gen_audit_tb.py" -nt "$D/.built" ]; then
  rm -rf "$D"; mkdir -p "$D/work" "$D/unisim"
  cp -r "$REPO/rtl" "$D/rtl"
  cp "$REPO/sim/injector_tb/unisim_stub.vhd" "$D/"
  case "$V" in *fixB*)
    python3 - "$D/rtl/modules/parity_calculator/parity_calculator.vhd" <<'EOF'
import sys
p=sys.argv[1]; s=open(p).read()
old="""          parity_calc_done        <= '1';
          pmem_word_read          <= '0';
        elsif initialized = '1' and pass_frames"""
new="""          parity_calc_done        <= '1';
          start_calc              <= '0';   -- AUDIT fixB
          pmem_word_read          <= '0';
        elsif initialized = '1' and pass_frames"""
assert s.count(old)==1; open(p,'w').write(s.replace(old,new))
EOF
  ;; esac
  case "$V" in *skipfast*)
    python3 - "$D/rtl/v1.8/scrubber_ip.vhd" <<'EOF'
import sys
p=sys.argv[1]; s=open(p).read()
old="skip_timer      <= (others=>'1');"
assert s.count(old)==1; open(p,'w').write(s.replace(old,"skip_timer      <= to_unsigned(16383, 29);  -- AUDIT skipfast"))
EOF
  ;; esac
  python3 "$HERE/gen_audit_tb.py" "$REPO/sim/core_tb/core_tb.vhd" "$D/audit_tb.vhd" >/dev/null
  cd "$D"; R=rtl
  FLAGS="--std=08 -fsynopsys -frelaxed --work=work --workdir=work -Punisim"
  ghdl -a --std=08 -fsynopsys --work=unisim --workdir=unisim unisim_stub.vhd
  ghdl -a $FLAGS $R/v1.8/log2_pkg.vhd $R/v1.8/icape_common.vhd $R/v1.8/scrubber_ip_pkg.vhd $R/v1.8/device_geometry_pkg.vhd \
    $R/modules/mem_blocks/dualportmem.vhd $R/modules/mem_blocks/pchk_dualportmem.vhd $R/modules/mem_blocks/fwft_fifo.vhd \
    $R/modules/icap_controller/icap_controller.vhd $R/modules/icap_arbiter/icap_arbiter.vhd \
    $R/modules/golden_parity_mem/golden_parity_mem.vhd $R/modules/calc_parity_mem/calc_parity_mem.vhd \
    $R/modules/parity_calculator/parity_calculator.vhd $R/modules/syndrome_handler/syndrome_handler.vhd \
    $R/modules/edc_algorithm/calc_mem_read_arbiter.vhd $R/modules/edc_algorithm/algorithm_icap_if.vhd \
    $R/modules/edc_algorithm/algorithm_state_machine.vhd $R/modules/edc_algorithm/edc_algorithm.vhd \
    $R/modules/fault_injection/fault_Injection.vhd $R/v1.8/scrubber_ip.vhd audit_tb.vhd 2>/dev/null
  ghdl -e $FLAGS audit_tb 2>/dev/null
  touch "$D/.built"
fi
cd "$D"
FLAGS="--std=08 -fsynopsys -frelaxed --work=work --workdir=work -Punisim"
LOG="$D/scen${SCEN}_S${S}G${G}.log"
ghdl -r $FLAGS audit_tb -gSCEN=$SCEN -gS_TB=$S -gG_TB=$G "$@" --stop-time=$STOP > "$LOG" 2>&1 || true
echo "### variant=$V scen=$SCEN S=$S G=$G  (log: $LOG)"
grep -aE "AUDIT (RESULT|RATE|VIOLATION)|SCENARIO DONE|failure|error" "$LOG" \
  | sed -E 's/^.*\(report note\): //; s/^.*\(assertion failure\): /ASSERT: /' | awk '!seen[$0]++' | head -${LINES_MAX:-40}
echo "    commits: $(grep -ac 'AUDIT COMMIT' "$LOG")  violations: $(grep -ac 'AUDIT VIOLATION' "$LOG")"
