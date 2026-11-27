#!/usr/bin/env python3
"""vle_sum.py LOG...  - per-event-name summary of VLE rows (vl_event): verdict counts, frames exact,
veto / re-count / skip / watchdog sums, with a Clopper-Pearson 95 % interval on CORRECTED / planted."""
import sys, re
from math import comb
def cp(k, n, a=0.05):
    if n == 0: return (0.0, 1.0)
    def cdf(p, kk): return sum(comb(n, i) * p**i * (1 - p)**(n - i) for i in range(kk + 1))
    def solve(f, lo, hi):
        for _ in range(60):
            m = (lo + hi) / 2
            if f(m): lo = m
            else: hi = m
        return (lo + hi) / 2
    lo = 0.0 if k == 0 else solve(lambda p: 1 - cdf(p, k - 1) < a / 2, 0, 1)
    hi = 1.0 if k == n else solve(lambda p: cdf(p, k) > a / 2, 0, 1)
    return lo, hi
for f in sys.argv[1:]:
    hdr = None; T = {}
    for l in open(f, errors="replace"):
        if not l.startswith("VLE,"): continue
        p = l.strip().split(",")[1:]
        if p[0] == "name": hdr = p; continue
        if hdr is None: continue
        k = len(hdr) - 1; p = [",".join(p[:len(p) - k])] + p[len(p) - k:]   # inline event names contain commas
        d = dict(zip(hdr, p)); t = T.setdefault(d["name"], dict(n=0, v={}, ex=0, fr=0, veto=0, rc=0, skip=0, wd=0, sf=0, fb=0))
        t["n"] += 1; t["v"][d["verdict"]] = t["v"].get(d["verdict"], 0) + 1
        num = lambda k: int(d[k]) if d.get(k, "-").lstrip("-").isdigit() else 0
        t["ex"] += num("nexact"); t["fr"] += num("nframes"); t["veto"] += num("veto_d"); t["rc"] += num("rc_d"); t["skip"] += num("skipped"); t["wd"] += num("wd_d"); t["sf"] += num("sf"); t["fb"] += num("fbuf")
    print(f"== {f.split('/')[-1]}")
    for name, t in T.items():
        c = t["v"].get("CORRECTED", 0); pl = c + t["v"].get("FAILED", 0); lo, hi = cp(c, pl)
        print(f"  {name:44s} n={t['n']:3d} {t['v']}  frames exact {t['ex']}/{t['fr']}  CP95[{lo:.3f},{hi:.3f}]  veto={t['veto']} recount={t['rc']} skip={t['skip']} wd={t['wd']} sf={t['sf']} fbuf={t['fb']}")
