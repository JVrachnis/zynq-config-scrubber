#!/usr/bin/env python3
"""rb_whence.py RB.bin --bit X.bit FAR [FAR...]   - where does a corrupted frame's content come from?

For each FAR: the frame as the JTAG readback shows it is compared with EVERY frame of the
bitstream (and of the same readback), at word shifts -2..+2, and the closest matches are
listed. Used 2026-11-24 to show what the injector's read-modify-write wrote into a frame
whose landing check mismatched (C2: 0x001BA1).
"""
import sys, argparse
import z7geom as G
import rb_compare as R

def pc(a, b, sh=0):
    n = 0
    for w in range(G.WORDS):
        v = w + sh
        x = b[v] if 0 <= v < G.WORDS else 0
        n += G.popcount(a[w] ^ x)
    return n

ap = argparse.ArgumentParser(); ap.add_argument("rb"); ap.add_argument("--bit", required=True); ap.add_argument("fars", nargs="+")
a = ap.parse_args()
ref = G.bit_frames(a.bit)
words = R.rb_words(a.rb)
pad, score = R.align(words, ref, None, verbose=False)
rb = R.rb_frames(words, pad)
for fs in a.fars:
    f = int(fs, 16); cur = rb[f]; gold = ref[f]
    print(f"FAR 0x{f:06X}: readback differs from the bitstream in {pc(cur, gold)} bits; nonzero words: readback {sum(1 for w in cur if w)}, bitstream {sum(1 for w in gold if w)}")
    cand = []
    for g, fr in ref.items():
        if g is None or g == f: continue
        for sh in (-2, -1, 0, 1, 2):
            cand.append((pc(cur, fr, sh), f"bitstream frame 0x{g:06X} shift {sh:+d}"))
            x = [cur[w] ^ gold[w] for w in range(G.WORDS)]
            cand.append((pc(x, fr, sh), f"(readback XOR own golden) = bitstream frame 0x{g:06X} shift {sh:+d}"))
    for sh in (-2, -1, 1, 2):
        cand.append((pc(cur, gold, sh), f"its own golden content shifted {sh:+d} words"))
    cand.sort()
    for n, t in cand[:4]: print(f"   {n:5d} bits from: {t}")
