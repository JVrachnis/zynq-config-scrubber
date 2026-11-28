#!/usr/bin/env python3
"""sem_lists.py - turn a scrubber campaign list into the SAME list for the SEM build (NOT RUN YET).

  python3 sem_lists.py --src <scrubber list .tcl> --form vec|events --build <sem-ip/builds/SEM_ER_...> --out <file>

Rows are copied byte-for-byte (same FAR / word / mask). Added per row:
  * kind -> neg_masked  if a bit is masked in the SEM build's .msk   (vec)   | event flagged masked=n (events)
  * kind -> self        if the frame holds SEM-controller / harness cells in the SEM build's .ll (u_semh)
  * pre-registered predictions for SEM repair (R) and enhanced repair (ER), written BEFORE the run:
      per frame: 1 bit -> both correct; 2 bits adjacent in frame bit order (|w*32+b - w'*32+b'| == 1)
      -> ER only; anything else -> neither.  (Adjacency definition: PG036 'enhanced repair'; confirm.)
Header: SEM_LIST_BIT = SEM bitstream sha256, src sha256, counts; a block-attribution check reports
consecutive rows (blocks of 25) that share a frame (a block readback could then not attribute a residue).
Uses the repo's z7geom.py read-only (sys.path).
"""
import argparse, glob, hashlib, lzma, os, re, sys
sys.path.insert(0, "/home/jvra/Unipi/fpgaMaster-int/vivado")
import z7geom as G

def bits_of(m):
    return [b for b in range(32) if (m >> b) & 1]

def predict(ups):
    frames = {}
    for f, w, m in ups:
        for b in bits_of(m): frames.setdefault(f, []).append(w * 32 + b)
    r = er = True
    for f, L in frames.items():
        L = sorted(set(L))
        if len(L) == 1: continue
        r = False
        if not (len(L) == 2 and L[1] - L[0] == 1): er = False
    return ("C" if r else "U"), ("C" if er else "U")

def self_frames(build):
    ll = glob.glob(os.path.join(build, "*.ll.xz")) + glob.glob(os.path.join(build, "*.ll"))
    if not ll: sys.exit(f"no .ll in {build}")
    op = lzma.open if ll[0].endswith(".xz") else open
    S = set()
    with op(ll[0], "rt", errors="replace") as fh:
        for line in fh:
            if "u_semh" in line:
                m = re.match(r"Bit\s+\d+\s+0x([0-9a-fA-F]+)", line)
                if m: S.add(int(m.group(1), 16))
    return S

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True); ap.add_argument("--form", choices=["vec", "events"], required=True)
    ap.add_argument("--build", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--block", type=int, default=25)
    a = ap.parse_args()
    bit = (glob.glob(os.path.join(a.build, "*.bit")) or [None])[0]
    msk = G.bit_frames(glob.glob(os.path.join(a.build, "*.msk"))[0])
    selfF = self_frames(a.build)
    txt = open(a.src).read()
    def masked(f, w, m): return (msk.get(f, (0,) * G.WORDS)[w] & m) != 0 if f in msk else True
    out, counts, frames_seq = [], {}, []
    if a.form == "vec":
        body = re.search(r"set VEC \{\n(.*?)\n\}", txt, re.S).group(1)
        for line in body.splitlines():
            t = line.strip().strip("{}").split()
            if len(t) < 3: continue
            f, w, m = int(t[0], 16), int(t[1]), int(t[2], 16); kind = t[3] if len(t) > 3 else "single"
            rest = t[4:7] + ["-"] * (3 - len(t[4:7]))
            if f in selfF: kind = "self"
            elif kind not in ("sham", "ctrl") and masked(f, w, m): kind = "neg_masked"
            pr, pe = predict([(f, w, m)])
            out.append("  {%s %d %s %s %s %s}" % (t[0], w, t[2], kind, " ".join(rest), f"{pr} {pe}"))
            counts[kind] = counts.get(kind, 0) + 1; frames_seq.append({f})
        body_out = "set VEC {\n" + "\n".join(out) + "\n}"
    else:
        body = re.search(r"set EVENTS \{\n(.*?)\n\}", txt, re.S).group(1)
        preds = []
        for line in body.splitlines():
            line = line.strip()
            if not line.startswith("{"): continue
            name = line[1:].split()[0]
            ups = [(int(x, 16), int(y), int(z, 16)) for x, y, z in re.findall(r"\{(0x[0-9A-Fa-f]+) (\d+) (0x[0-9A-Fa-f]+)\}", line)]
            nm = sum(1 for f, w, m in ups if masked(f, w, m)); ns = sum(1 for f, _, _ in ups if f in selfF)
            pr, pe = predict(ups)
            out.append("  " + line); preds.append(f"  {name} {{{pr} {pe} masked={nm} self={ns}}}")
            counts["events"] = counts.get("events", 0) + 1
            if nm: counts["masked_events"] = counts.get("masked_events", 0) + 1
            if ns: counts["self_events"] = counts.get("self_events", 0) + 1
            counts[f"pred_R_{pr}"] = counts.get(f"pred_R_{pr}", 0) + 1; counts[f"pred_ER_{pe}"] = counts.get(f"pred_ER_{pe}", 0) + 1
            frames_seq.append({f for f, _, _ in ups})
        body_out = "set EVENTS {\n" + "\n".join(out) + "\n}\narray set PRED {\n" + "\n".join(preds) + "\n}"
    clash = 0
    for i in range(0, len(frames_seq), a.block):
        seen = set()
        for s in frames_seq[i:i + a.block]:
            if seen & s: clash += 1
            seen |= s
    hdr = [f"# sem_lists.py --src {a.src} --form {a.form} --build {a.build}",
           f"# src_sha256={G.sha256(a.src)} counts={counts} block={a.block} frame_clashes_within_blocks={clash}",
           f"# self frames (u_semh cells) in this build: {len(selfF)}",
           f"set SEM_LIST_BIT {G.sha256(bit) if bit else '?'}"]
    open(a.out, "w").write("\n".join(hdr) + "\n" + body_out + "\n")
    print("\n".join(hdr))

if __name__ == "__main__":
    main()
