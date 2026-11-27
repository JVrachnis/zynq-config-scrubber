#!/usr/bin/env python3
"""Per directed bit and build: mux, state before/after the flip, the routed net through it (driver / sinks
as real site pins), and the net on the wire that the flip adds (if any).  Net names where a Vivado dump
of that build exists (NETDUMP[build] = dir with net_pips.txt / sitepins_used.txt / cells.txt)."""
import sys, re, json, os, collections
from bitdec import Db, load, BUILDS, far_fields, DBROOT
from trace import Graph, Tracer
NETDUMP = {"s4g64": "/tmp/offline_1123/s4", "prod": "/tmp/offline_1123/prod", "test": "/tmp/offline_1123/test"}
BITS = [("prod", "401405:66:3"), ("prod", "40150E:41:5"), ("prod", "40150F:41:5"), ("prod", "40158E:41:5"),
        ("prod", "40150E:65:3"), ("prod", "40150E:20:3"), ("test", "40150E:44:11"),
        ("s4g64", "400D16:34:11"), ("s4g64", "001508:24:13")]
db = Db(); G = Graph(db)
_tt = {}
def realpin(p):
    """'TILE:PREFIX_XaYb/PIN' (tile-relative site) -> real site name"""
    tile, rest = p.split(":"); site, pin = rest.split("/"); ty = db.tg[tile]["type"]
    if ty not in _tt: _tt[ty] = json.load(open(f"{DBROOT}/tile_type_{ty}.json"))["sites"]
    pre = site.rsplit("_", 1)[0]
    xy = lambda s: tuple(map(int, re.search(r"X(\d+)Y(\d+)$", s).groups()))
    rel = sorted({xy(s["name"]) for s in _tt[ty] if s["prefix"] == pre})
    real = sorted((xy(s), s) for s in db.tg[tile]["sites"] if s.rsplit("_", 1)[0] == pre)
    if len(rel) != len(real): return p
    return f"{real[rel.index(xy(site))][1]}/{pin}"
class Names:
    def __init__(self, d):
        self.pin2net = {}; self.site2cells = collections.defaultdict(list)
        for l in open(f"{d}/sitepins_used.txt"):
            p = l.split()
            if len(p) >= 4: self.pin2net[p[0]] = p[-1]
        for l in open(f"{d}/cells.txt"):
            p = l.split()
            if len(p) >= 4: self.site2cells[p[2]].append((p[3], p[0], p[1]))
    def net(self, pins):
        return sorted({self.pin2net[p] for p in pins if p in self.pin2net})
names = {b: Names(d) for b, d in NETDUMP.items() if os.path.exists(f"{d}/sitepins_used.txt")}
T = {}
def describe(build, tile, wire, tag):
    t = T[build]; src, snk, pips, nr = t.net_of(tile, wire)
    src = [realpin(p) for p in src]; snk = [realpin(p) for p in snk]
    sub = [realpin(p) for p in t.downstream(tile, wire)]
    if not src and not snk and not pips:
        print(f"      {tag}: wire {tile}/{wire} is NOT part of any routed net in {build} (idle wire)"); return
    print(f"      {tag}: {tile}/{wire}: driver {src or '(none found: tie-off/unmodelled source)'}; {len(snk)} sink pins, {len(pips)} INT pips")
    if build in names:
        print(f"         net (Vivado): {names[build].net(src) or names[build].net(snk)}")
    print(f"         sinks below this wire ({len(sub)}): {sub[:24]}{' ...' if len(sub) > 24 else ''}")
def main():
    for build, a in BITS + [tuple(x.split("=")) for x in sys.argv[1:] if "=" in x]:
        if build not in T: T[build] = Tracer(build, G, db)
        fr = T[build].fr
        far, w, b = a.split(":"); far = int(far, 16); w = int(w); b = int(b)
        print(f"\n== [{build}] 0x{far:06X} w{w} b{b}")
        for name, ty, bus, rf, rb in db.locate(far, w, b):
            fu = db.feats_using(ty, rf, rb, bus)
            if not fu: continue
            val = (fr[far][w] >> b) & 1
            before = set(db.features(name, fr, bus))
            f2 = dict(fr); row = list(fr[far]); row[w] ^= 1 << b; f2[far] = row
            after = set(db.features(name, f2, bus))
            dests = sorted({f.split(".")[1] for f, _ in fu})
            print(f"   {name} bit {rf:02d}_{rb:02d} = {val} -> {1-val}; muxes: {dests}")
            for d in dests:
                cur = [f for f in before if f.split(".")[1] == d]
                # every source whose pattern is satisfied if only its 1-bits are required (parallel paths after the flip)
                par = [f for f, bits in db.segbits(ty, bus) if f.split(".")[1] == d
                       and all(db.tilebit(f2, name, bus, x, y) for x, y, v in bits if v)]
                print(f"    mux {d}: selected before = {[c.split('.')[2] for c in cur] or 'none (unused)'}; "
                      f"sources whose select bits are all set after the flip = {[p.split('.')[2] for p in par]}")
                if cur: describe(build, name, d, "net on mux output")
                for p in par:
                    s = p.split(".")[2]
                    if p not in cur: describe(build, name, s, f"added source {s}")

if __name__ == "__main__":
    main()
