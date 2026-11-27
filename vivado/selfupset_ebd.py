#!/usr/bin/env python3
"""Self-upset target list from the essential-bits file (.ebd) of ONE build.

  selfupset_ebd.py --build builds/<name>_<rev> [--bit TARGET.bit] --out LIST [--n 3000] [--seed N]
  selfupset_ebd.py --bit T.bit --ebd D.ebd[.xz] --msk D.msk [--ll D.ll[.xz]] [--ebd-bit D.bit] --out LIST
  selfupset_ebd.py --selftest [--build DIR]
  selfupset_ebd.py --build DIR --query 0x401405:66:3 [...]     essential / masked / class of single bits

What changed on 2026-11-23 (campaign/2026-11-23_offline/ANALYSIS.md §2, §6):
 1. The .ebd carries ONE LEADING PAD FRAME (101 words) that the .ll offsets do not. The old
    script read essential(F) at the place of essential(F-1): every list was one frame early.
    Now: word index = (frame_index + 1) * 101 + w, and it is CHECKED, not assumed -
    the share of the target bitstream's 1-bits (unmasked, ECC bits excluded) that fall on
    essential bits must be >= 97 % at shift +101 and at least 10 points above shifts
    0, +202, -101.  Measured: right pairing 98.5 %; one frame off 83.5 %; the .ebd of
    another placement 56-59 %.  Failing either test aborts (exit 2) - no list is written.
 2. Frames are indexed by FAR SEQUENCE (z7geom.far_sequence), not by .ll flip-flop
    anchors, so the anchor-less interconnect columns (22, 25, 34, 39, 42, 46, 49 - BRAM,
    DSP, clock, CFG) are in the list. Column 42 is where the September hot bits were.
 3. A list is built only for the bitstream it will be used on: --bit is the bitstream
    that goes on the board; the alignment score against THAT file is the pairing test
    (the old test list came from a different placement and matched at chance level).
    With --ebd-bit the FDRI payloads must also be byte-identical.
 4. Masked bits (.msk = 1: unimplemented or dynamic) are not upset sites and are
    removed from targets and controls. Word 50 bits [12:0] (frame ECC) are removed too.
 5. The list is a seeded, stratified SAMPLE (class = INT / CLB / BRAM-INT / ...), with the
    population and sample size per class in the header. Phantom columns (0-17, 28-33)
    and the guarded dynamic columns (19-24) are excluded.

Output line:  0x<FAR> <word> <bit> <ebd1|ebd0> <class>     (ebd0 = non-essential control bit)
"""
import sys, argparse, lzma, random, re, hashlib, os, glob
import numpy as np
import z7geom as G

SHIFT = G.WORDS            # one leading pad frame
MIN_SCORE, MIN_MARGIN = 97.0, 10.0

def _open(path): return lzma.open(path, "rt") if path.endswith(".xz") else open(path)

def load_ebd(path):
    w = [int(l, 2) for l in map(str.strip, _open(path)) if len(l) == 32 and set(l) <= {"0", "1"}]
    return np.array(w, dtype=np.uint32)

def stream_array(frames):
    """block-0 frames laid out in FAR-sequence order (row pads = 0)"""
    seq = G.far_sequence(); a = np.zeros(len(seq) * G.WORDS, dtype=np.uint32)
    for j, f in enumerate(seq):
        if f is not None and not f >> 23: a[j * G.WORDS:(j + 1) * G.WORDS] = frames[f]
    return a

def pc(a): return int(np.unpackbits(a.view(np.uint8)).sum())

def ebd_at(ebd, n, k):
    e = np.zeros(n, dtype=np.uint32)
    if k >= 0:
        m = max(0, min(n, len(ebd) - k)); e[:m] = ebd[k:k + m]
    else:
        m = max(0, min(n + k, len(ebd))); e[-k:-k + m] = ebd[:m]
    return e

def alignment(bs, msk, ebd):
    """{shift: % of the bitstream's unmasked non-ECC 1-bits that are essential}"""
    n = len(bs); keep = ~msk
    ecc = np.zeros(n, dtype=np.uint32); ecc[50::G.WORDS] = 0x1FFF
    b = bs & keep & ~ecc; tot = max(pc(b), 1)
    return {k: 100.0 * pc(b & ebd_at(ebd, n, k)) / tot for k in (SHIFT, 0, 2 * SHIFT, -SHIFT)}

def check_alignment(sc, what):
    best = max(sc, key=sc.get); others = max(v for k, v in sc.items() if k != SHIFT)
    line = "  ".join(f"{k:+d}:{v:.2f}%" for k, v in sc.items())
    print(f"alignment of {what} (shift in words: score): {line}")
    if best != SHIFT or sc[SHIFT] < MIN_SCORE or sc[SHIFT] - others < MIN_MARGIN:
        why = ("the .ebd is not laid out with one leading pad frame" if best != SHIFT and sc[best] >= MIN_SCORE
               else "this .ebd does not belong to this bitstream (other build / other placement)")
        print(f"EBD SELF-CHECK FAILED: need >= {MIN_SCORE} % at +{SHIFT} and >= {MIN_MARGIN} points over the other shifts; "
              f"best is {best:+d} at {sc[best]:.2f} %. {why}. No list written.")
        return False
    return True

