#!/usr/bin/env python3
"""syndrome_check.py [bitfile] [synmap_dump]

1. Reference 7-series frame-ECC encoder (the published prjxray algorithm),
   validated against every frame of a project bitstream (ECC(frame) must equal
   word 50 bits [12:0]).
2. Exhaustive single-bit test: all 3232 bit positions of a frame are flipped;
   the resulting 13-bit syndrome is decoded with the RTL mapping (taken from
   the GHDL dump of the verbatim syndrome_handler expressions if given,
   otherwise from a Python port) and compared with the true (word, bit).
3. Classification of all 8192 syndromes under the RTL decode."""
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
    e = ecc(frame)
    h = (e ^ stored) & 0xFFF
    ones = 0
    for idx in range(W):
        ones ^= bin(frame[idx]).count("1") & 1          # includes the 13 stored bits
    return h | (ones << 12)

def rtl_map_py(s):
    hi = (s >> 5) & 0x7F
    if hi < 32: w = (hi - 25) & 0x7F
    elif hi < 64: w = (hi - 26) & 0x7F
    else: w = (hi - 27) & 0x7F
    odd = (s >> 12) & 1 if (s & 0xFFF) else 0
    return w, s & 31, odd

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

rtl = rtl_map_py; src = "python port"
if len(sys.argv) > 2:
    tab = {}
    for line in open(sys.argv[2], errors="replace"):
        p = line.split()
        if len(p) == 5 and p[0] == "SYN": tab[int(p[1])] = (int(p[2]), int(p[3]), int(p[4]))
    assert len(tab) == 8192, len(tab)
    bad = [s for s in range(8192) if tab[s] != rtl_map_py(s)]
    print("GHDL dump of the verbatim RTL decode vs python port: %d/8192 differ" % len(bad))
    rtl = lambda s: tab[s]; src = "GHDL dump of the RTL expressions"

# ---- 1. validate the reference encoder on a real bitstream -----------------
ref = None
if len(sys.argv) > 1 and sys.argv[1] != "-":
    fr = bit_frames(sys.argv[1])
    nz = [f for f in fr if any(f)]
    ok = sum(1 for f in nz if ecc(f) == (f[50] & 0x1FFF))
    zero_syn = sum(1 for f in nz if syndrome(f) == 0)
    print("reference encoder vs %s: %d frames, %d non-zero, ECC matches word50[12:0] in %d, syndrome==0 in %d"
          % (sys.argv[1].split("/")[-1], len(fr), len(nz), ok, zero_syn))
    cand = [f for f in nz if ecc(f) == (f[50] & 0x1FFF) and sum(bin(x).count("1") for x in f) > 200]
    ref = list(cand[len(cand) // 2]) if cand else None
if ref is None:
    random.seed(1); ref = [random.getrandbits(32) for _ in range(W)]
    ref[50] &= 0xFFFFE000; ref[50] |= ecc(ref)
assert syndrome(ref) == 0

# ---- 2. exhaustive single-bit --------------------------------------------
print("\nexhaustive single-bit flips (3232 positions), RTL decode = %s" % src)
wrong = []; right = 0; notodd = []
for w in range(W):
    for b in range(32):
        f = list(ref); f[w] ^= 1 << b
        s = syndrome(f)
        mw, mb, odd = rtl(s)
        if (mw, mb) == (w, b) and odd == 1: right += 1
        else: wrong.append((w, b, s, mw, mb, odd))
print("  decoded to the flipped bit, odd=1 : %d" % right)
print("  decoded WRONGLY                   : %d" % len(wrong))
for w, b, s, mw, mb, odd in wrong:
    kind = "out of range (no flip possible)" if mw > 100 else "IN RANGE -> a different, correct bit would be flipped"
    print("    word %3d bit %2d  syndrome 0x%04X -> RTL word %3d bit %2d odd=%d   %s" % (w, b, s, mw, mb, odd, kind))

# ---- 3. all 8192 syndromes -------------------------------------------------
single = {}
for w in range(W):
    for b in range(32):
        if w == 50 and b <= 12: continue
        single[pos(w, b) | 0x1000] = (w, b)
assert len(single) == 3219
cls = {"single data bit, decoded right": 0, "single data bit, decoded WRONG": 0,
       "odd, not a data-bit position, decoded IN RANGE (alias)": 0,
       "odd, not a data-bit position, decoded out of range": 0,
       "even/zero Hamming part (odd=0)": 0}
alias = []
for s in range(8192):
    mw, mb, odd = rtl(s)
    if s in single:
        cls["single data bit, decoded right" if (mw, mb) == single[s] and odd else "single data bit, decoded WRONG"] += 1
    elif odd:
        if mw <= 100:
            cls["odd, not a data-bit position, decoded IN RANGE (alias)"] += 1; alias.append((s, mw, mb))
        else: cls["odd, not a data-bit position, decoded out of range"] += 1
    else: cls["even/zero Hamming part (odd=0)"] += 1
print("\nall 8192 syndromes under the RTL decode:")
for k, v in cls.items(): print("  %-58s %5d" % (k, v))
words = sorted(set(a[1] for a in alias))
print("  alias target words:", words)
print("  silicon cross-check (ILA 2026-11-23, CERN_0): w92 b27 -> 0x%04X (captured 0x1EFB); w50 b2 -> 0x1004; w50 b1 -> 0x1002"
      % (pos(92, 27) | 0x1000))
