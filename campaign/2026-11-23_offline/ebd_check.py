#!/usr/bin/env python3
"""What does Vivado's essential-bits file (.ebd) actually mark?  s4g64 only (the only build with a checkpoint).
 1. frame alignment of the .ebd from the .ll (all anchors, not one per column) and cross-check against far_sequence()
 2. agreement between 'bit is 1 in the bitstream' and 'bit is essential'
 3. for every USED INT routing mux: are its set select bits essential?  are its UNSET select bits essential?
 4. the directed bits
"""
import re, sys, collections
from bitdec import Db, load, far_sequence, far_fields
D = sys.argv[1] if len(sys.argv) > 1 else "/tmp/offline_1123/s4"
FB = 101 * 32
# --- 1. alignment
base = {}
pat = re.compile(r"^Bit\s+(\d+)\s+0x([0-9A-Fa-f]+)\s+(\d+)\s")
for line in open(f"{D}/design.ll"):
    m = pat.match(line)
    if m:
        off, far, fo = int(m.group(1)), int(m.group(2), 16), int(m.group(3))
        b = off - fo
        if base.setdefault(far, b) != b: print("inconsistent anchor", hex(far))
seq = far_sequence()
pos = {far: j for j, far in enumerate(seq) if far is not None}
deltas = collections.Counter(base[f] - pos[f] * FB for f in base if f in pos)
print(f"1. .ll anchors: {len(base)} frames; (ll frame base) - (far_sequence index * 3232) = {dict(deltas)}")
lead = deltas.most_common(1)[0][0]
SHIFT = int(sys.argv[2]) if len(sys.argv) > 2 else 101       # ebd_align.py: the .ebd carries one leading pad frame
lead += SHIFT * 32
print(f"   using ebd word index = ll_offset//32 + {SHIFT}  (selfupset_ebd.py uses + 0)")
words = [l.strip() for l in open(f"{D}/design.ebd") if len(l.strip()) == 32 and set(l.strip()) <= {"0", "1"}]
print(f"   ebd words {len(words)} = {len(words)/101:.2f} frames; bitstream order index covers {len(seq)} frames (+pads)")
def ess(far, w, b):
    i = (lead + pos[far] * FB) // 32 + w
    return i < len(words) and words[i][31 - b] == "1"
# --- 2. bitstream 1s vs essential
fr = load("s4g64")
n11 = n10 = n01 = 0
for far, f in fr.items():
    if far >> 23: continue
    for w in range(101):
        if w == 50: continue
        i = (lead + pos[far] * FB) // 32 + w
        e = int(words[i], 2) if i < len(words) else 0
        v = f[w]
        n11 += bin(v & e).count("1"); n10 += bin(v & ~e).count("1"); n01 += bin(e & ~v & 0xFFFFFFFF).count("1")
print(f"2. block-0 bits (word 50 excluded): set&essential={n11}  set&NOT-essential={n10}  essential&clear={n01}")
print(f"   -> {100*n11/(n11+n10):.1f}% of the bitstream's 1-bits are marked essential under this alignment")
# --- 3. used INT muxes
db = Db()
st = collections.Counter()
ex = []
for name, t in db.tg.items():
    if t["type"] not in ("INT_L", "INT_R"): continue
    bb = t["bits"].get("CLB_IO_CLK")
    if not bb: continue
    a0 = int(bb["baseaddr"], 16); off = bb["offset"]
    on = db.features(name, fr)
    used = {f.split(".")[1] for f in on}
    muxbits = collections.defaultdict(set)
    for f, bits in db.segbits(t["type"]):
        d = f.split(".")[1]
        if d in used:
            for x, y, _ in bits: muxbits[d].add((x, y))
    for d, bs in muxbits.items():
        for x, y in bs:
            far = a0 + x; w = off + y // 32; b = y % 32
            v = (fr[far][w] >> b) & 1; e = ess(far, w, b)
            st[(v, e)] += 1
            if v == 0 and not e and len(ex) < 5: ex.append((name, d, f"{x:02d}_{y:02d}", hex(far), w, b))
tot0 = st[(0, True)] + st[(0, False)]; tot1 = st[(1, True)] + st[(1, False)]
print(f"3. select bits of USED INT muxes: set bits {tot1}: essential {st[(1,True)]} ({100*st[(1,True)]/tot1:.1f}%);"
      f" UNSET bits {tot0}: essential {st[(0,True)]} ({100*st[(0,True)]/tot0:.1f}%)")
print("   examples of unset, non-essential select bits of used muxes:", ex)
# --- 4. directed bits
for a in ["400D16:34:11", "001508:24:13", "401405:66:3", "40150E:41:5", "40150F:41:5", "40158E:41:5", "40150E:44:11", "40150E:65:3", "40150E:20:3"]:
    far, w, b = a.split(":"); far = int(far, 16); w = int(w); b = int(b)
    print(f"4. s4g64 0x{far:06X} w{w} b{b}: bit={(fr[far][w]>>b)&1} essential={ess(far,w,b)}")