def check_ll(path, nmax=200000):
    """every .ll anchor must sit at far_sequence_index * 3232 + frame_offset (no pad in the .ll)"""
    seq = G.far_sequence(); idx = {f: j for j, f in enumerate(seq) if f is not None}
    pat = re.compile(r"^Bit\s+(\d+)\s+0x([0-9A-Fa-f]+)\s+(\d+)\s+.*Net=(\S+)")
    n = bad = 0; cols = set()
    for line in _open(path):
        m = pat.match(line)
        if not m: continue
        off, far, bit = int(m.group(1)), int(m.group(2), 16), int(m.group(3))
        if far in idx:
            n += 1; bad += (off != idx[far] * G.FRAME_BITS + bit)
            if "/inst/scrubber/" in m.group(4): cols.add(((far >> 22) & 1, (far >> 7) & 0x3FF))
        if n >= nmax: break
    print(f".ll: {n} block-0 anchors checked against the FAR sequence, {bad} off; scrubber flip-flop columns (half,col): {len(cols)}")
    return bad == 0 and n > 0, cols

def resolve(a):
    if a.build:
        d = a.build.rstrip("/")
        def one(pat):
            g = glob.glob(os.path.join(d, pat)); return g[0] if g else None
        a.ebd = a.ebd or one("*.ebd.xz") or one("*.ebd"); a.msk = a.msk or one("*.msk")
        a.ll = a.ll or one("*.ll.xz") or one("*.ll")
        bits = [b for b in glob.glob(os.path.join(d, "*.bit"))]
        a.ebd_bit = a.ebd_bit or (bits[0] if bits else None); a.bit = a.bit or a.ebd_bit
    for k in ("bit", "ebd", "msk"):
        if not getattr(a, k): sys.exit(f"missing --{k} (or --build DIR)")
    return a

def load(a, quiet=False):
    bitf = G.bit_frames(a.bit); bs = stream_array(bitf); msk = stream_array(G.bit_frames(a.msk)); ebd = load_ebd(a.ebd)
    if not quiet:
        print(f"target bitstream {a.bit} sha256 {G.sha256(a.bit)[:16]}\n.ebd {a.ebd}: {len(ebd)} words ({len(ebd) / G.WORDS:.1f} frames)  .msk {a.msk}")
    if a.ebd_bit and os.path.abspath(a.ebd_bit) != os.path.abspath(a.bit):
        same = G._fdri(a.ebd_bit) == G._fdri(a.bit)
        print(f"payload of {a.ebd_bit} vs target: {'identical' if same else 'DIFFERENT'}")
        if not same:
            print("EBD SELF-CHECK FAILED: the bitstream written with this .ebd is not the target bitstream. No list written."); sys.exit(2)
    sc = alignment(bs, msk, ebd)
    if not check_alignment(sc, os.path.basename(a.ebd) + " vs " + os.path.basename(a.bit)): sys.exit(2)
    ess = ebd_at(ebd, len(bs), SHIFT)
    return bs, msk, ess, sc

def bit_info(far, w, b, bs, msk, ess):
    j = {f: i for i, f in enumerate(G.far_sequence()) if f is not None}[far]; k = j * G.WORDS + w
    return dict(value=int(bs[k] >> b) & 1, essential=int(ess[k] >> b) & 1, masked=int(msk[k] >> b) & 1,
                cls=G.col_class((far >> 7) & 0x3FF, far & 0x7F))

