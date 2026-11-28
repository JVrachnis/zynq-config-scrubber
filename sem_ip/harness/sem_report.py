#!/usr/bin/env python3
"""sem_report.py <hout> <tag> <semlist.tcl> <vec|events>
Per-row adjudication of a sem_drive.sh run: SEM's verdict (status pins) + the JTAG readback that followed the row
(block readback, stop-row readback, or bisect) + landing check from SEM's own report (claims >= planted bits).
Prints a summary (k/n, Clopper-Pearson 95 %, latencies, wrong writes) and writes <hout>/adj_<tag>.csv."""
import csv, glob, os, re, sys, statistics
from math import comb

def cp(k, n, a=0.05):
    if n == 0: return (0.0, 1.0)
    def bet(p):  # P(X>=k) and P(X<=k) via exact binomial, bisection
        return p
    def cdf(x, p): return sum(comb(n, i) * p**i * (1-p)**(n-i) for i in range(0, x+1))
    def solve(f, lo=0.0, hi=1.0):
        for _ in range(60):
            m = (lo+hi)/2
            if f(m): hi = m
            else: lo = m
        return (lo+hi)/2
    lo = 0.0 if k == 0 else solve(lambda p: 1 - cdf(k-1, p) >= a/2)
    hi = 1.0 if k == n else solve(lambda p: cdf(k, p) <= a/2)
    return (lo, hi)

hout, tag, lf, form = sys.argv[1:5]
txt = open(lf).read()
key = "VEC" if form == "vec" else "EVENTS"
body = re.search(r"set %s \{\n(.*?)\n\}" % key, txt, re.S).group(1).splitlines()
pred = {k: v for k, v in re.findall(r"^\s+(\S+) \{([CU] [CU])", txt.split("array set PRED")[1], re.M)} if "array set PRED" in txt else {}
arm = "R" if tag.startswith("R_") else "ER"
rows = {}
for i, line in enumerate(body, 1):
    if form == "vec":
        t = line.strip().strip("{}").split()
        F, W, M, kind = int(t[0], 16), int(t[1]), int(t[2], 16), t[3]
        ups = [(F, W, M)]; name = f"row{i}:{kind}"; p = t[7] if arm == "R" else t[8]
    else:
        name = line.strip().lstrip("{").split()[0]; kind = "event"
        ups = [(int(a, 16), int(b), int(c, 16)) for a, b, c in re.findall(r"\{(0x[0-9A-Fa-f]+) (\d+) (0x[0-9A-Fa-f]+)\}", line)]
        pp = pred.get(name, "? ?").split(); p = pp[0] if arm == "R" else pp[1]
    bits = {(f, w, b) for f, w, m in ups for b in range(32) if (m >> b) & 1}
    rows[i] = dict(idx=i, name=name, kind=kind, bits=bits, pred=p)
# SEM rows
for r in csv.reader(open(os.path.join(hout, f"rows_{tag}.csv"), errors="replace")):
    if len(r) < 4 or r[2] == "idx": continue
    i = int(r[2])
    if r[3] == "skip": rows[i].update(verdict="SKIP_SELF"); continue
    cols = "arm reprog nbits planted inj_fail verdict ncorr nunc inj2obs_us det_us corr_us unc_us host_ms txfull ovf status claims mon".split()
    d = dict(zip(cols, r[3:3+len(cols)]))
    rows[i].update(d)
# which readback followed each row: c_<tag>_<start>.log
def rbinfo(name):
    f = os.path.join(hout, name + ".log")
    if not os.path.exists(f): return None
    s = open(f, errors="replace").read()
    m = re.findall(r"finished .* rc=(\d+)", s); adj = re.findall(r"^ADJ (.*)$", s, re.M)
    return dict(rc=int(m[-1]) if m else None, adj=adj[-1] if adj else "", log=name)
for cl in sorted(glob.glob(os.path.join(hout, f"c_{tag}_*.log")), key=lambda x: int(x.rsplit("_", 1)[1][:-4])):
    s = open(cl, errors="replace").read()
    idxs = [int(x) for x in re.findall(r"^SEMROW,[^,]*,(\d+),", s, re.M) if True]
    stop = re.findall(r"^STOP_FOR_RB (\d+)", s, re.M)
    start = int(cl.rsplit("_", 1)[1][:-4])
    rb = rbinfo(f"rb_{tag}_row{stop[-1]}") if stop else rbinfo(f"rb_{tag}_blk{start}")
    for i in idxs:
        if i not in rows: continue
        if stop and i != int(stop[-1]) and rb:
            # stop-row readback (PLANTED = the stop row's bits): an earlier row of the segment is clean unless the
            # readback holds a bit outside the stop row's planted set that is not in the stop row's frames
            wl = re.findall(r"'([^']*)'", rb["adj"].split("wrong_list=")[-1]) if "wrong_list=" in rb["adj"] else []
            amb = [w for w in wl if "planted-frame" not in w]
            rows[i]["rb"] = dict(rc=(1 if amb else 0) if rb["adj"] else rb["rc"], adj=("ambiguous " + str(amb)) if amb else "", log=rb["log"] + "(segment)")
        else: rows[i]["rb"] = rb
for i in rows:
    b = rbinfo(f"rb_{tag}_bis{i}")
    if b: rows[i]["bis"] = b
