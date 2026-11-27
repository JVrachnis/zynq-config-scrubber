#!/usr/bin/env python3
"""xc7z010 configuration-memory geometry and bitstream/mask/readback parsing.

Shared by rb_compare.py, selfupset_ebd.py and gen_vectors.py so that every tool
indexes frames the same way: BY FAR SEQUENCE, not by .ll flip-flop anchors
(anchor-less interconnect columns 22, 25, 34, 39, 42, 46, 49 were invisible to
the old selfupset_ebd.py).

FAR layout: [25:23] block, [22] half (0 top, 1 bottom), [21:17] row, [16:7] column, [6:0] minor.
Frame = 101 words; word 50 = HCLK row, bits [12:0] of word 50 = frame ECC.

Column table: the device's configuration columns (public xc7z010 data, identical
to prjxray-db zynq7/xc7z010clg400-1/part.json). 56 columns per half-row. Columns
0-17 and 28-33 exist in the address space but hold NO programmable-logic cells:
all-zero in every bitstream and 100 % masked in Vivado's .msk (PS shadow / skipped
columns) - this is the "never injectable" 32 % of the scanned frames.
NB rtl/v1.8/device_geometry_pkg.vhd lists 43 minors for columns 0 and 55 where the
device has 42: its 43rd "minor" is the row pad frame.

Self-test:  python3 z7geom.py --selftest
"""
import struct, sys, hashlib

WORDS = 101
FRAME_BITS = WORDS * 32
CLB_COLS = [42, 30, 36, 36, 36, 36, 28, 36, 36, 28, 36, 36, 36, 36, 28, 36, 36, 28,
            36, 36, 36, 36, 28, 36, 36, 28, 36, 36, 36, 36, 36, 36, 36, 36, 30, 36,
            36, 36, 36, 30, 36, 36, 28, 36, 36, 36, 28, 36, 36, 28, 36, 36, 36, 36, 30, 42]
BRAM_COLS = [128] * 5
PHANTOM_COLS = set(range(0, 18)) | set(range(28, 34))     # no PL cells (see above)
DYNAMIC_COLS = set(range(19, 25))                          # AXI interconnect SRL FIFOs; guard refuses
# column classes of the columns that hold cells (campaign/2026-11-23_offline/ANALYSIS.md §1)
BRAM_INT_COLS = {22, 42, 49}          # BRAM_L/R + its INT column
DSP_INT_COLS = {25, 46}
CFG_CLK_COLS = {34, 39, 54}           # CFG_CENTER/XADC + INT, clock spine, right edge
EDGE_COLS = {18, 55}
INT_MINORS = 26                       # minors 0-25 = interconnect in every column

def far(block, half, row, col, minor):
    return (block << 23) | (half << 22) | (row << 17) | (col << 7) | minor

def far_fields(f):
    return dict(block=(f >> 23) & 7, half=(f >> 22) & 1, row=(f >> 17) & 31, col=(f >> 7) & 1023, minor=f & 127)

def far_sequence():
    """FAR of every frame of the FDRI stream, in order; None = row pad frame.
    Block 0 top, block 0 bottom, block 1 top, block 1 bottom; 2 pad frames after each row."""
    seq = []
    for block, cols in ((0, CLB_COLS), (1, BRAM_COLS)):
        for half in (0, 1):
            for c, n in enumerate(cols):
                seq += [far(block, half, 0, c, m) for m in range(n)]
            seq += [None, None]
    return seq

def col_class(col, minor):
    """resource class of a block-0 frame: phantom | dynamic | CLB | INT | BRAM-INT | DSP-INT | CFG | EDGE"""
    if col in PHANTOM_COLS: return "phantom"
    if col in DYNAMIC_COLS: return "dynamic"
    if col in BRAM_INT_COLS: return "BRAM-INT" if minor < INT_MINORS else "BRAM-CFG"
    if col in DSP_INT_COLS: return "DSP-INT" if minor < INT_MINORS else "DSP-CFG"
    if col in CFG_CLK_COLS: return "CFG-INT" if minor < INT_MINORS else "CFG"
    if col in EDGE_COLS: return "EDGE"
    return "INT" if minor < INT_MINORS else "CLB"

def _fdri(path):
    """payload words of the first type-2 packet (FDRI) of a .bit / .msk / .bin-with-header file"""
    d = open(path, "rb").read()
    i = d.find(b"\xaa\x99\x55\x66")
    if i < 0: raise ValueError(f"{path}: no sync word")
    n = (len(d) - i) // 4
    w = struct.unpack(">%dI" % n, d[i:i + 4 * n])
    k = 1
    while k < n:
        h = w[k]; t = h >> 29
        if t == 1: k += 1 + (h & 0x7FF)
        elif t == 2:
            wc = h & 0x7FFFFFF
            return w[k + 1:k + 1 + wc]
        else: k += 1
    raise ValueError(f"{path}: no FDRI type-2 packet")

def frames_from_words(words, pad_frames=0):
    seq = far_sequence()
    need = (len(seq) + pad_frames) * WORDS
    if len(words) < need: raise ValueError(f"stream too short: {len(words)} words < {need}")
    out = {}
    for j, f in enumerate(seq):
        if f is not None:
            a = (j + pad_frames) * WORDS
            out[f] = words[a:a + WORDS]
    return out

def bit_frames(path):
    """{far: tuple of 101 words} for a .bit or .msk"""
    return frames_from_words(_fdri(path))

def sha256(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()

def popcount(x): return bin(x).count("1")

def selftest():
    seq = far_sequence()
    n0 = sum(1 for f in seq if f is not None and not f >> 23)
    assert len(seq) == 5152 and n0 == 3864, (len(seq), n0)
    assert seq[0] == 0 and seq[42] == far(0, 0, 0, 1, 0)
    assert far_fields(0x40150E) == dict(block=0, half=1, row=0, col=42, minor=14)
    assert col_class(42, 14) == "BRAM-INT" and col_class(5, 0) == "phantom" and col_class(40, 30) == "CLB"
    scanned = sum(CLB_COLS[18:]) + sum(CLB_COLS)             # scrubber: top cols 18-55, bottom 0-55
    print(f"z7geom selftest ok: {len(seq)} frames in stream, {n0} block-0; device top18-55+bottom = {scanned} "
          f"(scrubber table says 3251 = device + {3251 - scanned} pad 'minors')")
    ph = sum(CLB_COLS[c] for c in PHANTOM_COLS if c >= 18) + sum(CLB_COLS[c] for c in PHANTOM_COLS)
    print(f"phantom frames inside the scanned set: {ph} ({100 * ph / scanned:.1f} %)")

if __name__ == "__main__":
    if "--selftest" in sys.argv: selftest()
    else: print(__doc__)
