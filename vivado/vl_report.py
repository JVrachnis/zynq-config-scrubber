#!/usr/bin/env python3
"""Summarise verdict-layer logs (VL / VLE / VLS / LAT rows of lib.tcl-based campaigns).

  vl_report.py LOG [LOG ...]

Per log: the provenance header, counts per verdict (and per vector kind), the PASS /
CORRECTED rate among PLANTED trials only with a 95 % Clopper-Pearson interval, the control
arms, and the hardware latency columns. Labels are fixed here so that no report can print a
poll figure as a latency again:
  hw_scan_us        request released -> capture, hardware us (inject_timed)   = detection latency
  hw_cor_us         capture -> correction done, hardware us (4 us steps)
  hw_det_us         Start -> capture INCLUDING ~33 ms host hold               = not a latency
  jtag_first_ms_ub  host poll, upper bound with a 4-6 ms floor                = not a latency
Self-test: vl_report.py --selftest
"""
import sys, math, statistics as st, collections

def cp(k, n, a=0.05):
    """Clopper-Pearson interval via bisection on the binomial CDF (no scipy)"""
    if n == 0: return (0.0, 1.0)
    def cdf(p, k):
        return sum(math.comb(n, i) * p**i * (1 - p)**(n - i) for i in range(0, k + 1))
    def solve(f, lo=0.0, hi=1.0):
        for _ in range(60):
            mid = (lo + hi) / 2
            if f(mid): lo = mid
            else: hi = mid
        return (lo + hi) / 2
    lo = 0.0 if k == 0 else solve(lambda p: 1 - cdf(p, k - 1) < a / 2)
    hi = 1.0 if k == n else solve(lambda p: cdf(p, k) > a / 2)
    return lo, hi

def stats(v):
    v = sorted(v)
    return f"n={len(v)} min={v[0]} median={st.median(v):g} p95={v[min(len(v)-1, int(0.95*len(v)))]} max={v[-1]}" if v else "n=0"

def rows(lines, tag):
    hdr = None; out = []
    for l in lines:
        if l.startswith(tag + ","):
            p = l.rstrip("\n").split(",")
            if hdr is None: hdr = p[1:]; continue
            if p[1:] == hdr: continue
            out.append(dict(zip(hdr, p[1:])))
    return out

def rate(k, n, what):
    lo, hi = cp(k, n)
    return f"{what}: {k}/{n} = {100*k/n:.1f} % [{100*lo:.1f}, {100*hi:.1f}]" if n else f"{what}: 0/0"

