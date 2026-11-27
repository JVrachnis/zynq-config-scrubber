#!/usr/bin/env python3
"""Empirical alignment of the .ebd against the bitstream: for a word shift k, how many of the bitstream's
1-bits (block 0) fall on essential bits?  The right shift maximises it."""
import sys, numpy as np
from bitdec import load, far_sequence
D = sys.argv[1] if len(sys.argv) > 1 else "/tmp/offline_1123/s4"
words = np.array([int(l, 2) for l in map(str.strip, open(f"{D}/design.ebd")) if len(l) == 32 and set(l) <= {"0", "1"}], dtype=np.uint64)
fr = load(sys.argv[2] if len(sys.argv) > 2 else "s4g64"); seq = far_sequence()
bs = np.zeros(len(seq) * 101, dtype=np.uint64)
for j, far in enumerate(seq):
    if far is not None and not far >> 23: bs[j*101:(j+1)*101] = fr[far]
pc = lambda a: sum(bin(int(x)).count("1") for x in a[a != 0])
tot = pc(bs); print("1-bits in block 0:", tot, " essential bits:", pc(words))
res = []
for k in list(range(-303, 304, 101)) + list(range(-3, 4)) + [101 + d for d in (-1, 1)]:
    n = min(len(words), len(bs))
    a = np.zeros(n, dtype=np.uint64)
    if k >= 0: a[: n - k] = bs[:n][: n - k] & words[k:n]
    else: a[-k:] = bs[:n][-k:] & words[: n + k]
    res.append((pc(a), k))
for c, k in sorted(res, reverse=True)[:6]: print(f"  ebd index = bitstream word index + {k:5d}: {c} ({100*c/tot:.1f}%) of 1-bits essential")
