#!/usr/bin/env python3
"""wd_targets.py --build builds/<name>_<rev> [--re REGEX] [--n 40] [--seed 1]
Rev. 1.17b: CANDIDATE scan-stalling bits for wd_test.tcl on ONE build (placement-specific).
For every flip-flop of the .ll whose net matches REGEX (default: the scan driver, the parity
calculator's and the ICAP controller's / arbiter's state) take the essential, unmasked 1-or-0
configuration bits of the CLB frames (minors >= 26) of the same column in the two words of the
flip-flop's tile row: the LUT / FF control bits of that slice. Guarded columns 19-24 and phantom
columns are left out. Candidates only - which of them stall the scan is found on the board
(sup_known.tcl / wd_test.tcl); output lines: 0x<FAR> <word> <bit>  # slice net
"""
import sys, re, argparse, random, lzma, glob, os
import z7geom as G
import selfupset_ebd as E
ap = argparse.ArgumentParser(); ap.add_argument("--build", required=True)
ap.add_argument("--re", default=r"scrubber/(scan_state|parity_calc/.*current_state|icap_ctrl/.*current_state|icap_arb/|scan_accepted|scan_start)")
ap.add_argument("--n", type=int, default=40); ap.add_argument("--seed", type=int, default=1)
a0 = ap.parse_args()
class A: pass
a = A(); a.build = a0.build; a.ebd = a.msk = a.ll = a.bit = a.ebd_bit = None
a = E.resolve(a); bs, msk, ess, sc = E.load(a, quiet=True)
idx = {f: i for i, f in enumerate(G.far_sequence()) if f is not None}
rx = re.compile(a0.re); cand = []; seen = set()
for l in E._open(a.ll):
    if not l.startswith("Bit"): continue
    p = l.split()
    if len(p) < 6 or not rx.search(p[-1]): continue
    far = int(p[2], 16); off = int(p[3]); col = (far >> 7) & 0x3FF
    if far >> 23 or col in G.PHANTOM_COLS or col in G.DYNAMIC_COLS: continue
    w0 = off // 32; words = {w0, w0 ^ 1} if w0 != 50 else {50}
    base = far & ~0x7F
    for m in range(26, G.CLB_COLS[col]):
        f = base | m
        for w in sorted(words):
            if w == 50: continue
            k = idx[f] * G.WORDS + w
            e = int(ess[k]) & ~int(msk[k]) & 0xFFFFFFFF
            for b in range(32):
                if (e >> b) & 1 and (f, w, b) not in seen:
                    seen.add((f, w, b)); cand.append((f, w, b, p[4].split("=")[1], p[-1].split("/")[-1]))
random.Random(a0.seed).shuffle(cand)
print(f"# wd_targets: {len(cand)} candidate bits near flip-flops matching {a0.re!r} in {a.bit}", file=sys.stderr)
for f, w, b, s, n in cand[:a0.n]: print(f"0x{f:06X} {w} {b}  # {s} {n}")
