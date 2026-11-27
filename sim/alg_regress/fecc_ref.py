#!/usr/bin/env python3
"""fecc_ref.py - reference 7-series Frame-ECC arithmetic for sim/alg_regress.

The encoder (pos / ecc / syndrome / bit_frames) is the one of
campaign/2026-11-23_audit/repro/syndrome_check.py (published prjxray
algorithm), re-validated here on every run against a project bitstream:
ECC(frame) must equal word 50 bits [12:0] of every non-zero frame.

  fecc_ref.py vectors <bitfile|-> <out.txt>
      test vectors for syn_tb.vhd: one error pattern per line,
      "<nbits> <syndrome> <word> <bit> ...". All 3232 single-bit patterns
      first, then 600 seeded random patterns of 2..7 bits (check bits
      included).
  fecc_ref.py check <bitfile|-> <decode_dump.txt>
      exhaustive decode test against the dump of the RTL decode
      ("SYN <s> <word> <bit> <odd>" for all 8192 syndromes, produced by
      syn_tb.vhd through the real syndrome_handler entity).
      Exit status 0 only if every check holds.
"""
import struct, sys, random
W = 101


def pos(idx, bit):
    """Hamming position of data bit (word idx, bit) - prjxray icap_ecc()."""
    v = idx * 32
    if idx > 0x25: v += 0x1360
    elif idx > 0x6: v += 0x1340
    else: v += 0x1320
    return (v + bit) & 0xFFF


def ecc(frame):
    """13-bit ECC of a 101-word frame (word 50 [12:0] excluded from the data)."""
    e = 0; ones = 0
    for idx in range(W):
        d = frame[idx]
        if idx == 0x32: d &= 0xFFFFE000
        for b in range(32):
            if d >> b & 1:
                e ^= pos(idx, b); ones ^= 1
    p = ones ^ (bin(e).count("1") & 1)
    return e | (p << 12)


def syndrome(frame):
    """FRAME_ECCE2 view: S[11:0] = recomputed xor stored Hamming bits,
    S[12] = overall parity of the received codeword (data + 13 stored bits)."""
    stored = frame[50] & 0x1FFF
    h = (ecc(frame) ^ stored) & 0xFFF
    ones = 0
    for idx in range(W):
        ones ^= bin(frame[idx]).count("1") & 1
    return h | (ones << 12)


