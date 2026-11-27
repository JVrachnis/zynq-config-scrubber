#!/usr/bin/env python3
"""r117b_events.py --build builds/<name>_<rev> --out FILE [--seed 1] [--S 2] [--cern-col 44]
Rev. 1.17b first light: event file (replay.tcl / rb_event.tcl format) for ONE build.
  cap*   the capacity cases of FINDINGS 14.2 (A, B, C, D, F, E', H positive = _p1; E, G beyond
         capacity = _p0), every case in columns of its own, PLAIN planting (vl_event default)
  cern0  the CERN_0 shape (two adjacent frames with a word-50 check bit, two frames 18/19 minors
         later with one word-92 bit) in one allowed column
Every position is unmasked, non-essential and 0 in the bitstream (so the design is not disturbed
and the readback pre-image is the bitstream); whether it LANDS is checked on the board.
"""
import sys, argparse, random
import z7geom as G
import selfupset_ebd as E
ap = argparse.ArgumentParser(); ap.add_argument("--build", required=True); ap.add_argument("--out", required=True)
ap.add_argument("--seed", type=int, default=1); ap.add_argument("--S", type=int, default=2); ap.add_argument("--cern-col", type=int, default=44)
a0 = ap.parse_args()
class A: pass
a = A(); a.build = a0.build; a.ebd = a.msk = a.ll = a.bit = a.ebd_bit = None
a = E.resolve(a); bs, msk, ess, sc = E.load(a, quiet=True)
idx = {f: i for i, f in enumerate(G.far_sequence()) if f is not None}
rnd = random.Random(a0.seed); S = a0.S
def free(f, w, b):
    k = idx[f] * G.WORDS + w
    return not ((int(msk[k]) | int(ess[k]) | int(bs[k])) >> b) & 1
def pick(f, width=1, words=None):
    ws = list(words) if words else [w for w in range(4, 97) if w != 50]
    if not words: rnd.shuffle(ws)
    for w in ws:
        bl = list(range(0, 33 - width)); rnd.shuffle(bl)
        for b in bl:
            if all(free(f, w, b + i) for i in range(width)): return (f, w, ((1 << width) - 1) << b)
    raise SystemExit(f"no free position in frame 0x{f:06X} words {words}")
# 36-frame CLB columns outside the phantom / guarded sets, both halves
cols = [(h, c) for h in (1, 0) for c in range(35, 56) if G.CLB_COLS[c] == 36]
rnd.shuffle(cols); it = iter(cols)
def col(): h, c = next(it); return (h << 22) | (c << 7)
def single(f): return pick(f, 1)
def adj2(f): return pick(f, 2)
ev = []
for n in (8, 16):
    cs = [(h, c) for h in (1, 0) for c in range(35, 56) if c not in (42, 46, 49)]
    rnd.shuffle(cs); ev.append((f"capA{n}_p1", [single((h << 22) | (c << 7) | 4) for h, c in cs[:n]]))
b = col(); ev.append(("capB_p1", [single(b | 6), single(b | 7)]))
b = col(); ev.append(("capC2_p1", [single(b | 6), single(b | 6 + S)]))
b = col(); ev.append(("capC4_p1", [single(b | 6 + S * i) for i in range(4)]))
b = col(); ev.append(("capD_p1", [adj2(b | 6)]))
b = col(); ev.append(("capF_p1", [adj2(b | 6), adj2(b | 7)]))
b = col(); ev.append(("capEprime_p1", [adj2(b | 6), single(b | 6 + S)]))
hs = [(h, c) for h in (1, 0) for c in range(35, 56) if G.CLB_COLS[c] == 36]; rnd.shuffle(hs)
ev.append(("capH_p1", [adj2((h << 22) | (c << 7) | 10) for h, c in hs[:8]]))
b = col(); ev.append(("capE_p0", [adj2(b | 6), adj2(b | 6 + S)]))
b = col(); ev.append(("capG_p0", [adj2(b | 6), adj2(b | 6 + S), adj2(b | 7), adj2(b | 7 + S)]))
# CERN_0 shape in one column of the bottom half: F, F+1 word 50 check bits; F+18, F+19 word 92 one bit
cb = (1 << 22) | (a0.cern_col << 7)
def w50(f, pref):
    for b in [pref] + [x for x in range(0, 12) if x != pref]:
        if not (int(msk[idx[f] * G.WORDS + 50]) >> b) & 1: return (f, 50, 1 << b)   # check bits: any value
    raise SystemExit("no free check bit")
for m0 in (8, 4, 12, 6, 10, 2):
    try:
        u = [w50(cb | m0, 2), w50(cb | m0 + 1, 1)]
        p = None
        for b in [27] + list(range(31, -1, -1)):
            if free(cb | m0 + 18, 92, b) and free(cb | m0 + 19, 92, b): p = b; break
        if p is None: continue
        u += [(cb | m0 + 18, 92, 1 << p), (cb | m0 + 19, 92, 1 << p)]
        ev.append(("cern0shape_p1", u)); break
    except SystemExit: continue
with open(a0.out, "w") as fh:
    fh.write(f"# r117b_events.py --build {a0.build} --seed {a0.seed} --S {S}: capacity cases (FINDINGS 14.2) and the CERN_0 shape\n")
    fh.write(f"# bit_sha256={G.sha256(a.bit)}\nset EVENTS {{\n")
    for name, ups in ev:
        fh.write("  {" + name + " " + " ".join("{0x%06X %d 0x%08X}" % u for u in ups) + "}\n")
    fh.write("}\n")
print(f"{a0.out}: {len(ev)} events: " + " ".join(n for n, _ in ev))
