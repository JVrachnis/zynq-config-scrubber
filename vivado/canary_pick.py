#!/usr/bin/env python3
"""Targets for the in-fabric canary (Rev. 1.19, CANARY_NOTES.md) from ONE build archive.

  canary_pick.py --build builds/<name>_<rev> [--bit TARGET.bit] [--n 4] [--min-gap 2]
  canary_pick.py --bit T.bit --ebd D.ebd[.xz] --msk D.msk [--ll D.ll[.xz]]
  canary_pick.py --build DIR --check 0x401A84:20:3 [...]      evidence for given bits

The canary flips ONE configuration bit once a second and expects the scrubber to
put it back. The bit must therefore be harmless while it is flipped (some ms), in
THIS placement - which is why the target is a register and not a constant, and why
the list has to be made again for every build (the script refuses nothing by name:
it works on the .ebd/.msk it is given and prints their hashes; the caller checks
that they belong to the bitstream on the board, as selfupset_sup.tcl does).

A candidate (FAR, word, bit) satisfies ALL of:
  1. the frame exists and the injector's FAR guard accepts it: block 0, valid minor,
     not a phantom column (0-17, 28-33: no cells, 100 % masked), not a dynamic
     column (19-24: AXI interconnect SRL FIFOs);
  2. not masked (.msk bit = 0) - a masked bit is unimplemented or dynamic;
  3. NOT essential, with the .ebd read at the checked +101-word offset
     (selfupset_ebd.load: one leading pad frame; the pairing is verified, not assumed);
  4. a data bit: not word 50 (HCLK row / frame-ECC check bits);
  5. its whole TILE is unused: no essential bit in the tile's two words (2t, 2t+1
     below word 50; 51+2(t-25), +1 above) in ANY minor of the column, and the same
     for --min-gap tiles on either side;
  6. the frame has no .ll anchor (no flip-flop / LUT-RAM / BRAM state readback bit),
     and is neither the first nor the last minor of its column (the capture-latch
     gate and the frame attribution are plain there);
  7. the bit is 0 in the bitstream (an unused cell, not a default-1 configuration bit).
One candidate per column; the --n best columns, spread over both halves and over
column classes where possible, are printed with the evidence and as lib.tcl commands.

What this does NOT prove: that the bit is harmless under every routing of the
neighbouring tiles (the .ebd is Vivado's essential-bit analysis, nothing more).
Silicon check before a target is used for a record: CANARY_NOTES.md, test plan step 2.
"""
import sys, argparse, os, re
import numpy as np
import z7geom as G
import selfupset_ebd as E

W = G.WORDS

def pc_words(a):
    """popcount of every uint32 of a (any shape)"""
    b = np.unpackbits(np.ascontiguousarray(a).view(np.uint8)).reshape(a.shape + (32,))
    return b.sum(-1)

def tile_words(t):
    return (2 * t, 2 * t + 1) if t < 25 else (51 + 2 * (t - 25), 52 + 2 * (t - 25))

def ll_anchors(path):
    n = {}
    if not path: return n
    pat = re.compile(r"^Bit\s+(\d+)\s+0x([0-9A-Fa-f]+)\s+(\d+)")
    for line in E._open(path):
        m = pat.match(line)
        if m:
            f = int(m.group(2), 16); n[f] = n.get(f, 0) + 1
    return n

def columns(seq):
    cols = {}
    for j, f in enumerate(seq):
        if f is None or f >> 23: continue
        half, col, minor = (f >> 22) & 1, (f >> 7) & 0x3FF, f & 0x7F
        if G.col_class(col, minor) in ("phantom", "dynamic"): continue
        cols.setdefault((half, col), []).append((j, f))
    return cols