def bit_frames(bitfile):
    d = open(bitfile, "rb").read()
    i = d.find(b"\xaa\x99\x55\x66")
    n = (len(d) - i) // 4
    w = struct.unpack(">%dI" % n, d[i:i + 4 * n])
    k = 1
    while k < n:
        h = w[k]; t = h >> 29
        if t == 1: k += 1 + (h & 0x7FF)
        elif t == 2:
            wc = h & 0x7FFFFFF; data = w[k + 1:k + 1 + wc]
            return [data[j * W:(j + 1) * W] for j in range(len(data) // W)]
        else: k += 1
    return []


def golden_frame(bitfile):
    """A real frame with valid ECC (dense one from the bitstream), or a seeded
    random frame with its ECC inserted when no bitstream is given."""
    ref = None
    if bitfile != "-":
        fr = bit_frames(bitfile)
        nz = [f for f in fr if any(f)]
        ok = sum(1 for f in nz if ecc(f) == (f[50] & 0x1FFF))
        print("reference encoder vs %s: %d frames, %d non-zero, ECC == word50[12:0] in %d"
              % (bitfile.split("/")[-1], len(fr), len(nz), ok))
        if ok != len(nz):
            print("FAIL: reference encoder does not reproduce the bitstream ECC"); sys.exit(1)
        cand = [f for f in nz if sum(bin(x).count("1") for x in f) > 200]
        ref = list(cand[len(cand) // 2]) if cand else None
    if ref is None:
        random.seed(1); ref = [random.getrandbits(32) for _ in range(W)]
        ref[50] &= 0xFFFFE000; ref[50] |= ecc(ref)
    assert syndrome(ref) == 0
    return ref


def syn_of(ref, bits):
    f = list(ref)
    for w, b in bits: f[w] ^= 1 << b
    return syndrome(f)


def cmd_vectors(bitfile, out):
    ref = golden_frame(bitfile)
    random.seed(20261123)
    lines = []
    for w in range(W):
        for b in range(32):
            lines.append((syn_of(ref, [(w, b)]), [(w, b)]))
    for k in range(600):
        n = random.randint(2, 7)
        bits = set()
        while len(bits) < n:
            if k % 4 == 0 and len(bits) < 2:
                bits.add((50, random.randint(0, 12)))      # force check bits in
            else:
                bits.add((random.randrange(W), random.randrange(32)))
        bits = sorted(bits)
        lines.append((syn_of(ref, bits), bits))
    with open(out, "w") as fo:
        for s, bits in lines:
            fo.write("%d %d %s\n" % (len(bits), s, " ".join("%d %d" % wb for wb in bits)))
    print("wrote %d vectors to %s" % (len(lines), out))


def cmd_check(bitfile, dump):
    ref = golden_frame(bitfile)
    tab = {}
    for line in open(dump, errors="replace"):
        p = line.split()
        if len(p) == 5 and p[0] == "SYN":
            tab[int(p[1])] = (int(p[2]), int(p[3]), int(p[4]))
    if len(tab) != 8192:
        print("FAIL: decode dump holds %d syndromes, expected 8192" % len(tab)); return 1
    fail = 0
    # 1. every single-bit position: syndrome -> RTL decode -> flip -> golden?
    good = 0; bad = []
    single = {}
    for w in range(W):
        for b in range(32):
            f = list(ref); f[w] ^= 1 << b
            s = syndrome(f)
            single[s] = (w, b)
            mw, mb, odd = tab[s]
            if odd == 1 and mw <= 100:
                f[mw] ^= 1 << mb                      # what CORRECT_SBU_S writes
            if f == ref: good += 1
            else: bad.append((w, b, s, mw, mb, odd))
    print("single-bit positions corrected to golden by the RTL decode: %d / 3232" % good)
    for w, b, s, mw, mb, odd in bad[:20]:
        print("    word %3d bit %2d  syndrome 0x%04X -> RTL word %3d bit %2d odd=%d" % (w, b, s, mw, mb, odd))
    if good != 3232 or len(single) != 3232: fail = 1
    chk = [(b, tab[syn_of(ref, [(50, b)])]) for b in range(13)]
    print("check bits (word 50 bit n -> RTL word,bit,odd): " +
          " ".join("%d:%d,%d,%d" % (b, t[0], t[1], t[2]) for b, t in chk))
    # 2. all 8192 syndromes: nothing else may claim a location, no index > 100
    alias = [s for s in range(8192) if tab[s][2] == 1 and s not in single]
    oor = [s for s in range(8192) if tab[s][0] > 100]
    oor_odd = [s for s in oor if tab[s][2] == 1]
    print("syndromes that are not a single-bit position but decode with odd=1: %d" % len(alias))
    print("syndromes whose word index is above 100: %d (with odd=1: %d)" % (len(oor), len(oor_odd)))
    if alias or oor: fail = 1
    n_odd = sum(1 for s in range(8192) if s & 0x1000)
    print("odd syndromes: %d = %d located + %d without location (>= 3 bits, declined)"
          % (n_odd, sum(1 for s in range(8192) if tab[s][2] == 1), n_odd - sum(1 for s in range(8192) if tab[s][2] == 1)))
    print("silicon cross-check (ILA 2026-11-23): w92 b27 -> 0x%04X (captured 0x1EFB), w50 b2 -> 0x%04X (0x1004), w50 b1 -> 0x%04X (0x1002)"
          % (syn_of(ref, [(92, 27)]), syn_of(ref, [(50, 2)]), syn_of(ref, [(50, 1)])))
    print("DECODE CHECK " + ("FAILED" if fail else "PASSED"))
    return fail


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("vectors", "check"):
        print(__doc__); sys.exit(2)
    if sys.argv[1] == "vectors":
        cmd_vectors(sys.argv[2], sys.argv[3]); sys.exit(0)
    sys.exit(cmd_check(sys.argv[2], sys.argv[3]))
