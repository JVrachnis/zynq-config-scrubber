#!/usr/bin/env python3
"""Which bitstream does each self-upset target list belong to?  Score = share of a bitstream's 1-bits (in the
listed columns, minors 0..n-2, word 50 excluded) that are essential according to the list, read (a) as the
script wrote it and (b) corrected by one frame.  The right (list, bitstream, reading) scores ~98 %."""
import sys, glob, os
from bitdec import frames, far_fields
from list_analysis import load_list, LIST, ROOT, nminors
bits = {"night_test": "bitstream/night_test.bit", "night_prod": "bitstream/night_prod.bit", "night_s4g64": "bitstream/night_s4g64.bit",
        "matrix_S2G64": "campaign/2026-09-03_matrix/S2G64/S2G64.bit", "matrix_S4G64": "campaign/2026-09-03_matrix/S4G64/S4G64.bit",
        "ila12": "bitstream/scrubber_injection_wrapper_ila12.bit", "wdoff": "bitstream/scrubber_injection_wrapper_wdoff.bit",
        "goff": "bitstream/scrubber_injection_wrapper_goff.bit"}
fr = {k: frames(f"{ROOT}/{v}") for k, v in bits.items()}
for build, fn in LIST.items():
    e1, _ = load_list(f"{ROOT}/{fn}")
    fars = sorted({f for f, _, _ in e1})
    print(f"list {build} ({fn}):")
    for k, f in fr.items():
        tot = a = c = 0
        for far in fars:
            if (far & 127) + 1 >= nminors(far): continue
            for w in range(101):
                if w == 50: continue
                v = f[far][w]
                while v:
                    b = (v & -v).bit_length() - 1; v &= v - 1; tot += 1
                    a += (far, w, b) in e1; c += (far + 1, w, b) in e1
        print(f"    vs {k:13}: as written {100*a/tot:5.1f}%   corrected(+1 frame) {100*c/tot:5.1f}%   ({tot} one-bits)")