def pick(a):
    bs, msk, ess, sc = E.load(a)
    seq = G.far_sequence(); anch = ll_anchors(a.ll)
    out = []
    for (half, col), fl in sorted(columns(seq).items()):
        idx = np.array([j for j, _ in fl])
        e = np.stack([ess[j * W:(j + 1) * W] for j in idx])
        m = np.stack([msk[j * W:(j + 1) * W] for j in idx])
        v = np.stack([bs[j * W:(j + 1) * W] for j in idx])
        used = pc_words(e & ~m)                      # (minor, word): essential bits
        col_tile = [int(used[:, list(tile_words(t))].sum()) for t in range(50)]
        frame_ess = used.sum(1)
        best = None
        for t in range(50):
            lo, hi = max(0, t - a.min_gap), min(49, t + a.min_gap)
            if any(col_tile[u] for u in range(lo, hi + 1)): continue
            gap = 0                                  # unused tiles on either side
            while t - gap - 1 >= 0 and t + gap + 1 <= 49 and not col_tile[t - gap - 1] and not col_tile[t + gap + 1]: gap += 1
            w = tile_words(t)[0]
            for k in range(1, len(fl) - 1):          # not the first / last minor
                f = fl[k][1]
                if anch.get(f, 0): continue
                free = ~m[k, w] & ~e[k, w] & ~v[k, w] & np.uint32(0xFFFFFFFF)
                bits = [b for b in (15, 16, 7, 23, 3, 27, 11, 19) + tuple(range(32)) if int(free) >> b & 1]
                if not bits: continue
                key = (int(frame_ess[k]) == 0, gap, -int(frame_ess[k]))
                if best is None or key > best[0]:
                    best = (key, dict(far=f, word=w, bit=bits[0], half=half, col=col, minor=f & 0x7F,
                                      cls=G.col_class(col, f & 0x7F), frame_ess=int(frame_ess[k]),
                                      tile_ess=col_tile[t], col_ess=int(used.sum()), gap=gap, tile=t,
                                      anchors=anch.get(f, 0), value=0))
        if best: out.append(best)
    out.sort(key=lambda x: x[0], reverse=True)
    # spread: the best column of each half first, then new column classes, then the rest
    chosen = []
    def take(pred):
        for key, c in out:
            if len(chosen) >= a.n: return
            if c not in chosen and pred(c): chosen.append(c); return
    for h in (1, 0): take(lambda c: c["half"] == h)
    for _ in range(a.n):
        take(lambda c: c["cls"] not in {x["cls"] for x in chosen} and
                       sum(x["half"] == c["half"] for x in chosen) < (a.n + 1) // 2)
    for _ in range(a.n): take(lambda c: sum(x["half"] == c["half"] for x in chosen) < (a.n + 1) // 2)
    for _ in range(a.n): take(lambda c: True)
    return chosen, len(out), sc, (bs, msk, ess)

def evidence(c):
    return (f"0x{c['far']:06X} w{c['word']:<3d} b{c['bit']:<2d}  half={c['half']} col={c['col']:<2d} minor={c['minor']:<3d} {c['cls']:<8s} "
            f"value={c['value']} essential=0 masked=0  frame_ess={c['frame_ess']} tile_ess={c['tile_ess']} "
            f"unused_tiles_each_side={c['gap']} column_ess={c['col_ess']} ll_anchors={c['anchors']}")

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    for k in ("build", "bit", "ebd", "msk", "ll", "ebd-bit"): ap.add_argument("--" + k)
    ap.add_argument("--n", type=int, default=4); ap.add_argument("--min-gap", type=int, default=2)
    ap.add_argument("--check", nargs="*")
    a = E.resolve(ap.parse_args())
    if a.check:
        bs, msk, ess, _ = E.load(a); anch = ll_anchors(a.ll)
        for q in a.check:
            f, w, b = q.split(":"); f = int(f, 16); w = int(w); b = int(b)
            i = E.bit_info(f, w, b, bs, msk, ess)
            ok = (not i["essential"] and not i["masked"] and w != 50 and i["cls"] not in ("phantom", "dynamic"))
            print(f"0x{f:06X} w{w} b{b}: {i} ll_anchors={anch.get(f, 0)} -> {'usable' if ok else 'NOT usable'} as a canary target")
        sys.exit(0)
    chosen, ncols, sc, _ = pick(a)
    print(f"# canary_pick: bit={os.path.basename(a.bit)} bit_sha256={G.sha256(a.bit)} ebd_sha256={G.sha256(a.ebd)[:16]} "
          f"msk_sha256={G.sha256(a.msk)[:16]} ebd_alignment_pct={sc[E.SHIFT]:.2f} (+{E.SHIFT} words, checked)")
    print(f"# columns with a candidate: {ncols}; criteria 1-7 of the docstring, min-gap {a.min_gap} tiles")
    if len(chosen) < a.n: print(f"# WARNING: only {len(chosen)} candidate(s) - lower --min-gap")
    for c in chosen: print(evidence(c))
    print("# lib.tcl (first line = the target to use; the others for rotation / as spares):")
    for c in chosen: print(f"canary target 0x{c['far']:06X} {c['word']} {c['bit']}")
    sys.exit(0 if chosen else 1)
