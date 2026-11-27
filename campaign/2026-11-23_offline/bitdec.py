#!/usr/bin/env python3
"""Offline 7-series bitstream decoder for the xc7z010 night builds (read-only analysis).

  frames(bitfile)            -> {far: [101 words]}   (FDRI stream walked with the part.json column table)
  Db                         -> prjxray-db zynq7 tilegrid + segbits
  Db.locate(far, word, bit)  -> tiles whose bit range covers that bit, with tile-relative "FF_BBB" address
  Db.features(tile, frames)  -> features (pips, LUT bits, ...) set in a tile for a given bitstream

Database: https://github.com/f4pga/prjxray-db (zynq7), cloned to DBROOT.
FAR layout: [25:23] block, [22] half (0 top, 1 bottom), [21:17] row, [16:7] column, [6:0] minor.
"""
import json, struct, sys, os, re, collections
DBROOT = os.environ.get("XRAYDB", "/tmp/offline_1123/prjxray-db/zynq7")
WORDS = 101

def far_fields(far):
    return dict(block=(far >> 23) & 7, half=(far >> 22) & 1, row=(far >> 17) & 31,
                col=(far >> 7) & 1023, minor=far & 127)

def far_sequence():
    """FAR order of the FDRI stream: block 0 top rows, bottom rows, then block 1; 2 pad frames per row."""
    p = json.load(open(f"{DBROOT}/xc7z010clg400-1/part.json"))["global_clock_regions"]
    seq = []
    for block, bus in ((0, "CLB_IO_CLK"), (1, "BLOCK_RAM")):
        for half, hn in ((0, "top"), (1, "bottom")):
            for row in sorted(p[hn]["rows"], key=int):
                cols = p[hn]["rows"][row]["configuration_buses"][bus]["configuration_columns"]
                for c in range(len(cols)):
                    for m in range(cols[str(c)]["frame_count"]):
                        seq.append((block << 23) | (half << 22) | (int(row) << 17) | (c << 7) | m)
                seq += [None, None]            # row pad frames
    return seq

def frames(bitfile):
    d = open(bitfile, "rb").read()
    i = d.find(b"\xaa\x99\x55\x66")
    n = (len(d) - i) // 4
    w = struct.unpack(">%dI" % n, d[i:i + 4 * n])
    k = 1; data = None
    while k < n:
        h = w[k]; t = h >> 29
        if t == 1:
            k += 1 + (h & 0x7FF)
        elif t == 2:
            wc = h & 0x7FFFFFF; data = w[k + 1:k + 1 + wc]; break
        else:
            k += 1
    seq = far_sequence()
    # stream = one frame per FAR in seq, plus one trailing pad frame
    assert len(data) // WORDS >= len(seq), (len(data) / WORDS, len(seq))
    out = {}
    for j, far in enumerate(seq):
        if far is not None:
            out[far] = data[j * WORDS:(j + 1) * WORDS]
    return out

class Db:
    def __init__(self):
        self.tg = json.load(open(f"{DBROOT}/xc7z010/tilegrid.json"))
        self.seg = {}
        self.bycol = collections.defaultdict(list)   # (block,half,row,col) -> [(tile, base_minor, frames, offset, words)]
        for name, t in self.tg.items():
            for bus, b in t["bits"].items():
                a = int(b["baseaddr"], 16)
                self.bycol[a >> 7].append((name, a & 127, b["frames"], b["offset"], b["words"], bus))
    def segbits(self, ttype, bus="CLB_IO_CLK"):
        key = (ttype, bus)
        if key not in self.seg:
            fn = f"{DBROOT}/segbits_{ttype.lower()}" + (".block_ram" if bus == "BLOCK_RAM" else "") + ".db"
            feats = []
            if os.path.exists(fn):
                for line in open(fn):
                    p = line.split()
                    if len(p) < 2 or "<" in line: continue
                    bits = []
                    for b in p[1:]:
                        neg = b.startswith("!"); f, o = b.lstrip("!").split("_")
                        bits.append((int(f), int(o), not neg))
                    feats.append((p[0], bits))
            self.seg[key] = feats
        return self.seg[key]
    def locate(self, far, word, bit):
        """tiles covering (far, word, bit) -> [(tile, type, bus, rel_frame, rel_bit)]"""
        out = []
        for name, m0, nfr, off, nw, bus in self.bycol.get(far >> 7, []):
            minor = far & 127
            if m0 <= minor < m0 + nfr and off <= word < off + nw:
                out.append((name, self.tg[name]["type"], bus, minor - m0, (word - off) * 32 + bit))
        return out
    def tilebit(self, fr, name, bus, relf, relb):
        t = self.tg[name]["bits"][bus]; a = int(t["baseaddr"], 16)
        return (fr[a + relf][t["offset"] + relb // 32] >> (relb % 32)) & 1
    def features(self, name, fr, bus="CLB_IO_CLK"):
        ty = self.tg[name]["type"]
        return [f for f, bits in self.segbits(ty, bus)
                if all(self.tilebit(fr, name, bus, a, b) == int(v) for a, b, v in bits)]
    def feats_using(self, ttype, relf, relb, bus="CLB_IO_CLK"):
        return [(f, bits) for f, bits in self.segbits(ttype, bus) if any(a == relf and b == relb for a, b, _ in bits)]

BUILDS = {"test": "bitstream/night_test.bit", "prod": "bitstream/night_prod.bit", "s4g64": "bitstream/night_s4g64.bit"}
ROOT = "/home/jvra/Unipi/fpgaMaster"
def load(build):
    return frames(f"{ROOT}/{BUILDS[build]}")

if __name__ == "__main__":
    db = Db()
    fr = {b: load(b) for b in BUILDS}
    for a in sys.argv[1:]:
        far, w, b = a.split(":"); far = int(far, 16); w = int(w); b = int(b)
        print(f"== 0x{far:06X} w{w} b{b}  {far_fields(far)}")
        print("   bit value:", {k: (v[far][w] >> b) & 1 for k, v in fr.items()})
        for name, ty, bus, rf, rb in db.locate(far, w, b):
            fu = db.feats_using(ty, rf, rb, bus)
            print(f"   tile {name} ({ty}) rel {rf:02d}_{rb:02d}; segbits features using this bit: {len(fu)}")
            for f, bits in fu:
                print("      ", f, " ".join(("" if v else "!") + f"{x:02d}_{y:02d}" for x, y, v in bits))
            for k, v in fr.items():
                on = db.features(name, v, bus)
                grp = [f for f in on if any(f.split(".")[1] == g.split(".")[1] for g, _ in fu)]
                print(f"   [{k}] features ON in this tile sharing a destination with the bit: {grp}")
