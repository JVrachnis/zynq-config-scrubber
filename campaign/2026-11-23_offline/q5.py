#!/usr/bin/env python3
"""Q5 with a build-independent yardstick.  ebd_check.py shows that on INT frames Vivado's essential bits are
exactly 'every select bit of a routing mux that is used'.  That property can be decoded from any bitstream,
so for the supervisor trials of each build we classify INT-frame targets as used-mux / unused-mux in the
bitstream that was actually on the board, independent of which .ebd the target list was made from."""
import collections, sys
from bitdec import Db, load, far_fields
from list_analysis import RUNS, ROOT, kind
db = Db()
def used_mux(fr, cache, far, w, b):
    """True/False for bits that belong to a known INT mux, None otherwise"""
    res = None
    for name, ty, bus, rf, rb in db.locate(far, w, b):
        if ty not in ("INT_L", "INT_R"): continue
        fu = db.feats_using(ty, rf, rb, bus)
        if not fu: continue
        if name not in cache: cache[name] = {f.split(".")[1] for f in db.features(name, fr, bus)}
        res = any(f.split(".")[1] in cache[name] for f, _ in fu)
    return res
for build in ("test", "prod", "s4g64"):
    fr = load(build); cache = {}; rows = []
    for lg in RUNS[build]:
        for l in open(f"{ROOT}/campaign/2026-09-04_night/{lg}", errors="replace"):
            p = l.strip().split(",")
            if p[0] != "CSV" or p[1] == "idx": continue
            t = (int(p[2], 16), int(p[3]), int(p[4]))
            rows.append((t, p[5], kind(t[0], t[1]), used_mux(fr, cache, *t)))
    print(f"\n=== {build} ({'+'.join(RUNS[build])}), {len(rows)} trials, bitstream night_{build}.bit")
    def line(label, s):
        v = collections.Counter(r[1] for r in s)
        if s: print(f"   {label:44} n={len(s):3d} DEAD={v['DEAD']:2d} BLIND={v['BLIND']:2d} fatal={100*(v['DEAD']+v['BLIND'])/len(s):5.1f}%")
    line("all", rows)
    line("INT frame, bit of a USED routing mux", [r for r in rows if r[3] is True])
    line("INT frame, bit of an UNUSED routing mux", [r for r in rows if r[3] is False])
    line("INT frame, bit not in the pip database", [r for r in rows if r[2] == "INT routing" and r[3] is None])
    line("CLB frame (minor >= 26; use not decoded)", [r for r in rows if r[2] != "INT routing"])
    # base rate: share of INT select bits in the bottom scrubber columns that belong to used muxes
    tot = usedb = 0; nm = nu = 0
    for name, t in db.tg.items():
        if t["type"] not in ("INT_L", "INT_R") or "CLB_IO_CLK" not in t["bits"]: continue
        a = int(t["bits"]["CLB_IO_CLK"]["baseaddr"], 16); col = (a >> 7) & 1023; half = (a >> 22) & 1
        if half != 1 or col not in (19, 20, 21, 23, 24, 26, 27, 35, 36, 37, 38, 40, 41): continue
        on = {f.split(".")[1] for f in db.features(name, fr)}
        mb = collections.defaultdict(set)
        for f, bits in db.segbits(t["type"]):
            for x, y, _ in bits: mb[f.split(".")[1]].add((x, y))
        for d, s in mb.items():
            tot += len(s); nm += 1
            if d in on: usedb += len(s); nu += 1
    print(f"   base rate, bottom columns 19-27/35-41: {nu}/{nm} INT muxes used = {100*nu/nm:.1f}%; {100*usedb/tot:.1f}% of INT select bits")
