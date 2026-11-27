#!/usr/bin/env python3
"""Independent golden comparison: a JTAG configuration readback (rb_jtag.tcl) against the
bitstream, with Vivado's readback mask (.msk) applied - or against another readback.

  rb_compare.py RB.bin --bit X.bit [--msk X.msk] [--base RB0.bin]
                [--expect FAR:WORD:MASK ...] [--expect-clean] [--frames FAR,FAR..] [--list N]
  rb_compare.py --selftest --bit X.bit

Modes
  vs bitstream : diff = (readback ^ bitstream) & ~mask, block 0 (CLB/IO/CLK frames).
  vs --base    : diff = (readback ^ base readback) [& ~mask if --msk]; needs no .msk and no
                 .bit: what changed in the device between two moments.
  --expect     : the diff must be EXACTLY these bits (each FAR:WORD:MASK, hex FAR/MASK);
                 --expect-clean: the diff must be empty. Exit status 1 otherwise.
  --frames     : also print those frames' raw difference words even if masked.

Self-checks that fail loudly (exit 2)
  * alignment: the readback's pad offset is found by maximising agreement with the
    reference over candidate shifts; the best shift must agree on >= 99.0 % of the
    reference's unmasked 1-bits and beat the runner-up by >= 5 points.
    Failing input: a readback of a different bitstream, or a truncated file.
  * mask pairing: a .msk that does not belong to the .bit leaves thousands of
    mismatches on a fresh device; --expect-clean then fails (exit 1).
"""
import sys, struct, argparse, random
import z7geom as G

def rb_words(path):
    d = open(path, "rb").read()
    n = len(d) // 4
    return struct.unpack(">%dI" % n, d[:4 * n])

def align(words, ref, msk, verbose=True):
    """find pad (in words) such that words[pad + j*101 ...] is frame j; returns (pad, score%)"""
    seq = G.far_sequence()
    samp = [(j, f) for j, f in enumerate(seq) if f is not None and not f >> 23 and any(ref[f])]
    random.Random(1).shuffle(samp); samp = samp[:400]
    tot = 0
    for j, f in samp:
        m = msk[f] if msk else (0,) * G.WORDS
        tot += sum(G.popcount(r & ~k & 0xFFFFFFFF) for r, k in zip(ref[f], m))
    res = []
    for pad in list(range(0, 2 * G.WORDS + 4)) :
        if len(words) < (len(seq)) * G.WORDS + pad: continue
        hit = 0
        for j, f in samp:
            a = pad + j * G.WORDS
            m = msk[f] if msk else (0,) * G.WORDS
            hit += sum(G.popcount(r & w & ~k & 0xFFFFFFFF) for r, w, k in zip(ref[f], words[a:a + G.WORDS], m))
        res.append((100.0 * hit / max(tot, 1), pad))
    res.sort(reverse=True)
    if verbose: print("alignment candidates (score %, pad words):", [(round(s, 2), p) for s, p in res[:3]])
    if not res or res[0][0] < 99.0 or (len(res) > 1 and res[0][0] - res[1][0] < 5.0):
        print(f"ALIGNMENT SELF-CHECK FAILED: best {res[:2]} - this readback does not match the reference "
              f"(wrong bitstream, wrong mask, or truncated readback). Refusing to compare.")
        sys.exit(2)
    return res[0][1], res[0][0]

def rb_frames(words, pad):
    seq = G.far_sequence(); out = {}
    for j, f in enumerate(seq):
        if f is not None: out[f] = words[pad + j * G.WORDS: pad + (j + 1) * G.WORDS]
    return out

def diff_bits(a, b, msk, block0_only=True):
    out = []
    for f in sorted(a):
        if block0_only and f >> 23: continue
        m = msk[f] if msk else None
        for w in range(G.WORDS):
            x = a[f][w] ^ b[f][w]
            if m: x &= ~m[w] & 0xFFFFFFFF
            if x: out.append((f, w, x))
    return out

