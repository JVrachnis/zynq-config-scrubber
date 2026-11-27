#!/usr/bin/env python3
"""Q4: the two vectors that never land (0x40111B w33 b27, 0x001308 w50 b18) and their neighbours from 12_landcheck.log:
bit value in every available bitstream, readback-mask (.msk, s4g64) value, tile, known features."""
import glob
from bitdec import Db, frames, far_fields, ROOT
db = Db()
bits = sorted(glob.glob(f"{ROOT}/bitstream/*.bit") + glob.glob(f"{ROOT}/campaign/2026-09-03_matrix/*/*.bit"))
fr = [frames(b) for b in bits]
msk = frames("/tmp/offline_1123/s4/design.msk")
def show(far, w, b, note=""):
    vals = "".join(str((f[far][w] >> b) & 1) for f in fr)
    loc = [(n, ty, f"{rf:02d}_{rb}", len(db.feats_using(ty, rf, rb, bus))) for n, ty, bus, rf, rb in db.locate(far, w, b)]
    print(f"0x{far:06X} w{w:3d} b{b:2d}: value in {len(fr)} bitstreams={vals} msk={(msk[far][w]>>b)&1} tiles={loc} {note}")
print("# landcheck vectors (landed=NO & never seen unless noted)")
show(0x40111B, 33, 27, "never lands"); show(0x001308, 50, 18, "never lands")
show(0x40111B, 47, 13, "never lands"); show(0x40111A, 47, 12, "never lands"); show(0x40111B, 33, 3, "never lands")
show(0x40110E, 48, 3, "lands (seen 5 ms)"); show(0x40110F, 48, 2, "lands"); show(0x001308, 20, 18, "lands")
print("\n# column 34 bottom (INT_L_X10 + CFG_CENTER_MID): per minor, 1-bits in any bitstream / mask bits (s4g64 .msk)")
for m in range(30):
    far = 0x401100 | m
    ones = sum(bin(__import__('functools').reduce(lambda a, c: a | c[far][w], fr, 0)).count("1") for w in range(101))
    mk = sum(bin(msk[far][w]).count("1") for w in range(101))
    print(f"   minor {m:2d}: bits ever 1 = {ones:4d}; msk bits = {mk:4d}")
print("\n# word 50 of top column 38 (HCLK_L_X79Y78) frames: bits ever 1, and HCLK_L features by frame")
for m in range(36):
    far = 0x001300 | m
    o = 0
    for f in fr: o |= f[far][50]
    print(f"   minor {m:2d}: word50 OR over bitstreams = 0x{o:08X}  msk=0x{msk[far][50]:08X}")
used = sorted({(x, y) for f, bs in db.segbits("HCLK_L") for x, y, _ in bs})
print("   HCLK_L segbits (frame_bit) known to prjxray:", [f"{x:02d}_{y:02d}" for x, y in used])
# all word-50 bits ever set anywhere in the device, by bit index
import collections
c = collections.Counter(); cm = collections.Counter()
for far in fr[0]:
    if far >> 23: continue
    o = 0
    for f in fr: o |= f[far][50]
    for b in range(32):
        if o >> b & 1: c[b] += 1
        if msk[far][50] >> b & 1: cm[b] += 1
print("\n# word 50, all block-0 frames: bit index -> frames where that bit is ever 1:", dict(sorted(c.items())))
print("# word 50 mask bits by bit index:", dict(sorted(cm.items())))
