#!/usr/bin/env python3
"""sem_compare.py <adj_<tag>.csv> <semlist.tcl> <scrubber log> [more scrubber logs]
Event-by-event head-to-head on the same events: scrubber verdict (VLE lines of its campaign logs; several logs =
repeats) vs SEM (adjudicated: CORRECTED + clean readback). Splits by shape: max bits in one frame (1 = one bit per
frame, >=2 = multi-bit-per-frame = where the 2-D code should differ)."""
import csv, re, sys, collections
adj, lf, logs = sys.argv[1], sys.argv[2], sys.argv[3:]
txt = open(lf).read()
body = re.search(r"set EVENTS \{\n(.*?)\n\}", txt, re.S).group(1).splitlines()
shape = {}
for line in body:
    name = line.strip().lstrip("{").split()[0]
    fr = collections.Counter()
    for f, w, m in re.findall(r"\{(0x[0-9A-Fa-f]+) (\d+) (0x[0-9A-Fa-f]+)\}", line): fr[f] += bin(int(m, 16)).count("1")
    shape[name] = max(fr.values()) if fr else 0
scr = collections.defaultdict(list)
for lg in logs:
    for l in open(lg, errors="replace"):
        if l.startswith("VLE,") and not l.startswith("VLE,name"):
            t = l.rstrip().split(","); scr[t[1]].append(t[26] if len(t) > 26 else "?")
sem = collections.defaultdict(list)
for r in csv.DictReader(open(adj)):
    if r["verdict"] in ("", "None", "NOTRUN", "SKIP_SELF") or r.get("planted") != "yes": continue
    ok = r["verdict"] == "CORRECTED" and r["adj_rc"] == "0"
    sem[r["name"]].append("C" if ok else (r["verdict"] if r["adj_rc"] != "0" or r["verdict"] != "CORRECTED" else "DIRTY"))
tab = collections.Counter(); diff = []
for n in sem:
    if n not in scr: continue
    sc = scr[n]; sc_ok = [v == "CORRECTED" for v in sc if v not in ("VOID", "NOTLANDED")]
    if not sc_ok: continue
    s_ok = all(v == "C" for v in sem[n]); c_ok = all(sc_ok)
    k = ("multi" if shape.get(n, 0) >= 2 else "single/frame", c_ok, s_ok); tab[k] += 1
    if c_ok != s_ok: diff.append((n, shape.get(n), sc, sem[n]))
print("shape            scrubber  SEM   events")
for k in sorted(tab): print(f"{k[0]:16s} {'C' if k[1] else 'F':8s}  {'C' if k[2] else 'F':4s}  {tab[k]}")
for sh in ("single/frame", "multi"):
    n = sum(v for k, v in tab.items() if k[0] == sh)
    print(f"{sh}: n={n} scrubber corrected {sum(v for k,v in tab.items() if k[0]==sh and k[1])}, SEM corrected {sum(v for k,v in tab.items() if k[0]==sh and k[2])}, "
          f"SEM-only {sum(v for k,v in tab.items() if k[0]==sh and k[2] and not k[1])}, scrubber-only {sum(v for k,v in tab.items() if k[0]==sh and k[1] and not k[2])}")
print("differences (name, max bits/frame, scrubber verdicts, SEM):")
for d in diff[:40]: print("  ", d)
