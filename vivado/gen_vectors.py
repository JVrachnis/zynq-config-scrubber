#!/usr/bin/env python3
"""Stratified campaign-vector generator (2026-11-23; replaces the uniform 150-vector draw).

  gen_vectors.py --msk builds/<b>/<name>.msk [--ebd ... --bit ...] [--n 600] [--seed 20261123]
                 [--tag strat] [--second] [--avoid-essential]
  gen_vectors.py --check FILE --msk M        classify an existing vector file against the mask
  gen_vectors.py --verify FILE               recompute the body checksum of a generated list
  gen_vectors.py --legacy                    the September algorithm, byte-identical output
  gen_vectors.py --selftest --msk M

Why (METHODS_AUDIT §2): the old list spoke for 38.6 % of the scanned frames, never touched a
column end, sampled word 50 once (on a masked bit), had one seed, and three different lists
were all called "the 150".

What is generated - ONE canonical file  campaign_vectors_<tag>.tcl  (coverage statement in its header):
  set VEC { {FAR word mask kind cap class ess} ... }   set VEC_SHA256 <sha256 of the body>
  kinds
    single      one unmasked bit, word != 50; stratified by half x column class
    colend      same, in the LAST TWO minors of a column (capture FAR crosses the column)
    w50ecc      word 50 bits [12:0]  (the frame's own ECC check bits)
    w50hclk     word 50 bits [31:13], unmasked (HCLK-row configuration)
    sham        mask 0 at a sampled position: the full procedure with no flip     (expect SHAM_OK)
    ctrl        no injector activity at all                                       (expect CTRL_OK)
    neg_refuse  a FAR in the guarded columns 19-24                                (expect REFUSED)
    neg_masked  a masked / unimplemented position                                 (expect NOTLANDED)
  cap    capture FAR expected for the vector = the frame two positions later in the device's
         FAR sequence (z7geom.far_sequence) - NOT far+2 at a column end; -1 = row end (any capture)
  class  column class (z7geom.col_class);  ess = 1/0 essential per --ebd, '-' without
The seed, the mask's checksum and the strata table are recorded in the header; the body
checksum is verified by lib.tcl vl_load_vectors before a campaign starts.
--second writes an INDEPENDENT list (seed+1, tag <tag>B) sharing no (FAR, word, bit) with the first.

Masked positions are never drawn (the two 11/11 "failing" September vectors 0x40111B w33 b27
and 0x001308 w50 b18 are masked: --check shows it). Phantom columns 0-17/28-33 hold no cells
(100 % masked, all-zero in every bitstream, confirmed by JTAG readback 2026-11-23) and are
not upset sites; dynamic columns 19-24 are refused by the injector guard.
"""
import sys, argparse, random, hashlib, os, re
import z7geom as G

HERE = os.path.dirname(os.path.abspath(__file__))

def eligible_frames():
    """block-0 frames the scrubber scans and the injector accepts: [(far, class, seq_index)]"""
    out = []
    for j, f in enumerate(G.far_sequence()):
        if f is None or f >> 23: continue
        half, col, minor = (f >> 22) & 1, (f >> 7) & 0x3FF, f & 0x7F
        if half == 0 and col < 18: continue                      # outside the scrubber's scan
        out.append((f, G.col_class(col, minor), j))
    return out

def cap_far(j):
    seq = G.far_sequence()
    c = seq[j + 2] if j + 2 < len(seq) else None
    return -1 if c is None or seq[j + 1] is None else c

def body_sha(lines): return hashlib.sha256("\n".join(lines).encode()).hexdigest()