def build_list(a):
    bs, msk, ess, sc = load(a)
    scrub_cols = None
    if a.ll:
        ok, scrub_cols = check_ll(a.ll)
        if not ok: print("EBD SELF-CHECK FAILED: .ll offsets do not follow the FAR sequence. No list written."); sys.exit(2)
    seq = G.far_sequence(); rng = random.Random(a.seed)
    pop = {}; ctl = {}
    for j, f in enumerate(seq):
        if f is None or f >> 23: continue
        half, col, minor = (f >> 22) & 1, (f >> 7) & 0x3FF, f & 0x7F
        cls = G.col_class(col, minor)
        if cls in ("phantom", "dynamic"): continue
        if a.scrub_only and scrub_cols is not None and (half, col) not in scrub_cols: continue
        e = ess[j * G.WORDS:(j + 1) * G.WORDS]; m = msk[j * G.WORDS:(j + 1) * G.WORDS]
        ok = (e & ~m).copy(); ok[50] &= ~np.uint32(0x1FFF)
        no = (~e & ~m).copy(); no[50] &= ~np.uint32(0x1FFF)
        for w in np.nonzero(ok)[0]:
            v = int(ok[w]); c = "HCLK" if w == 50 else cls
            pop.setdefault(c, []).extend((f, int(w), b) for b in range(32) if v >> b & 1)
        if any(ok):                                    # controls only from frames the design uses
            for w in range(0, G.WORDS, 7):
                for b in (3, 17, 29):
                    if int(no[w]) >> b & 1: ctl.setdefault(cls, []).append((f, w, b))
    tot = sum(len(v) for v in pop.values())
    print(f"essential, unmasked, injectable bits: {tot}  (controls available: {sum(len(v) for v in ctl.values())})")
    # stratified: proportional, with a floor so that small classes are still sampled
    n = min(a.n, tot); floor = max(1, n // 25); take = {}
    for c, v in pop.items(): take[c] = min(len(v), max(floor, round(n * len(v) / tot)))
    targets = []
    for c in sorted(pop):
        s = rng.sample(pop[c], take[c]); targets += [(f, w, b, "ebd1", c) for f, w, b in s]
        print(f"   class {c:9s}: population {len(pop[c]):8d}  sampled {take[c]:5d}")
    allc = [(f, w, b, "ebd0", c) for c, v in ctl.items() for f, w, b in v]
    controls = rng.sample(allc, min(len(allc), len(targets) // 3))
    rng.shuffle(targets)
    mix = []; ci = iter(controls)
    for i, t in enumerate(targets):
        mix.append(t)
        if i % 3 == 2:
            try: mix.append(next(ci))
            except StopIteration: pass
    with open(a.out, "w") as f:
        f.write(f"# self-upset targets: far word bit kind class   ({len(targets)} essential + {len(controls)} control bits)\n")
        f.write(f"# bit={os.path.basename(a.bit)} bit_sha256={G.sha256(a.bit)} ebd_sha256={G.sha256(a.ebd)[:16]} msk_sha256={G.sha256(a.msk)[:16]}\n")
        f.write(f"# ebd_alignment_pct={sc[SHIFT]:.2f} (shift +{SHIFT} words, checked) seed={a.seed} population={tot} scrub_only={int(a.scrub_only)}\n")
        f.write("# strata: " + " ".join(f"{c}={take[c]}/{len(pop[c])}" for c in sorted(pop)) + "\n")
        for far, w, b, kind, c in mix: f.write(f"0x{far:06X} {w} {b} {kind} {c}\n")
    print(f"wrote {a.out}: {len(mix)} lines, sha256 {G.sha256(a.out)[:16]}")

def selftest(a):
    a.build = a.build or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "builds", "night_s4g64_night0903")
    a = resolve(a); ok = True
    bs, msk, ess, sc = load(a)
    print("1 right pairing accepted:", f"{sc[SHIFT]:.2f} %")
    # 2 the old bug: an .ebd read without its pad frame (= list one frame early)
    ebd = load_ebd(a.ebd); sc2 = alignment(bs, msk, ebd[SHIFT:])
    r = check_alignment(sc2, "the same .ebd with the pad frame dropped (old script's reading)")
    print("2 one-frame offset refused:", not r); ok &= not r
    # 3 .ebd of another placement
    other = os.path.join(os.path.dirname(os.path.abspath(a.bit)), "..", "..", "bitstream", "night_test.bit")
    if os.path.exists(other):
        sc3 = alignment(stream_array(G.bit_frames(other)), msk, ebd)
        r = check_alignment(sc3, "s4g64 .ebd vs night_test.bit"); print("3 other placement refused:", not r); ok &= not r
    # 4 known bits (ANALYSIS.md §2 table, s4g64 build)
    for far, w, b, want in ((0x400D16, 34, 11, 1), (0x001508, 24, 13, 1), (0x401405, 66, 3, 0)):
        i = bit_info(far, w, b, bs, msk, ess); print(f"4 0x{far:06X} w{w} b{b}: essential={i['essential']} (want {want}) class={i['cls']}"); ok &= i["essential"] == want
    # 5 the two 11/11 'failing' campaign vectors are masked positions
    for far, w, b in ((0x40111B, 33, 27), (0x001308, 50, 18)):
        i = bit_info(far, w, b, bs, msk, ess); print(f"5 0x{far:06X} w{w} b{b}: masked={i['masked']} (want 1)"); ok &= i["masked"] == 1
    print("selfupset_ebd selftest", "ok" if ok else "FAILED"); sys.exit(0 if ok else 1)

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    for k in ("build", "bit", "ebd", "msk", "ll", "ebd-bit", "out"): ap.add_argument("--" + k)
    ap.add_argument("--n", type=int, default=3000); ap.add_argument("--seed", type=int, default=20261123)
    ap.add_argument("--scrub-only", action="store_true", help="only (half,col) that hold scrubber flip-flops per the .ll")
    ap.add_argument("--selftest", action="store_true"); ap.add_argument("--query", nargs="*")
    a = ap.parse_args()
    if a.selftest: selftest(a)
    a = resolve(a)
    if a.query:
        bs, msk, ess, _ = load(a)
        for q in a.query:
            f, w, b = q.split(":"); print(q, bit_info(int(f, 16), int(w), int(b), bs, msk, ess))
        sys.exit(0)
    if not a.out: sys.exit("missing --out")
    build_list(a)
