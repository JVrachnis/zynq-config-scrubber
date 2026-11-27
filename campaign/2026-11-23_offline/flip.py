#!/usr/bin/env python3
"""For each directed bit: what the tile decodes to before / after the flip, per build.
usage: flip.py [far:word:bit ...]   (default: the FINDINGS 19.1/19.2 bits)"""
import sys
from bitdec import Db, load, BUILDS, far_fields
DEFAULT = ["401405:66:3", "40150E:41:5", "40150F:41:5", "40158E:41:5", "40150E:65:3", "40150E:20:3",
           "40150E:44:11", "400D16:34:11", "001508:24:13", "40111B:33:27", "001308:50:18"]
db = Db(); fr = {b: load(b) for b in BUILDS}
for a in (sys.argv[1:] or DEFAULT):
    far, w, b = a.split(":"); far = int(far, 16); w = int(w); b = int(b)
    print(f"\n== 0x{far:06X} w{w} b{b}  {far_fields(far)}")
    loc = db.locate(far, w, b)
    if not loc: print("   no tile in the prjxray tilegrid covers this bit")
    for name, ty, bus, rf, rb in loc:
        fu = db.feats_using(ty, rf, rb, bus)
        print(f"   tile {name} ({ty}) tile-relative bit {rf:02d}_{rb:02d}: {len(fu)} known feature(s) use it"
              + (": " + ", ".join(sorted({f.split('.')[1] for f, _ in fu})) + " (destinations)" if fu else ""))
        if not fu: continue
        for k in BUILDS:
            v = fr[k]; val = (v[far][w] >> b) & 1
            before = set(db.features(name, v, bus))
            f2 = dict(v); row = list(v[far]); row[w] ^= (1 << b); f2[far] = row
            after = set(db.features(name, f2, bus))
            dests = {f.split(".")[1] for f, _ in fu}
            cur = sorted(f for f in before if f.split(".")[1] in dests)
            # raw mux state after the flip: which bits of the affected muxes are set
            print(f"   [{k:5}] bit={val}->{1-val}; dest mux now: {cur or 'UNUSED'}; "
                  f"features lost: {sorted(before - after)}; gained: {sorted(after - before)}")
            for d in sorted(dests):
                allbits = sorted({(x, y) for f, bits in db.segbits(ty, bus) if f.split('.')[1] == d for x, y, _ in bits})
                st = [f"{x:02d}_{y:02d}" for x, y in allbits if db.tilebit(f2, name, bus, x, y)]
                if st: print(f"            {d}: mux bits set after flip = {st}")