def report(d, title, nlist):
    nb = sum(G.popcount(x) for _, _, x in d)
    cols = {}
    for f, w, x in d:
        k = ((f >> 22) & 1, (f >> 7) & 0x3FF); cols[k] = cols.get(k, 0) + G.popcount(x)
    print(f"{title}: {nb} differing bits in {len({f for f, _, _ in d})} frames")
    if cols: print("   by (half,col):", " ".join(f"{h}/{c}:{n}" for (h, c), n in sorted(cols.items())))
    for f, w, x in d[:nlist]: print(f"   FAR 0x{f:06X} word {w:3d} xor 0x{x:08X}  [{G.col_class((f >> 7) & 0x3FF, f & 0x7F)}]")
    if len(d) > nlist: print(f"   ... {len(d) - nlist} more words")
    return nb

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("rb", nargs="?"); ap.add_argument("--bit"); ap.add_argument("--msk"); ap.add_argument("--base")
    ap.add_argument("--expect", nargs="*", default=None); ap.add_argument("--expect-clean", action="store_true")
    ap.add_argument("--frames", default=""); ap.add_argument("--list", type=int, default=20)
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest: return selftest(a.bit, a.msk)
    ref = G.bit_frames(a.bit) if a.bit else None
    msk = G.bit_frames(a.msk) if a.msk else None
    words = rb_words(a.rb)
    print(f"readback {a.rb}: {len(words)} words ({len(words) / G.WORDS:.2f} frames)" + (f"; bit sha256 {G.sha256(a.bit)[:16]}" if a.bit else ""))
    if ref:
        pad, score = align(words, ref, msk)
    else:
        pad = len(words) - len(G.far_sequence()) * G.WORDS
        print(f"no --bit: pad taken from the file length = {pad} words")
    rb = rb_frames(words, pad)
    rc = 0
    if a.base:
        w0 = rb_words(a.base)
        if len(w0) != len(words): print("READBACK LENGTHS DIFFER"); sys.exit(2)
        base = rb_frames(w0, pad)
        d = diff_bits(rb, base, msk)
        nb = report(d, f"vs base readback {a.base}" + (" (mask applied)" if msk else " (no mask)"), a.list)
        if not msk: report(diff_bits(rb, base, None, block0_only=False), "   same, all blocks incl. BRAM contents", 0)
    else:
        d = diff_bits(rb, ref, msk)
        nb = report(d, "vs bitstream" + (" under .msk" if msk else " (NO MASK: dynamic and unimplemented bits included)"), a.list)
    for fs in [x for x in a.frames.split(",") if x]:
        f = int(fs, 16); other = (base if a.base else ref)[f]
        x = [(w, rb[f][w] ^ other[w]) for w in range(G.WORDS) if rb[f][w] ^ other[w]]
        print(f"   frame 0x{f:06X}: raw diff words {[(w, hex(v)) for w, v in x]}  nonzero words in readback: {sum(1 for v in rb[f] if v)}"
              + (f"  masked bits: {sum(G.popcount(v) for v in msk[f])}/3232" if msk else ""))
    if a.expect_clean or a.expect is not None:
        want = {}
        for e in (a.expect or []):
            f, w, m = e.split(":"); want[(int(f, 16), int(w))] = want.get((int(f, 16), int(w)), 0) ^ int(m, 16)
        got = {(f, w): x for f, w, x in d}
        if got == want: print(f"EXPECT OK: diff is exactly the {len(want)} expected word(s)")
        else:
            miss = {k: v for k, v in want.items() if got.get(k) != v}; extra = {k: v for k, v in got.items() if want.get(k) != v}
            print(f"EXPECT FAILED: expected-but-absent {[(hex(f), w, hex(v)) for (f, w), v in miss.items()]}  "
                  f"unexpected {[(hex(f), w, hex(v)) for (f, w), v in list(extra.items())[:10]]} ({len(extra)} words)")
            rc = 1
    sys.exit(rc)

def selftest(bit, msk):
    """synthetic readbacks from the bitstream itself: each check must fire"""
    ref = G.bit_frames(bit); m = G.bit_frames(msk) if msk else None
    seq = G.far_sequence()
    def synth(pad, flips=(), src=ref):
        w = [0] * pad
        for f in seq: w += list(src[f]) if f is not None else [0] * G.WORDS
        w += [0] * G.WORDS
        for f, wd, x in flips:
            j = seq.index(f); w[pad + j * G.WORDS + wd] ^= x
        return w
    ok = True
    w = synth(101); pad, s = align(w, ref, m, False)
    print(f"1 clean synthetic readback, pad 101: found pad={pad} score={s:.1f} diff={len(diff_bits(rb_frames(w, pad), ref, m))}"); ok &= pad == 101
    w = synth(101, [(0x401405, 66, 0x8)]); d = diff_bits(rb_frames(w, 101), ref, m)
    print(f"2 one flipped bit is found: {[(hex(f), wd, hex(x)) for f, wd, x in d]}"); ok &= d == [(0x401405, 66, 0x8)]
    # 3 a readback of a DIFFERENT design must be refused: scramble = frames reversed
    other = {f: ref[g] for f, g in zip(sorted(ref), sorted(ref, reverse=True))}
    w = synth(101, src=other)
    import subprocess, tempfile, os
    with tempfile.NamedTemporaryFile(suffix=".bin", delete=False) as t: t.write(struct.pack(">%dI" % len(w), *w)); name = t.name
    r = subprocess.run([sys.executable, __file__, name, "--bit", bit] + (["--msk", msk] if msk else []), capture_output=True, text=True)
    os.unlink(name)
    print(f"3 readback of another design: exit {r.returncode} ({'refused' if r.returncode == 2 else 'ACCEPTED'}): {r.stdout.strip().splitlines()[-1][:110]}"); ok &= r.returncode == 2
    print("rb_compare selftest", "ok" if ok else "FAILED"); sys.exit(0 if ok else 1)

if __name__ == "__main__":
    main()
