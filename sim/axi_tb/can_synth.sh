#!/bin/bash
# Rev. 1.19b - scrubber_canary on its own: VHDL-93 analysis, ghdl --synth with
# the PRODUCTION generics, latch check, flip-flop count of the unoptimised
# netlist (method of sim/core_tb/wd_synth.sh).
#   ./can_synth.sh  [OUT=/some/dir]   (default: ./synth)
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"; R="$HERE/../../rtl"
OUT="${OUT:-$HERE/synth}"; mkdir -p "$OUT"; cd "$OUT"
echo "== ghdl -a --std=93 scrubber_canary.vhd"
ghdl -a --std=93 --workdir=. "$R/modules/canary/scrubber_canary.vhd"
echo "   clean"
ghdl --synth --std=93 --workdir=. --out=verilog ${GEN:-} scrubber_canary > can.v 2> synth.log || { cat synth.log; exit 1; }
grep -ai "latch\|warning\|error" synth.log | grep -av "unhandled attribute" || echo "   no latch, no warning (unhandled-attribute notes for DONT_TOUCH aside)"
python3 - <<'EOF'
import re
v=open('can.v').read()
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
for n,w in sorted(((n,w) for n,w in regs.items() if n in seq), key=lambda x:-x[1])[:12]:
    print("     %4d  %s" % (w, n))
EOF
