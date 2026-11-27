#!/usr/bin/env python3
"""explore2.py <build> SITE [SITE...] : for each slice, the nets leaving its outputs and entering its inputs
(bitstream-level; site pins only).  Also 'W:TILE:WIRE' to print the whole net through a wire."""
import sys, re, json
from report import db, G, realpin, Tracer, DBROOT
b = sys.argv[1]; T = Tracer(b, G, db)
site2tile = {s: t for t, d in db.tg.items() for s in d["sites"]}
def relname(tile, site):
    ty = db.tg[tile]["type"]; pre = site.rsplit("_", 1)[0]
    xy = lambda s: tuple(map(int, re.search(r"X(\d+)Y(\d+)$", s).groups()))
    sites = json.load(open(f"{DBROOT}/tile_type_{ty}.json"))["sites"]
    rel = sorted({xy(s["name"]) for s in sites if s["prefix"] == pre})
    real = sorted(xy(s) for s in db.tg[tile]["sites"] if s.rsplit("_", 1)[0] == pre)
    x, y = rel[real.index(xy(site))]; return f"{pre}_X{x}Y{y}"
for a in sys.argv[2:]:
    if a.startswith("W:"):
        _, tile, wire = a.split(":"); s, k, p, _ = T.net_of(tile, wire)
        print(f"NET through {tile}/{wire}: src={[realpin(x) for x in s]}\n   sinks={[realpin(x) for x in k]}\n   pips={p}"); continue
    tile = site2tile[a]; ty = db.tg[tile]["type"]; rn = relname(tile, a)
    print(f"## {a} in {tile}")
    for w, sp in sorted(G.sitepins[ty].items(), key=lambda kv: kv[1]):
        if not sp.startswith(rn + "/"): continue
        s, k, p, _ = T.net_of(tile, w)
        s = [realpin(x) for x in s]; k = [realpin(x) for x in k]; me = f"{a}/{sp.split('/')[1]}"
        if me in s and (k or p): print(f"   OUT {me:22} -> {k[:16]}{' ...(%d)' % len(k) if len(k) > 16 else ''}")
        elif me in k: print(f"   IN  {me:22} <- {s}")
