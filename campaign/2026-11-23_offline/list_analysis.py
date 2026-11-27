#!/usr/bin/env python3
"""Q5: composition of the three self-upset target lists, corrected for the one-frame .ebd offset.

selfupset_ebd.py reads the .ebd one frame early (ebd_align.py), so a list entry (F, w, b, ebd1) really says
"bit (w, b) of frame F-1 is essential".  The TRUE essential map of the listed columns can therefore be rebuilt
from the list itself:  true_essential(F, w, b) <=> (F+1, w, b, ebd1) is in the list   (F, F+1 in the same column).
For s4g64 this reconstruction is checked against the regenerated .ebd.
"""
import re, sys, glob, collections
from bitdec import Db, far_fields
ROOT = "/home/jvra/Unipi/fpgaMaster"
LIST = {"test": "vivado/selfupset_targets.tcl.out", "prod": "vivado/selfupset_targets_prod.tcl.out",
        "s4g64": "vivado/selfupset_targets_s4g64.tcl.out"}
RUNS = {"test": ["05_supervised.log", "05b_supervised.log"], "prod": ["05c_supervised_prod.log"], "s4g64": ["05d_supervised_s4.log"]}
db = Db()
ncol = {}
def nminors(far):
    k = far >> 7
    if k not in ncol: ncol[k] = max((m0 + n for _, m0, n, *_ in db.bycol.get(k, [])), default=0)
    return ncol[k]
def kind(far, w):
    """resource class of a bit from the tile grid"""
    m = far & 127; tys = {ty for _, ty, _, rf, _ in db.locate(far, w, 0)}
    if w == 50: return "HCLK/clock row"
    if m < 26: return "INT routing"
    if any(t.startswith("CLB") for t in tys): return "CLB (LUT/FF/carry cfg)"
    if any(t.startswith("BRAM") for t in tys): return "BRAM cfg"
    if any(t.startswith("DSP") for t in tys): return "DSP cfg"
    return "other"
def load_list(fn):
    e1, e0 = set(), set()
    for l in open(fn):
        p = l.split()
        if len(p) >= 4 and p[0].startswith("0x"):
            (e1 if p[3] == "ebd1" else e0).add((int(p[0], 16), int(p[1]), int(p[2])))
    return e1, e0
def true_ess(e1, t):
    """True/False, or None when F+1 is outside the column (last minor) - cannot be reconstructed"""
    far, w, b = t
    if (far & 127) + 1 >= nminors(far): return None
    return (far + 1, w, b) in e1
def main():
    out = {}
    for build, fn in LIST.items():
        e1, e0 = load_list(f"{ROOT}/{fn}")
        cols = collections.Counter(((f >> 22) & 1, (f >> 7) & 1023) for f, _, _ in e1)
        te = collections.Counter(true_ess(e1, t) for t in e1)
        tc = collections.Counter(true_ess(e1, t) for t in e0)
        print(f"\n=== {build}: {len(e1)} 'essential' + {len(e0)} control entries; columns (half,col): "
              f"top {sorted(c for h, c in cols if h == 0)} bottom {sorted(c for h, c in cols if h == 1)}")
        n = te[True] + te[False]
        print(f"   list entries tagged ebd1 that are TRULY essential: {te[True]}/{n} = {100*te[True]/n:.1f}%  (undeterminable, last minor: {te[None]})")
        n = tc[True] + tc[False]
        if n: print(f"   control entries (tagged ebd0) that are truly essential: {tc[True]}/{n} = {100*tc[True]/n:.1f}%")
        kc = collections.Counter(kind(f, w) for f, w, _ in e1)
        print("   by resource class (tagged list):", {k: f"{100*v/len(e1):.1f}%" for k, v in kc.most_common()})
        rows = []
        for lg in RUNS[build]:
            for l in open(f"{ROOT}/campaign/2026-09-04_night/{lg}", errors="replace"):
                p = l.strip().split(",")
                if p[0] != "CSV" or p[1] == "idx": continue
                t = (int(p[2], 16), int(p[3]), int(p[4])); tag = "ebd1" if t in e1 else "ebd0" if t in e0 else "?"
                rows.append((t, tag, p[5], true_ess(e1, t)))
        print(f"   supervisor trials ({'+'.join(RUNS[build])}): {len(rows)}")
        for label, sel in (("tagged ebd1", lambda r: r[1] == "ebd1"), ("tagged ebd0 (control)", lambda r: r[1] == "ebd0"),
                           ("TRULY essential", lambda r: r[3] is True), ("truly NON-essential", lambda r: r[3] is False),
                           ("undeterminable", lambda r: r[3] is None)):
            s = [r for r in rows if sel(r)]; v = collections.Counter(r[2] for r in s)
            if s: print(f"     {label:24} n={len(s):3d} alive={v['alive']:3d} DEAD={v['DEAD']:2d} BLIND={v['BLIND']:2d} fatal={100*(v['DEAD']+v['BLIND'])/len(s):5.1f}%")
        fat = [r for r in rows if r[2] != "alive"]
        print("   fatal trials by (half,col) / class / true-essential:")
        for (t, tag, v, te_) in fat:
            ff = far_fields(t[0]); tiles = [n for n, ty, *_ in db.locate(*t) if ty.startswith("INT") or ty.startswith("HCLK") or True]
            print(f"     0x{t[0]:06X} w{t[1]:3d} b{t[2]:2d} {v:5} tag={tag} true_ess={te_} h{ff['half']} col{ff['col']:2d} m{ff['minor']:2d} {kind(t[0], t[1])} {tiles}")
        ft = collections.Counter(((r[0][0] >> 22) & 1, (r[0][0] >> 7) & 1023) for r in fat)
        al = collections.Counter(((r[0][0] >> 22) & 1, (r[0][0] >> 7) & 1023) for r in rows)
        print("   per column fatal/trials:", {f"h{h}c{c}": f"{ft[(h,c)]}/{al[(h,c)]}" for (h, c) in sorted(al)})
        out[build] = (e1, e0)
    # directed bits whose true essential flag can be rebuilt from the lists
    print("\n=== directed bits: true essential flag rebuilt from each build's own list")
    for build, a in [("prod", "401405:66:3"), ("prod", "40158E:41:5"), ("s4g64", "400D16:34:11"), ("test", "401405:66:3"), ("s4g64", "401405:66:3")]:
        far, w, b = a.split(":"); t = (int(far, 16), int(w), int(b)); e1, e0 = out[build]
        print(f"   {build:5} 0x{t[0]:06X} w{t[1]} b{t[2]}: script said {'essential' if t in e1 else 'NON-essential'}; "
              f"corrected (entry of frame+1): {true_ess(e1, t)}")

if __name__ == "__main__":
    main()