def claims(mon):
    """SEM's corrected bits from its monitor text: per 'PA <far>' block, the WD/BT pairs between COR and END (hex)"""
    s = (mon or "").replace("\\r", "\r"); out = set()
    for part in s.split("PA ")[1:]:
        m = re.match(r"([0-9A-Fa-f]+)", part)
        if not m or "COR" not in part: continue
        seg = part[part.index("COR"):]; seg = seg[:seg.index("END")] if "END" in seg else seg
        for wd, bt in re.findall(r"WD\s+([0-9A-Fa-f]+)\s+BT\s+([0-9A-Fa-f]+)", seg):
            out.add((int(m.group(1), 16) & 0x3FFFFFF, int(wd, 16), int(bt, 16)))
    return out
out = []
for i in sorted(rows):
    r = rows[i]; v = r.get("verdict", "NOTRUN")
    rb = r.get("rb"); bis = r.get("bis")
    if bis: adjrc, how = bis["rc"], "bisect"
    elif rb: adjrc, how = rb["rc"], rb["log"]
    else: adjrc, how = None, "-"
    cl = claims(r.get("mon"))
    land = "claims>=planted" if r["bits"] and r["bits"] <= cl else ("claims_partial" if cl & r["bits"] else "no_claim")
    r.update(adjrc=adjrc, adjhow=how, land=land, adj=(bis or rb or {}).get("adj", ""))
    out.append(r)
with open(os.path.join(hout, f"adj_{tag}.csv"), "w", newline="") as fh:
    w = csv.writer(fh); w.writerow("idx name kind nbits planted pred verdict ncorr nunc det_us corr_us adj_rc adj_how landing adj".split())
    for r in out: w.writerow([r["idx"], r["name"], r["kind"], len(r["bits"]), r.get("planted"), r["pred"], r.get("verdict"), r.get("ncorr"), r.get("nunc"),
                              r.get("det_us"), r.get("corr_us"), r["adjrc"], r["adjhow"], r["land"], r["adj"]])
# summary
def stats(v):
    v = sorted(v)
    if not v: return "n=0"
    return "n=%d median %.1f p95 %.1f max %.1f" % (len(v), statistics.median(v), v[min(len(v)-1, int(0.95*len(v)+0.5)-1)], v[-1])
inj = [r for r in out if r["kind"] not in ("sham", "ctrl", "self") and r.get("verdict") not in (None, "NOTRUN", "SKIP_SELF")]
print(f"== {tag}: rows in list {len(rows)}, run {sum(1 for r in out if r.get('verdict') not in (None,'NOTRUN'))}")
kinds = sorted({r["kind"] for r in out})
for k in kinds:
    R = [r for r in out if r["kind"] == k and r.get("verdict") not in (None, "NOTRUN")]
    vc = {}
    for r in R: vc[r.get("verdict")] = vc.get(r.get("verdict"), 0) + 1
    good = [r for r in R if r.get("verdict") == "CORRECTED" and r["adjrc"] == 0]
    pl = [r for r in R if r.get("planted") == "yes"]
    lo, hi = cp(len(good), len(pl))
    print(f"  {k:11s} verdicts {vc}  corrected&clean {len(good)}/{len(pl)} [{lo:.3f}, {hi:.3f}]  landing-by-claims {sum(1 for r in pl if r['land']=='claims>=planted')}/{len(pl)}")
pl = [r for r in inj if r.get("planted") == "yes"]
good = [r for r in pl if r.get("verdict") == "CORRECTED" and r["adjrc"] == 0]
lo, hi = cp(len(good), len(pl))
print(f"  ALL injected: corrected&clean {len(good)}/{len(pl)} [{lo:.3f}, {hi:.3f}]")
predC = [r for r in pl if r["pred"] == "C"]; predU = [r for r in pl if r["pred"] == "U"]
agree = sum(1 for r in pl if (r["pred"] == "C") == (r in good))
print(f"  prediction (pre-registered SEM_{arm}): C {len(predC)} U {len(predU)}; agreement {agree}/{len(pl)}; "
      f"pred C but not corrected: {[r['name'] for r in predC if r not in good][:12]}; pred U but corrected: {[r['name'] for r in predU if r in good][:12]}")
fl = lambda x: float(x) if x not in (None, "", "-") else None
det = [fl(r.get("det_us")) for r in good if fl(r.get("det_us")) is not None]
cor = [fl(r.get("corr_us")) for r in good if fl(r.get("corr_us")) is not None]
dur = [fl(r.get("corr_us")) - fl(r.get("det_us")) for r in good if fl(r.get("corr_us")) is not None and fl(r.get("det_us")) is not None]
print(f"  latency from Enter-Observation: detection {stats(det)}; first correction done {stats(cor)}; first-frame correction duration {stats(dur)} (us)")
unc = [r for r in pl if r.get("verdict") == "UNCORRECTABLE"]
print(f"  UNCORRECTABLE {len(unc)}; MISSED {sum(1 for r in pl if r.get('verdict')=='MISSED')}; HUNG {sum(1 for r in pl if r.get('verdict')=='HUNG')}; "
      f"CORRECTED but readback dirty {sum(1 for r in pl if r.get('verdict')=='CORRECTED' and r['adjrc'] not in (0,))}")
wrong = [(r["name"], r["adj"]) for r in out if "wrong=" in r["adj"] and not re.search(r"wrong=0\b", r["adj"])]
print(f"  readbacks with wrong (unplanted) bits: {len(wrong)} {wrong[:5]}")
sc = [r for r in out if r["kind"] in ("sham", "ctrl")]
print(f"  sham/ctrl: {len(sc)} rows, false corrections {sum(1 for r in sc if r.get('verdict','').endswith('_FP'))}")
