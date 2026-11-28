#!/usr/bin/env python3
"""bank_pick.py --build DIR [--per-col 3] [--seed N]
Bank probe targets (golden parity aliasing suspicion: bank = (col/5) mod 8 -> bottom cols 40-55 share
storage with cols 0-15). Bottom half (FAR bit 22 = 1), block 0, row 0.
1) Inventory of bottom cols 0-15 and 40-55: per column frames, frames with essential bits, unmasked bits, nonzero bits.
2) Singles: per column 40-55, --per-col frames that hold configuration content (>= 1 essential bit), mixed
   subgroups (minor parity), one bit each: value 0, non-essential, unmasked, word != 50. -> @far,word,mask lines.
3) Pairs: for each aliased (c, c+40) with c in 0-15, same subgroup: a col-c frame bit (value 0, unmasked if any
   unmasked bit exists, else any bit - reported) + a c+40 single.
"""
import sys, os, random, argparse
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..", "..", "vivado"))
import z7geom as G, selfupset_ebd as E
ap = argparse.ArgumentParser(); ap.add_argument("--build", required=True)
ap.add_argument("--per-col", type=int, default=3); ap.add_argument("--seed", type=int, default=20261128)
a0 = ap.parse_args()
class A: pass
a = A(); a.build = a0.build; a.ebd = a.msk = a.ll = a.bit = a.ebd_bit = None
a = E.resolve(a); bs, msk, ess, sc = E.load(a, quiet=True)
W = G.WORDS; rng = random.Random(a0.seed)
frames = {}
for j, f in enumerate(G.far_sequence()):
    if f is None or f >> 23: continue
    if not (f >> 22) & 1 or (f >> 17) & 31: continue
    col = (f >> 7) & 0x3FF
    if col <= 15 or 40 <= col <= 55: frames.setdefault(col, []).append((f, j))
def stats(j):
    ne = nu = nz = 0
    for w in range(W):
        k = j * W + w; ne += bin(int(ess[k])).count("1"); nu += bin(int(~msk[k]) & 0xFFFFFFFF).count("1"); nz += bin(int(bs[k])).count("1")
    return ne, nu, nz
def cand_bits(j, need_unmasked=True):
    out = []
    for w in range(W):
        if w == 50: continue
        k = j * W + w; v, m, e = int(bs[k]), int(msk[k]), int(ess[k])
        for b in range(32):
            if (v >> b) & 1 or (e >> b) & 1: continue
            if need_unmasked and (m >> b) & 1: continue
            out.append((w, b))
    return out
print("# inventory: col nframes frames_with_ess sum_ess sum_unmasked sum_nonzero class(minor 30)")
inv = {}
for col in sorted(frames):
    st = [stats(j) for f, j in frames[col]]; inv[col] = st
    print(f"# col {col:2d} {len(st):3d} {sum(1 for s in st if s[0]):3d} {sum(s[0] for s in st):6d} {sum(s[1] for s in st):7d} {sum(s[2] for s in st):6d} {G.col_class(col, 30)}")
singles = []
for col in range(40, 56):
    fr = [(f, j) for (f, j), s in zip(frames.get(col, []), inv.get(col, [])) if s[0] > 0]
    ev = [x for x in fr if not x[0] & 1]; od = [x for x in fr if x[0] & 1]; rng.shuffle(ev); rng.shuffle(od)
    pick = []
    while len(pick) < a0.per_col and (ev or od):
        for grp in (ev, od):
            if grp and len(pick) < a0.per_col: pick.append(grp.pop())
    for f, j in pick:
        cb = cand_bits(j)
        if not cb: continue
        w, b = rng.choice(cb); singles.append((col, f, w, b))
for col, f, w, b in singles:
    print(f"S {col} @0x{f:06X},{w},0x{1 << b:08X}  bank={(col // 5) % 8} sg={f & 1} {G.col_class(col, f & 0x7F)}")
used = {f for _, f, _, _ in singles}
for c in range(0, 16):
    p = c + 40
    for sg in (0, 1):
        lo = [(f, j) for f, j in frames.get(c, []) if (f & 1) == sg]
        hi = [(f, j) for (f, j), s in zip(frames.get(p, []), inv.get(p, [])) if (f & 1) == sg and s[0] > 0 and f not in used]
        if not lo or not hi: print(f"# pair c={c} sg={sg}: no frame (lo {len(lo)} hi {len(hi)})"); continue
        lo_un = [(f, j) for f, j in lo if cand_bits(j)]
        kind = "unmasked" if lo_un else "MASKED"
        fl, jl = rng.choice(lo_un or lo); cbl = cand_bits(jl) or cand_bits(jl, need_unmasked=False)
        fh, jh = rng.choice(hi); cbh = cand_bits(jh)
        if not cbl or not cbh: continue
        wl, bl = rng.choice(cbl); wh, bh = rng.choice(cbh); used.add(fh)
        print(f"P {c}/{p} @0x{fl:06X},{wl},0x{1 << bl:08X}/0x{fh:06X},{wh},0x{1 << bh:08X}  sg={sg} lo={kind} {G.col_class(c, fl & 0x7F)}/{G.col_class(p, fh & 0x7F)}")
