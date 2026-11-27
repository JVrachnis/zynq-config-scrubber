#!/usr/bin/env python3
"""vl_sum.py LOG...  - per-kind summary of VL rows (vl_single / campaign_v3): verdicts, expected-verdict
rate with a Clopper-Pearson 95 % interval, guard counters, hardware-counter latencies (us)."""
import sys, statistics as st
from math import comb
def cp(k, n, a=0.05):
    if n == 0: return (0.0, 1.0)
    cdf = lambda p, kk: sum(comb(n, i) * p**i * (1 - p)**(n - i) for i in range(kk + 1))
    def solve(f):
        lo, hi = 0.0, 1.0
        for _ in range(60):
            m = (lo + hi) / 2
            if f(m): lo = m
            else: hi = m
        return (lo + hi) / 2
    return (0.0 if k == 0 else solve(lambda p: 1 - cdf(p, k - 1) < a / 2), 1.0 if k == n else solve(lambda p: cdf(p, k) > a / 2))
EXP = dict(sham="SHAM_OK", ctrl="CTRL_OK", neg_refuse="REFUSED", neg_masked="NOTLANDED")
for f in sys.argv[1:]:
    hdr = None; K = {}; tot = dict(veto_d=0, rc_d=0, wd_d=0, sf=0, fbuf=0, drops_d=0, vsticky=0, reprog=0); scan = []; cor = []; nexact = 0; ninj = 0
    for l in open(f, errors="replace"):
        if not l.startswith("VL,"): continue
        p = l.strip().split(",")[1:]
        if p[0] == "idx": hdr = p; continue
        if hdr is None or len(p) != len(hdr): continue
        d = dict(zip(hdr, p)); k = d.get("kind", "-")
        if k in ("-", ""): k = "single"
        t = K.setdefault(k, dict(n=0, ok=0, v={})); t["n"] += 1; t["v"][d["verdict"]] = t["v"].get(d["verdict"], 0) + 1
        t["ok"] += d["verdict"] == EXP.get(k, "PASS")
        for c in tot:
            if d.get(c, "-").lstrip("-").isdigit(): tot[c] += int(d[c])
        if d["verdict"] == "PASS":
            ninj += 1; nexact += d.get("exact") == "1"
            if d.get("hw_scan_us", "-").isdigit(): scan.append(int(d["hw_scan_us"]))
            if d.get("hw_cor_us", "-").isdigit(): cor.append(int(d["hw_cor_us"]))
    print(f"== {f.split('/')[-1]}")
    for k, t in sorted(K.items()):
        lo, hi = cp(t["ok"], t["n"]); print(f"  {k:11s} expected {EXP.get(k, 'PASS'):9s} {t['ok']:3d}/{t['n']:3d}  CP95[{lo:.3f},{hi:.3f}]  {t['v']}")
    inj = [t for k, t in K.items() if k not in EXP]; a = sum(t["ok"] for t in inj); b = sum(t["n"] for t in inj); lo, hi = cp(a, b)
    print(f"  all injected kinds: PASS {a}/{b} CP95[{lo:.3f},{hi:.3f}]; exact restore (injector readback) {nexact}/{ninj}; counters {tot}")
    q = lambda x: f"n={len(x)} median={st.median(x):.0f} p95={sorted(x)[int(0.95 * (len(x) - 1))]} max={max(x)}" if x else "n=0"
    print(f"  hw_scan_us (request release -> capture): {q(scan)};  hw_cor_us (capture -> correction done): {q(cor)}")
