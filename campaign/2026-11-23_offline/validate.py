#!/usr/bin/env python3
"""Validate the bitstream decoder against Vivado on s4g64: INT pips decoded from night_s4g64.bit with the
prjxray database vs the pips Vivado reports for the routed nets of the same design (net_pips.txt)."""
import re
from bitdec import Db, load
db = Db(); fr = load("s4g64")
dec = set()
for t, d in db.tg.items():
    if d["type"] in ("INT_L", "INT_R"):
        for f in db.features(t, fr):
            _, dst, src = f.split("."); dec.add((t, src, dst))
viv = set(); bid = set()
for l in open("/tmp/offline_1123/s4/net_pips.txt"):
    m = re.match(r"P (INT_[LR]_X\d+Y\d+)/INT_[LR]\.(\w+)(->>|->|<<->>)(\w+)", l)
    if m:
        viv.add((m.group(1), m.group(2), m.group(4)))
        if m.group(3) == "<<->>": bid.add((m.group(1), m.group(4), m.group(2)))
ok = viv & dec; miss = viv - dec; miss2 = {x for x in miss if x not in bid and (x[0], x[2], x[1]) not in dec}
extra = dec - viv - bid
print(f"Vivado INT pips: {len(viv)}; decoded from bitstream: {len(dec)}; common: {len(ok)} ({100*len(ok)/len(viv):.2f}% of Vivado's)")
import collections
print("Vivado pips not decoded (by source wire class):", collections.Counter(re.sub(r"\d+", "", s) for _, s, _ in miss2).most_common(8))
print("decoded but not in Vivado's routed nets (by dst class):", collections.Counter(re.sub(r"\d+", "", d) for _, _, d in extra).most_common(8))
