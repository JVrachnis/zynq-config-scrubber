#!/usr/bin/env python3
"""sem_adjudicate.py <readback.bin> --bit B --msk M --planted F:W:M ...   (NOT RUN YET)
Classifies the readback-vs-bitstream difference (under the .msk) against the bits that were planted:
  residual  = planted bits still flipped (not corrected)
  wrong     = differing bits that were NOT planted (a write nobody asked for: wrong-bit write), with the
              planted frame they share, if any (attribution)
Prints one line:  ADJ clean=<0|1> planted=<n> residual=<n> wrong=<n> wrong_list=[...]
Uses the repo's rb_compare.py / z7geom.py read-only (alignment self-check included)."""
import argparse, sys
sys.path.insert(0, "/home/jvra/Unipi/fpgaMaster-int/vivado")
import z7geom as G
import rb_compare as R

ap = argparse.ArgumentParser()
ap.add_argument("rb"); ap.add_argument("--bit", required=True); ap.add_argument("--msk", required=True)
ap.add_argument("--planted", nargs="*", default=[])
a = ap.parse_args()
ref = G.bit_frames(a.bit); msk = G.bit_frames(a.msk); words = R.rb_words(a.rb)
pad, _ = R.align(words, ref, msk, verbose=False)
d = R.diff_bits(R.rb_frames(words, pad), ref, msk)
got = {(f, w, b) for f, w, x in d for b in range(32) if (x >> b) & 1}
want = set()
for e in a.planted:
    f, w, m = e.split(":"); f, w, m = int(f, 16), int(w), int(m, 16)
    want |= {(f, w, b) for b in range(32) if (m >> b) & 1}
residual = got & want; wrong = sorted(got - want)
pf = {f for f, _, _ in want}
wl = [f"0x{f:06X}:{w}:{b}{'(planted-frame)' if f in pf else ''}" for f, w, b in wrong[:20]]
print(f"ADJ clean={int(not got)} planted={len(want)} residual={len(residual)} wrong={len(wrong)} wrong_list={wl}")
