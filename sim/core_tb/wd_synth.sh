#!/bin/bash
# Rev. 1.18 - the watchdog of scrubber_ip.vhd on its own, for a VHDL-93 check
# and a flip-flop count (scrubber_ip as a whole cannot be analysed with
# --std=93: its sub-units use std_logic_arith overloads GHDL rejects there,
# see FIX1_NOTES). The watchdog declarations and statements are CUT OUT of
# scrubber_ip.vhd (between fixed marker lines) and wrapped in an entity whose
# ports are the signals they read and drive; nothing is retyped.
#   ./wd_synth.sh                 analyse (--std=93), synthesise (ghdl --synth), count
#   OUT=/some/dir ./wd_synth.sh   (default /tmp/wd_synth)
#   GEN="-gtmr_enable=false" ./wd_synth.sh
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"; R="$HERE/../../rtl"
OUT="${OUT:-/tmp/wd_synth}"; mkdir -p "$OUT"; cd "$OUT"
IP="$R/v1.8/scrubber_ip.vhd"
a=$(grep -n '^function wd_bits' "$IP" | cut -d: -f1)
b=$(grep -n '^signal inj_revoke' "$IP" | cut -d: -f1)
c=$(grep -n '^-- sim_wd_fault(8)/(9) default' "$IP" | cut -d: -f1)
d=$(grep -n '^pass_count <= std_logic_vector(pass_cnt);' "$IP" | cut -d: -f1)
[ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ -n "$d" ] || { echo "wd_synth.sh: marker lines not found"; exit 2; }
{
cat <<'EOF'
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.scrubber_ip_pkg.all;
entity wd_only is
  generic (wd_timeout_cycles : integer := wd_timeout_cycles_c;
           wd_abs_factor     : integer := wd_abs_factor_c;
           wd_max_fires      : integer := wd_max_fires_c;
           tmr_enable        : boolean := true);
  port (clk, reset, enable, test_freeze, pcd_in, sh_busy, scan_wrap, self_fault_ack, inject_request : in std_logic;
        icap_arb_request, icap_arb_grant : in std_logic_vector(2 downto 0);
        alg_dbg          : in std_logic_vector(7 downto 0);
        sim_wd_near      : in std_logic := '0';
        sim_wd_fault     : in std_logic_vector(9 downto 0) := (others => '0');
        wd_rst_o, wd_inhibit_o, wd_unrecoverable : out std_logic;
        wd_fires_o       : out std_logic_vector(7 downto 0);
        pass_count       : out std_logic_vector(3 downto 0);
        wd_dbg           : out std_logic_vector(8 downto 0));
end entity;
architecture cut of wd_only is
signal wd_rst : std_logic;
signal parity_calc_done : std_logic;
EOF
sed -n "${a},${b}p" "$IP"
echo "begin"
echo "pcd_raw <= pcd_in; wd_rst_o <= wd_rst; wd_inhibit_o <= wd_inhibit; wd_fires_o <= std_logic_vector(to_unsigned(wd_fires, 8));"
sed -n "${c},${d}p" "$IP"
echo "end architecture;"
} > wd_only.vhd
rm -f work-obj93.cf
ghdl -a --std=93 --workdir=. "$R/v1.8/log2_pkg.vhd" "$R/v1.8/scrubber_ip_pkg.vhd" 2>&1 | grep -a "error" || true
echo "== ghdl -a --std=93 wd_only.vhd (lines $a-$b and $c-$d of scrubber_ip.vhd)"
ghdl -a --std=93 --workdir=. wd_only.vhd
echo "   clean"
echo "== ghdl --synth --std=93 ${GEN:-}"
ghdl --synth --std=93 --workdir=. --out=verilog ${GEN:-} wd_only > wd_only.v 2> synth.log || { cat synth.log; exit 1; }
grep -ai "latch\|warning\|error" synth.log | grep -av "unhandled attribute" || echo "   no latch, no warning (unhandled-attribute notes for DONT_TOUCH aside)"
python3 - <<'EOF'
import re
v=open('wd_only.v').read()
ff=0; names=[]
# registers: every 'reg' that is assigned in an always @(posedge ...) block
regs={}
for m in re.finditer(r'^\s*reg\s*(\[(\d+):(\d+)\])?\s*([A-Za-z_0-9\\\[\]\.]+)\s*(=[^;]*)?;', v, re.M):
    w = 1 if m.group(2) is None else abs(int(m.group(2))-int(m.group(3)))+1
    regs[m.group(4)] = w
seq=set()
for blk in re.finditer(r'always @\(posedge [^)]*\)(.*?)(?=\n\s*always|\n\s*assign|\nendmodule)', v, re.S):
    for m in re.finditer(r'([A-Za-z_0-9\\\[\]\.]+)\s*<=', blk.group(1)):
        seq.add(m.group(1))
ff=sum(w for n,w in regs.items() if n in seq)
print("   flip-flops in the unoptimised ghdl netlist: %d (in %d registers)" % (ff, len([n for n in regs if n in seq])))
EOF
