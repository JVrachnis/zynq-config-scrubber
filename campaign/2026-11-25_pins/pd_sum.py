#!/usr/bin/env python3
"""pd_sum.py [logs...]  - summary of the pins-only supervisor block (PSUP rows of pins_sup.tcl; default PD_sup_b*.log).
Truth label = verdict of the AXI supervisor + readback (column 7). Pins-only coverage of the fatals with an exact
(Clopper-Pearson) 95 % interval; pin alarms in the non-fatal trials (false alarms) per arm."""
import sys, glob, re
from math import comb
def cp(k, n, a=0.05):
    if n == 0: return (0.0, 1.0)
    def cdf(p, k): return sum(comb(n, i) * p**i * (1 - p)**(n - i) for i in range(k + 1))
    def solve(f, lo=0.0, hi=1.0):
        for _ in range(60):
            m = (lo + hi) / 2
            if f(m): lo = m
            else: hi = m
        return (lo + hi) / 2
    lo = 0.0 if k == 0 else solve(lambda p: 1 - cdf(p, k - 1) < a / 2)
    hi = 1.0 if k == n else solve(lambda p: cdf(p, k) > a / 2)
    return (lo, hi)
def pc(k, n): lo, hi = cp(k, n); return f"{k}/{n} = {100.0 * k / n if n else 0:.1f} % (CP 95 %: {100 * lo:.1f}..{100 * hi:.1f} %)"
rows = {}
for f in sorted(sys.argv[1:] or glob.glob("PD_sup_b*.log")):
    for l in open(f, errors="replace"):
        if l.startswith("PSUP,"):
            p = l.rstrip("\n").split(",")
            rows[int(p[1])] = dict(idx=int(p[1]), far=p[2], word=p[3], bit=p[4], arm=p[5], kind=p[6], verdict=p[7], axi=p[8], axi_ms=int(p[9]),
                                   first=p[10], pin_ms=int(p[11]), hb_ms=int(p[12]), sf_ms=int(p[13]), back_ms=int(p[14]), checks=int(p[15]),
                                   edge0=int(p[16]), ttc_d=int(p[17]), obs=int(p[18]), rest=",".join(p[19:]), log=f)
R = [rows[k] for k in sorted(rows)]
FATAL = lambda r: r["verdict"] in ("DEAD", "BLIND", "ALIVE_UNHEALED") or "_FP" in r["verdict"]
print(f"trials {len(R)}; VOID {sum(r['verdict'] == 'VOID' for r in R)}")
for kind in ("essential", "sham", "ctrl"):
    K = [r for r in R if r["kind"] == kind]; c = {}
    for r in K: c[r["verdict"]] = c.get(r["verdict"], 0) + 1
    nf = [r for r in K if not FATAL(r) and r["verdict"] != "VOID"]; fa = [r for r in nf if r["first"] != "-"]
    print(f"arm {kind:9s} n={len(K):3d} " + "  ".join(f"{k}={v}" for k, v in sorted(c.items())) + f" | pin alarms in the {len(nf)} non-fatal trials: {pc(len(fa), len(nf))}")
    for r in fa: print(f"   PIN ALARM WITHOUT FATAL idx {r['idx']} {r['far']} w{r['word']} b{r['bit']} {r['verdict']} pin={r['first']}@{r['pin_ms']} hb={r['hb_ms']} sf={r['sf_ms']} {r['rest']}")
E = [r for r in R if r["kind"] == "essential" and r["verdict"] != "VOID"]; F = [r for r in E if FATAL(r)]
print(f"essential: fatal {pc(len(F), len(E))}")
hit = [r for r in F if r["first"] != "-"]; hb = [r for r in F if r["hb_ms"] >= 0]; sf = [r for r in F if r["sf_ms"] >= 0]
print(f"PINS-ONLY COVERAGE of the fatals: {pc(len(hit), len(F))}; by HEARTBEAT {pc(len(hb), len(F))}; by SELF_FAULT {pc(len(sf), len(F))}")
ed = [r for r in F if r["edge0"] > 0]; print(f"   edge latch empty at >= 1 check: {len(ed)}/{len(F)} fatals (the same set as HEARTBEAT: {sorted(r['idx'] for r in ed) == sorted(r['idx'] for r in hb)})")
before = [r for r in hit if r["pin_ms"] <= r["axi_ms"]]; print(f"   pin alarm before or at the host alarm: {len(before)}/{len(F)}")
print("| trial | bit | host verdict, alarm ms ub | pin alarm (first), ms ub | HB ms ub | SF ms ub | HB back | edge0/checks | TTC | end state |")
print("|---|---|---|---|---|---|---|---|---|---|")
for r in F:
    m = re.search(r"capf=(\w+),live=(\w+),holds=([^,]*),\{(.*)\}", r["rest"]); live = m.group(4) if m else "?"
    sk = re.search(r"skip=(\d)", live); wd = re.search(r"wd=(\d)", live)
    print(f"| {r['idx']} | {r['far']} w{r['word']} b{r['bit']} | {r['verdict']} {r['axi_ms']} | {'**none**' if r['first'] == '-' else r['first'] + ' ' + str(r['pin_ms'])} | {r['hb_ms']} | {r['sf_ms']} | {r['back_ms']} | {r['edge0']}/{r['checks']} | {r['ttc_d']} | capf={m.group(1) if m else '?'} live={m.group(2) if m else '?'} skip_active={sk.group(1) if sk else '?'} wd_fires={wd.group(1) if wd else '?'} holds={m.group(3) if m else '?'} |")
ok = [r for r in R if not FATAL(r) and r["verdict"] != "VOID"]
if ok: print(f"non-fatal trials: edge latch empty in {sum(r['edge0'] > 0 for r in ok)}/{len(ok)}; TTC count per trial min {min(r['ttc_d'] for r in ok)} max {max(r['ttc_d'] for r in ok)}; pin checks per trial min {min(r['checks'] for r in ok)} max {max(r['checks'] for r in ok)}")
