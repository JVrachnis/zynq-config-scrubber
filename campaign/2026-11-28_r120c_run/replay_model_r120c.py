#!/usr/bin/env python3
"""replay_model.py - does the S4 (Rev 1.17d) replay model disagreement come from relocation?

Read-only. Compares, for every event replayed in
campaign/2026-11-28_r120c_run/S4_01 (first 300 events of the relocated list):
  original layout  (vivado/replay_events_S2.tcl, the list gen_replay.py --retarget read)
  relocated layout (lists/replay_events_S2_pne_r120c_test.tcl, what the board got)
and evaluates on BOTH layouts:
  P_old  gen_replay.predict(): multi-bit frame must be ALONE in its subgroup (minor mod S)
         -> the _p0/_p1 tag in the event name, the "pred" column of the RPL lines
  P_seq  FINDINGS 16.3 rule: at most one MULTI-bit frame per subgroup (single-bit
         frames are ECC-repaired first) = coverage_v2.legacy_both
  P_rtl  coverage_v2.classify_2d: RTL decision table rows 1-7 iterated to a fixed point
         (the model behind the 99.88 % figure), S=2, G=64
against the board verdict (RPL lines of S4_01).
usage: nice -n 19 python3 replay_model.py [out.csv]
"""
import re, sys, os, csv
sys.dont_write_bytecode = True   # never write .pyc into the (read-only) repo
REPO = "/home/jvra/Unipi/fpgaMaster-int"
sys.path.insert(0, REPO + "/campaign/2026-09-01_validation")
import coverage_v2 as C2

RUN = REPO + "/campaign/2026-11-28_r120c_run"
ORIG = REPO + "/vivado/replay_events_S2.tcl"
RELOC = RUN + "/lists/replay_events_S2_pne_r120c_test.tcl"
LOG = RUN + "/S4_01_replay_S2_r120c_test_from1.log"
S, G = 2, 64

def parse(path):
    ev = {}; order = []
    for line in open(path):
        m = re.match(r"\s*\{(\S+) (.*)\}\s*$", line)
        if not m: continue
        frames = {}; geo = set()
        for a, w, k in re.findall(r"\{0x([0-9A-Fa-f]+) (\d+) 0x([0-9A-Fa-f]+)\}", m.group(2)):
            f = int(a, 16); k = int(k, 16)
            geo.add(((f >> 22) & 1, (f >> 17) & 0x1F, (f >> 7) & 0x3FF))   # half, row, column
            frames.setdefault(f & 0x7F, set()).update(int(w) * 32 + b for b in range(32) if k >> b & 1)
        ev[m.group(1)] = (geo, frames); order.append(m.group(1))
    return ev, order

def p_old(fr):
    sub = {}
    for m in fr: sub.setdefault(m % S, []).append(m)
    return int(all(len(b) == 1 or len(sub[m % S]) == 1 for m, b in fr.items()))

def p_seq(fr):
    sub = {}
    for m, b in fr.items(): sub.setdefault(m % S, []).append(len(b))
    return int(all(len(b) == 1 or sum(n >= 2 for n in sub[m % S]) <= 1 for m, b in fr.items()))

def p_rtl(fr):
    out = C2.classify_2d(fr, S, G)
    worst = max((c for c, *_ in out.values()), key=lambda c: C2.WORST[c])
    return int(worst == 'C'), worst

def layout(fr):
    """minor:nbits per subgroup, e.g. 'e[32:2,34:1] o[33:2,35:1]'"""
    s = []
    for sg in range(S):
        ms = sorted(m for m in fr if m % S == sg)
        if ms: s.append("eo"[sg] + "[" + ",".join(f"{m}:{len(fr[m])}" for m in ms) + "]")
    return " ".join(s)

def board():
    rpl, vle = {}, {}
    for line in open(LOG):
        p = line.strip().split(",")
        if p[0] == "RPL" and p[1] != "idx": rpl[p[2]] = (int(p[1]), int(p[3]), p[4])
        if p[0] == "VLE" and p[1] != "name": vle[p[1]] = (int(p[2]), p[20])     # nframes, nexact
    return rpl, vle

def g(geo):
    return "/".join(f"h{h}r{r}c{c}" for h, r, c in sorted(geo))

def main():
    orig, _ = parse(ORIG); reloc, order = parse(RELOC); rpl, vle = board()
    rows = []; tally = {}
    for name in order:
        if name not in rpl: continue
        idx, pred_log, verdict = rpl[name]
        go, fo = orig[name]; gr, fr = reloc[name]
        same = fo == fr                                  # minors, words, bits identical?
        po, pr = p_old(fo), p_old(fr)
        so, sr = p_seq(fo), p_seq(fr)
        (ro, ro_c), (rr, rr_c) = p_rtl(fo), p_rtl(fr)
        brd = int(verdict == "CORRECTED")
        nf, nx = vle.get(name, ("?", "?"))
        r = dict(idx=idx, name=name, moved=int(go != gr), orig=g(go), reloc=g(gr), pattern_identical=int(same),
                 layout=layout(fr), pred_log=pred_log, Pold_orig=po, Pold_reloc=pr, Pseq_orig=so, Pseq_reloc=sr,
                 Prtl_orig=ro, Prtl_reloc=rr, rtl_class=rr_c, board=verdict, nframes=nf, nexact=nx)
        rows.append(r)
        for k in ("Pold_reloc", "Pseq_reloc", "Prtl_reloc"):
            tally[k] = tally.get(k, 0) + (r[k] == brd)
        tally["moved"] = tally.get("moved", 0) + r["moved"]
        tally["pattern_identical"] = tally.get("pattern_identical", 0) + same
        tally["pred_consistent"] = tally.get("pred_consistent", 0) + (pred_log == po == pr)
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "replay_model.csv")
    with open(out, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
    n = len(rows)
    print(f"events {n}; moved {tally['moved']}; pattern identical orig/reloc {tally['pattern_identical']}/{n}; "
          f"pred_log==Pold(orig)==Pold(reloc) {tally['pred_consistent']}/{n}")
    for k in ("Pold_reloc", "Pseq_reloc", "Prtl_reloc"): print(f"agreement with board, {k}: {tally[k]}/{n}")
    print("\nP_old = 0 or board FAILED:")
    for r in rows:
        if r["Pold_reloc"] == 0 or r["board"] != "CORRECTED":
            print(f"{r['idx']:>3} {r['name']:<22} {r['orig']:>10} -> {r['reloc']:<10} {r['layout']:<34} "
                  f"old {r['Pold_orig']}/{r['Pold_reloc']} seq {r['Pseq_orig']}/{r['Pseq_reloc']} "
                  f"rtl {r['Prtl_orig']}/{r['Prtl_reloc']}({r['rtl_class']}) board {r['board']} exact {r['nexact']}/{r['nframes']}")
    print(f"wrote {out}")

if __name__ == "__main__":
    main()
