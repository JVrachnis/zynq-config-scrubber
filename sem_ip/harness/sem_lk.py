#!/usr/bin/env python3
"""sem_lk.py <hout> <arm> <semlist.tcl> [scrubber S2 logs...] - per-event table of the capacity runs (sem_rb.sh event):
landing (held readback) rc, SEM status after Observation (POSTOBS), correction readback rc / ADJ, vs the scrubber."""
import glob, os, re, sys, collections
hout, arm, lf = sys.argv[1:4]; logs = sys.argv[4:]
txt = open(lf).read()
pred = {k: v.split() for k, v in re.findall(r"^\s+(\S+) \{([CU] [CU])", txt.split("array set PRED")[1], re.M)}
scr = collections.defaultdict(list)
for lg in logs:
    for l in open(lg, errors="replace"):
        if l.startswith("VLE,") and not l.startswith("VLE,name"):
            t = l.rstrip().split(","); scr[t[1]].append(t[26])
res = collections.defaultdict(list); lat = []
for f in sorted(glob.glob(os.path.join(hout, f"{arm}_LK_rep*_*.log"))):
    if f.endswith("_vivado.log"): continue
    s = open(f, errors="replace").read(); name = re.sub(r"^.*_LK_rep\d+_", "", os.path.basename(f)[:-4])
    m = re.search(r"landing rc=(\d+) correction rc=(\d+)", s)
    po = re.search(r"POSTOBS observe=\d status=(\S+) ncorr=(\d+) nunc=(\d+) det_us=(\S+) corr_us=(\S+)", s)
    adj = re.findall(r"^ADJ (.*)$", s, re.M)
    if not m or not po: res[name].append(("INCOMPLETE", "", "")); continue
    land, corr = int(m.group(1)), int(m.group(2)); nunc = int(po.group(3)); ncorr = int(po.group(2))
    v = "UNCORRECTABLE" if nunc else ("CORRECTED" if ncorr else "MISSED")
    ok = (v == "CORRECTED" and corr == 0)
    res[name].append((("C" if ok else v + ("" if corr == 0 else "/rb-dirty")) if land == 0 else "NOTLANDED", f"ncorr={ncorr} nunc={nunc} det={po.group(4)} corr={po.group(5)}", adj[-1] if adj else ""))
    if ok and po.group(4) != "-": lat.append((float(po.group(4)), float(po.group(5))))
print(f"| event | SEM_{arm} pred | SEM_{arm} (3 reps, landing+correction by JTAG) | SEM status (last rep) | scrubber r119d S2 |")
print("|---|---|---|---|---|")
for n in pred:
    r = res.get(n, [])
    p = pred[n][0 if arm == "R" else 1]
    print(f"| `{n}` | {p} | {' '.join(x[0] for x in r)} | {r[-1][1] if r else ''}; {r[-1][2] if r else ''} | {' '.join(scr.get(n, ['-']))} |")
tot = sum(len(v) for v in res.values()); okn = sum(1 for v in res.values() for x in v if x[0] == "C")
print(f"\nSEM_{arm}: corrected (clean readback) {okn}/{tot} event runs; landing failures {sum(1 for v in res.values() for x in v if x[0]=='NOTLANDED')}")
if lat: print("latency from Enter-Observation (corrected): det median %.1f us, first correction done median %.1f us" % (sorted(a for a,_ in lat)[len(lat)//2], sorted(b for _,b in lat)[len(lat)//2]))