def report(path):
    lines = open(path, errors="replace").read().splitlines()
    print(f"==== {path}")
    for l in lines:
        if l.startswith("# HDR") or l.startswith("# vectors") or l.startswith("# events") or l.startswith("# list"): print("  " + l[:230])
    vl = rows(lines, "VL")
    if vl:
        c = collections.Counter(r["verdict"] for r in vl); print("  VL rows:", len(vl), dict(c))
        inj = [r for r in vl if r["arm"] == "inj" and r.get("kind", "-") not in ("neg_refuse", "neg_masked")]
        planted = [r for r in inj if r["planted"] == "yes" and r["verdict"] in ("PASS", "FAIL")]
        print("  " + rate(sum(r["verdict"] == "PASS" for r in planted), len(planted), "PASS among planted injections"))
        print(f"  not counted: VOID {c.get('VOID', 0)}, REFUSED {sum(r['verdict']=='REFUSED' for r in inj)}, NOTLANDED {sum(r['verdict']=='NOTLANDED' for r in inj)}; rows after a reprogram: {sum(r['reprog']=='1' for r in vl)}")
        for kind, want in (("sham", "SHAM_OK"), ("ctrl", "CTRL_OK"), ("neg_refuse", "REFUSED"), ("neg_masked", "NOTLANDED")):
            k = [r for r in vl if r.get("kind") == kind]
            if k: print(f"  control arm {kind:10s}: {sum(r['verdict']==want for r in k)}/{len(k)} came out {want}")
        for col, label in (("hw_scan_us", "detection latency: request-release -> capture, hardware us"), ("hw_cor_us", "correction: capture -> done, hardware us"),
                           ("hw_det_us", "Start -> capture incl. ~33 ms host hold (NOT a latency), us"), ("jtag_first_ms_ub", "host poll, UPPER BOUND with 4-6 ms floor (NOT a latency), ms")):
            v = [int(r[col]) for r in planted if r["verdict"] == "PASS" and r.get(col, "-") not in ("-", "-1")]
            if v: print(f"  {label}: {stats(v)}")
        slow = [r for r in planted if r.get("ecdone_d", "-") not in ("-",) and int(r["ecdone_d"]) > 1]
        if slow: print(f"  rows needing more than one correction cycle: {len(slow)}: " + ", ".join(f"{r['far']} w{r['word']} (ecdone+{r['ecdone_d']}, raw+{r['raw_d']})" for r in slow[:8]))
    ev = rows(lines, "VLE")
    if ev:
        c = collections.Counter(r["verdict"] for r in ev); n = len(ev); pl = [r for r in ev if r["verdict"] in ("CORRECTED", "FAILED")]
        print("  VLE events:", n, dict(c))
        print("  " + rate(len(pl), n, "fully planted")); print("  " + rate(sum(r["verdict"] == "CORRECTED" for r in pl), len(pl), "CORRECTED among fully planted"))
        sh = [r for r in pl if r["seen_held"] != "-"]
        if sh: print(f"  capture-latch 'seen while held' vs frames landed (planted events): {sum(int(r['seen_held']) for r in sh)} of {sum(int(r['nlanded']) for r in sh)} frames - the latch is not landing evidence")
    sup = rows(lines, "VLS")
    if sup:
        for kind in sorted({r["kind"] for r in sup}):
            k = [r for r in sup if r["kind"] == kind]; c = collections.Counter(r["verdict"] for r in k)
            fatal = sum(v for x, v in c.items() if x in ("DEAD", "BLIND")); valid = sum(v for x, v in c.items() if x not in ("VOID", "REFUSED", "NOTLANDED"))
            print(f"  VLS arm {kind:9s}: n={len(k)} {dict(c)}   " + rate(fatal, valid, "fatal (DEAD+BLIND) among valid"))
    lat = rows(lines, "LAT")
    if lat:
        b = [int(r["B_hw_scan_us"]) for r in lat if r["B_verdict"] == "PASS" and r["B_hw_scan_us"] != "-"]
        a = [int(r["A_hw_det_us"]) for r in lat if r["A_verdict"] == "PASS" and r["A_hw_det_us"] != "-"]
        print(f"  LAT B hw_scan_us (detection latency, hardware): {stats(b)}"); print(f"  LAT A hw_det_us (incl. host hold, NOT a latency): {stats(a)}")
    for l in lines:
        if l.startswith("=== ") and "VL" in l or l.startswith("=== REPLAY") or l.startswith("PASS frames_ctr"): print("  " + l[:230])

def selftest():
    lo, hi = cp(148, 150); ok = abs(lo - 0.953) < 0.002 and abs(hi - 0.998) < 0.002          # METHODS_AUDIT row 27: [95.3, 99.8]
    lo2, hi2 = cp(0, 20); ok &= lo2 == 0 and abs(hi2 - 0.168) < 0.002
    print(f"Clopper-Pearson 148/150 -> [{100*lo:.1f}, {100*hi:.1f}] (expect [95.3, 99.8]); 0/20 -> [0, {100*hi2:.1f}] (expect 16.8)")
    L = ["VL,idx,far,word,mask,arm,planted,verdict,reprog,kind,hw_scan_us,ecdone_d,raw_d", "VL,1,0x1,2,0x8,inj,yes,PASS,0,single,1200,1,3",
         "VL,2,0x1,2,0x8,inj,no,NOTLANDED,0,single,-,0,0", "VL,3,0x1,2,0x8,inj,yes,FAIL,0,single,-,5,9", "VL,4,0x1,2,0x0,sham,sham,SHAM_OK,0,sham,-,0,0"]
    r = rows(L, "VL"); pl = [x for x in r if x["planted"] == "yes"]
    ok &= len(r) == 4 and len(pl) == 2
    print("row parser: 4 rows, 2 planted ->", len(r), len(pl)); print("vl_report selftest", "ok" if ok else "FAILED"); sys.exit(0 if ok else 1)

if __name__ == "__main__":
    if "--selftest" in sys.argv: selftest()
    if len(sys.argv) < 2: sys.exit(__doc__)
    for p in sys.argv[1:]: report(p)
