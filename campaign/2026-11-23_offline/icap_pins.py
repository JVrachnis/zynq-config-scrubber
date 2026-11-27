#!/usr/bin/env python3
"""icap_pins.py <build>: driver of every ICAP_X0Y1 input pin and sinks of its outputs, traced in the bitstream;
for s4g64 the driver cells are named from the checkpoint dump (cells.txt)."""
import sys, re, collections
from report import db, G, realpin, Tracer
b = sys.argv[1]; T = Tracer(b, G, db)
cells = collections.defaultdict(list)
if b == "s4g64":
    for l in open("/tmp/offline_1123/s4/cells.txt"):
        p = l.split()
        if len(p) >= 4: cells[p[2]].append((p[3].split(".")[-1], p[0].replace("scrubber_injection_i/scrubber_wrapper_0/inst/", "")))
def cellof(pin):
    site, o = pin.split("/")
    want = {"Q": "FF", "MUX": "5FF"}.get(o[1:], None)
    c = [n for bel, n in cells.get(site, []) if (want and bel == o[0] + want) or (not want and bel.startswith(o[0]) and "LUT" in bel)]
    return c
cfg = "CFG_CENTER_MID_X67Y32"; rows = []
for w, sp in sorted(G.sitepins["CFG_CENTER_MID"].items(), key=lambda kv: kv[1]):
    if not sp.startswith("ICAP_X0Y1/"): continue
    s, k, p, _ = T.net_of(cfg, w); me = realpin(f"{cfg}:{sp}")
    s = [realpin(x) for x in s]; k = [realpin(x) for x in k if realpin(x) != me]
    if me in s: rows.append(f"   OUT {me:16} -> {k[:4]}")
    else:
        cols = sorted({re.match(r"(INT_[LR]_X\d+)", x).group(1) for x in p})
        rows.append(f"   IN  {me:16} <- {s or 'constant / clock network'} {[cellof(x) for x in s] if cells else ''} via {cols}")
print(f"## {b}: ICAP_X0Y1 pins")
print("\n".join(r for r in rows if " IN " in r))
print("\n".join([r for r in rows if "OUT" in r][:6]))