def generate(a, seed, tag, avoid=frozenset()):
    rng = random.Random(seed)
    msk = G.bit_frames(a.msk)
    ess = None
    if a.ebd:
        import selfupset_ebd as E, numpy as np
        bs = E.stream_array(G.bit_frames(a.bit)); mk = E.stream_array(msk); ebd = E.load_ebd(a.ebd)
        if not E.check_alignment(E.alignment(bs, mk, ebd), "ebd vs " + os.path.basename(a.bit)): sys.exit(2)
        ess = E.ebd_at(ebd, len(bs), E.SHIFT)
    fr = eligible_frames()
    real = [(f, c, j) for f, c, j in fr if c not in ("phantom", "dynamic")]
    ncol = {}
    for f, c, j in real: ncol[f >> 7] = max(ncol.get(f >> 7, 0), (f & 0x7F) + 1)
    def is_end(f): return (f & 0x7F) >= ncol[f >> 7] - 2
    def unmasked(f, w, b): return not (msk[f][w] >> b) & 1
    def essbit(j, w, b): return "-" if ess is None else int(ess[j * G.WORDS + w] >> b) & 1
    # strata: (half, class) over frames that are not column ends
    strata = {}
    for f, c, j in real:
        if not is_end(f): strata.setdefault(((f >> 22) & 1, c), []).append((f, c, j))
    ends = [(f, c, j) for f, c, j in real if is_end(f)]
    pop = {k: sum(3232 - 32 - sum(G.popcount(msk[f][w]) for w in range(G.WORDS) if w != 50) for f, _, _ in v) for k, v in strata.items()}
    tot = sum(pop.values())
    n = a.n
    n_end, n_ecc, n_hclk = max(30, n // 10), max(30, n // 15), max(10, n // 40)
    n_sham, n_ctrl, n_refuse, n_masked = max(5, n // 10), max(3, n // 20), max(3, n // 40), max(3, n // 40)
    n_main = n - n_end - n_ecc - n_hclk
    floor = max(4, n_main // 40)
    take = {k: max(floor, round(n_main * pop[k] / tot)) for k in strata}
    used = set(avoid); vec = []
    def draw(frames, words, bits, kind, count, want_masked=False):
        got = 0; tries = 0
        while got < count and tries < 200000:
            tries += 1
            f, c, j = rng.choice(frames); w = rng.choice(words); b = rng.choice(bits)
            if unmasked(f, w, b) == want_masked or (f, w, b) in used: continue
            e = essbit(j, w, b)
            if a.avoid_essential and e == 1 and not want_masked: continue
            used.add((f, w, b)); vec.append((f, w, 1 << b, kind, cap_far(j), c, e)); got += 1
        return got
    W = [w for w in range(G.WORDS) if w != 50]; B = list(range(32))
    table = []
    for k in sorted(strata):
        g = draw(strata[k], W, B, "single", take[k]); table.append((k, len(strata[k]), pop[k], g))
    g_end = draw(ends, W, B, "colend", n_end)
    g_ecc = draw(real, [50], list(range(13)), "w50ecc", n_ecc)
    g_hclk = draw(real, [50], list(range(13, 32)), "w50hclk", n_hclk)
    body_n = len(vec)
    for f, w, m, kind, cap, c, e in rng.sample(vec, min(n_sham, len(vec))): vec.append((f, w, 0, "sham", cap, c, e))
    for f, w, m, kind, cap, c, e in rng.sample(vec[:body_n], min(n_ctrl, body_n)): vec.append((f, w, 0, "ctrl", cap, c, e))
    dyn = [(f, c, j) for f, c, j in fr if c == "dynamic"]
    for f, c, j in rng.sample(dyn, n_refuse): vec.append((f, rng.choice(W), 1 << rng.choice(B), "neg_refuse", cap_far(j), c, "-"))
    draw(real, list(range(G.WORDS)), B, "neg_masked", n_masked, want_masked=True)
    order = list(range(len(vec))); rng.shuffle(order); vec = [vec[i] for i in order]
    lines = [f"  {{0x{f:06X} {w} 0x{m:08X} {kind} {('0x%06X' % cap) if cap >= 0 else -1} {c} {e}}}" for f, w, m, kind, cap, c, e in vec]
    sha = body_sha(lines)
    # what the list can speak for
    scanned = len(fr); nreal = len(real); nph = sum(1 for _, c, _ in fr if c == "phantom"); ndyn = len(dyn)
    bits_real = sum(3232 - sum(G.popcount(x) for x in msk[f]) for f, _, _ in real)
    cov = [f"coverage statement for campaign_vectors_{tag}.tcl (seed {seed})",
           f"  frames scanned by the scrubber             : {scanned}",
           f"  of which hold no cells (phantom, 100% masked): {nph} ({100 * nph / scanned:.1f} %) - not upset sites",
           f"  of which dynamic, refused by the guard     : {ndyn} ({100 * ndyn / scanned:.1f} %) - NOT covered (injector cannot plant there)",
           f"  of which sampled by this list              : {nreal} ({100 * nreal / scanned:.1f} % of scanned, {100 * nreal / (scanned - nph):.1f} % of frames with cells)",
           f"  unmasked bits in the sampled frames        : {bits_real}",
           f"  injected vectors                           : {body_n} ({body_n / bits_real:.2e} of those bits); distinct frames hit {len({x[0] for x in vec if x[3] in ('single', 'colend', 'w50ecc', 'w50hclk')})}",
           f"  column ends (last two minors)              : {g_end} vectors over {len(ends)} frames",
           f"  word 50: ECC check bits {g_ecc}, HCLK bits {g_hclk}",
           f"  not covered by any list: BRAM contents (block 1), flip-flop state, the 6 dynamic columns, multi-bit patterns",
           "  strata (half, class): frames, unmasked bits, vectors"]
    cov += [f"    half {k[0]} {k[1]:9s}: {nf:5d} frames {p:9d} bits {g:4d} vectors" for k, nf, p, g in table]
    hdr = [f"# Stratified campaign vectors. Generated by gen_vectors.py --n {a.n} --seed {seed} --tag {tag}" + (" --avoid-essential" if a.avoid_essential else ""),
           f"# msk={os.path.basename(a.msk)} msk_sha256={G.sha256(a.msk)[:16]}" + (f" ebd for bit_sha256={G.sha256(a.bit)[:16]}" if a.ebd else " (no .ebd: ess column is '-')"),
           "# {FAR word mask kind cap class ess}   kinds: single colend w50ecc w50hclk sham ctrl neg_refuse neg_masked",
           f"# counts: " + " ".join(f"{k}={sum(1 for v in vec if v[3] == k)}" for k in ("single", "colend", "w50ecc", "w50hclk", "sham", "ctrl", "neg_refuse", "neg_masked"))]
    hdr += ["# " + c for c in cov]
    out = os.path.join(a.outdir, f"campaign_vectors_{tag}.tcl")
    open(out, "w").write("\n".join(hdr + ["set VEC {"] + lines + ["}", f"set VEC_SHA256 {sha}", f"set VEC_TAG {tag}", ""]))
    print("\n".join(cov)); print(f"wrote {out}: {len(vec)} rows, body sha256 {sha[:16]}")
    return used, sha, vec

def read_list(path):
    txt = open(path).read()
    body = re.search(r"set VEC \{\n(.*?)\n\}", txt, re.S).group(1).split("\n")
    m = re.search(r"set VEC_SHA256 (\w+)", txt)
    vec = [l.split() for l in (x.strip().strip("{}") for x in body) if l and not l.startswith("#")]
    return body, (m.group(1) if m else None), vec

def verify(path):
    body, sha, _ = read_list(path); got = body_sha(body)
    ok = sha == got
    print(f"{path}: recorded {str(sha)[:16]} computed {got[:16]} -> {'OK' if ok else 'MODIFIED OR NO CHECKSUM'}")
    return ok

def check(path, mskp):
    msk = G.bit_frames(mskp); _, _, vec = read_list(path); n = 0; bad = []
    for v in vec:
        f, w, m = int(v[0], 16), int(v[1]), int(v[2], 16); col = (f >> 7) & 0x3FF
        if len(v) > 3 and v[3] in ("neg_masked", "neg_refuse", "sham", "ctrl"): continue
        n += 1
        why = []
        if m & msk[f][w]: why.append("MASKED")
        if col in G.PHANTOM_COLS: why.append("phantom-column")
        if col in G.DYNAMIC_COLS: why.append("dynamic-column(guard)")
        if why: bad.append(f"  0x{f:06X} w{w} mask 0x{m:08X}: {' '.join(why)}  [{G.col_class(col, f & 0x7F)}]")
    print(f"{path}: {n} injection vectors, {len(bad)} are not valid upset sites"); print("\n".join(bad))
    return bad

def legacy():
    """the September generator, unchanged (reproduces campaign_vectors_reachable.tcl byte for byte)"""
    import pathlib
    random.seed(20260903)
    COLS_BOTH = [18, 25, 26, 27] + list(range(34, 43)); COLS_BOT_ONLY = list(range(43, 56))
    pkg = (pathlib.Path(HERE).parent / "rtl/v1.8/device_geometry_pkg.vhd").read_text()
    def _m(name):
        body = re.search(name + r"\s*:\s*col_minors_arr_t\s*:=\s*\((.*?)\);", pkg, re.S).group(1)
        return {int(x): int(y) for x, y in re.findall(r"(\d+)\s*=>\s*(\d+)", body)}
    TOP, BOT = _m("top_col_minors_c"), _m("bot_col_minors_c"); out = []
    while len(out) < 150:
        half = random.randint(0, 1); cols = COLS_BOTH + (COLS_BOT_ONLY if half == 0 else [])
        col = random.choice(cols); nmin = (TOP if half == 0 else BOT).get(col, 0) - 2
        if nmin <= 0: continue
        minor = random.randrange(nmin); far = (half << 22) | (col << 7) | minor
        word = random.randint(0, 100); bit = random.randint(0, 31); v = (far, word, 1 << bit)
        if v not in out: out.append(v)
    s = "# Campaign vectors restricted to measured-injectable frames.\n# Generated by gen_vectors.py; see FINDINGS.md section 12.\n# {FAR word mask kind}\nset VEC {\n"
    s += "".join(f"  {{0x{f:06X} {w} 0x{m:08X} single}}\n" for f, w, m in out) + "}\n"
    return s

def selftest(a):
    import tempfile, shutil
    ok = True; d = tempfile.mkdtemp(); a.outdir = d; a.n = 200
    u1, s1, v1 = generate(a, 7, "t1"); _, s1b, _ = generate(a, 7, "t1"); print("1 same seed -> same checksum:", s1 == s1b); ok &= s1 == s1b
    u2, s2, v2 = generate(a, 8, "t2", avoid=u1)
    k = lambda v: {(x[0], x[1], x[2]) for x in v if x[3] in ("single", "colend", "w50ecc", "w50hclk")}
    print("2 second list shares no vector:", not (k(v1) & k(v2))); ok &= not (k(v1) & k(v2))
    bad = check(os.path.join(d, "campaign_vectors_t1.tcl"), a.msk); print("3 no masked/phantom/dynamic position in the injection vectors:", not bad); ok &= not bad
    p = os.path.join(d, "campaign_vectors_t1.tcl"); ok &= verify(p)
    s = open(p).read().replace("0x00000008", "0x00000010", 1); open(p, "w").write(s)
    r = verify(p); print("4 a hand-edited list fails the checksum:", not r); ok &= not r
    old = os.path.join(HERE, "campaign_vectors_reachable.tcl")
    if os.path.exists(old):
        b = check(old, a.msk); print("5 the September list holds", len(b), "invalid upset sites (expect the 2 masked non-landers)"); ok &= len(b) == 2
        same = legacy() == open(old).read(); print("6 --legacy reproduces the September list byte for byte:", same); ok &= same
    shutil.rmtree(d); print("gen_vectors selftest", "ok" if ok else "FAILED"); sys.exit(0 if ok else 1)

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    for k in ("msk", "ebd", "bit", "check", "verify"): ap.add_argument("--" + k)
    ap.add_argument("--n", type=int, default=600); ap.add_argument("--seed", type=int, default=20261123)
    ap.add_argument("--tag", default="strat"); ap.add_argument("--outdir", default=HERE)
    for k in ("second", "avoid-essential", "legacy", "selftest"): ap.add_argument("--" + k, action="store_true")
    a = ap.parse_args()
    if a.legacy:
        open(os.path.join(a.outdir, "campaign_vectors_reachable.tcl"), "w").write(legacy()); print("wrote campaign_vectors_reachable.tcl (September algorithm)"); sys.exit(0)
    if a.verify: sys.exit(0 if verify(a.verify) else 1)
    if not a.msk: sys.exit("need --msk (the readback mask of the build; builds/<name>_<rev>/<name>.msk)")
    if a.check: sys.exit(1 if check(a.check, a.msk) else 0)
    if a.selftest: selftest(a)
    used, _, _ = generate(a, a.seed, a.tag)
    if a.second: generate(a, a.seed + 1, a.tag + "B", avoid=used)
