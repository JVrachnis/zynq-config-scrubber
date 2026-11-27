#!/usr/bin/env python3
"""Beam-data replay vectors: real CERN-2018 / GSI-2019 upset EVENTS as injection sets.

  gen_replay.py S --msk M [--seed N] [--beam DIR]       regenerate from the beam CSVs -> replay_events_S<S>_p.tcl
  gen_replay.py S --retarget OLD.tcl --msk M [--out F]  re-target an existing events file onto plantable columns
        [--ebd X.ebd[.xz] --bit X.bit]                  ... and off the design's essential bits (per build!)
  gen_replay.py --audit FILE --msk M                    how many events of FILE can be planted at all
  gen_replay.py --selftest --msk M

An event = all upset bits recorded in one (capture, half, row, column) group of the
readback-differencing database. Minors, words and bits are kept; only the COLUMN is
re-targeted onto the test device (Frame ECC and vertical parity are linear, so the column
does not matter to the code's algebra).

2026-11-23 changes (METHODS_AUDIT N1, #24, #38; ANALYSIS §5):
  * columns 19-24 are no longer targets: the Rev 1.15 guard refuses them (113 of 355 and
    85 of 300 September events were refused outright and still counted "corrected");
  * no event may touch a masked / unimplemented bit of the target build (--msk): such a
    frame never lands and the event is then a smaller event than the one named;
  * minors are checked against the DEVICE's column table (z7geom), the old margin of 3
    (which funnelled every high-minor event into top column 55) is gone - landing and
    restore are verified by readback in replay.tcl, not by the FAR+2 capture;
  * no pandas: the CSVs are read with the csv module (the system Python has no pandas);
  * the September files replay_events_S*.tcl are not overwritten (new files end in _p).
The model prediction (_p1/_p0 in the name) is unchanged: single-bit frames by ECC; a
multi-bit frame must be alone in its subgroup (minor mod S).
"""
import sys, random, re, os, csv, argparse
import z7geom as G

HERE = os.path.dirname(os.path.abspath(__file__))
PLANT_COLS = [c for c in range(18, 56) if c not in G.PHANTOM_COLS and c not in G.DYNAMIC_COLS]
COLS = "time_tag,time_tag2,readback_capture,is_angled,golden_bit_value,frame_address,frame_index,block_type,top_bot,row_address,column_address,minor_address,word_of_frame,bit_word,bit_frame,masked_bit,masked_frame,essential_bit,non_essential_frame,logic_block,specific_logic,specific_logic_2".split(",")

def predict(frames, S):
    sub = {}
    for m, bits in frames.items(): sub.setdefault(m % S, []).append(m)
    return int(all(len(bits) == 1 or len(sub[m % S]) == 1 for m, bits in frames.items()))

ESS = None      # essential-bit array (FAR-sequence order) when --ebd is given
SEQIDX = {f: j for j, f in enumerate(G.far_sequence()) if f is not None}

def plantable(half, col, frames, msk):
    """'' if every upset of the event can be planted in (half, col), else the reason"""
    if col in G.DYNAMIC_COLS: return "guarded-column"
    if col in G.PHANTOM_COLS or (half == 0 and col < 18): return "no-cells"
    if max(frames) >= G.CLB_COLS[col]: return "minor-out-of-range"
    for m, bits in frames.items():
        f = G.far(0, half, 0, col, m)
        if any((msk[f][w] >> b) & 1 for w, b in bits): return "masked-bit"
    if ESS is not None:
        # an event that flips an ESSENTIAL bit of the design under test (scrubber, injector,
        # AXI) is a self-upset trial, not a test of the code on that pattern: on silicon
        # (B3_01, CERN_6) the injector's own readback returned garbage while such bits were held
        for m, bits in frames.items():
            j = SEQIDX[G.far(0, half, 0, col, m)]
            if any((int(ESS[j * G.WORDS + w]) >> b) & 1 for w, b in bits): return "essential-bit"
    return ""

def retarget(half, frames, msk, rng):
    cols = [c for c in PLANT_COLS if not plantable(half, c, frames, msk)]
    return rng.choice(cols) if cols else None

def fmt(name, half, col, frames):
    ups = []
    for m, bits in frames.items():
        words = {}
        for w, b in bits: words[w] = words.get(w, 0) | (1 << b)
        ups += [f"{{0x{G.far(0, half, 0, col, m):06X} {w} 0x{mask:08X}}}" for w, mask in words.items()]
    return f"  {{{name} " + " ".join(ups) + "}"

def parse_events(path):
    out = []
    for line in open(path):
        m = re.match(r"\s*\{(\S+) (.*)\}\s*$", line)
        if not m: continue
        frames = {}; half = col = None
        for a, w, k in re.findall(r"\{0x([0-9A-Fa-f]+) (\d+) 0x([0-9A-Fa-f]+)\}", m.group(2)):
            f = int(a, 16); half = (f >> 22) & 1; col = (f >> 7) & 0x3FF; k = int(k, 16)
            frames.setdefault(f & 0x7F, []).extend((int(w), b) for b in range(32) if k >> b & 1)
        out.append((m.group(1), half, col, frames))
    return out

def audit(path, msk, quiet=False):
    ev = parse_events(path); why = {}
    for name, half, col, frames in ev:
        r = plantable(half, col, frames, msk) or "plantable"; why[r] = why.get(r, 0) + 1
    if not quiet: print(f"{path}: {len(ev)} events: " + ", ".join(f"{k} {v}" for k, v in sorted(why.items())))
    return why, len(ev)

def write(path, lines, hdr):
    open(path, "w").write("\n".join(hdr + ["set EVENTS {"] + lines + ["}", ""]))
    print(f"wrote {path}: {len(lines)} events")

def do_retarget(a, msk):
    rng = random.Random(a.seed); lines = []; moved = kept = dropped = 0
    for name, half, col, frames in parse_events(a.retarget):
        if plantable(half, col, frames, msk):
            col = retarget(half, frames, msk, rng)
            if col is None: dropped += 1; continue
            moved += 1
        else: kept += 1
        lines.append(fmt(name, half, col, frames))
    out = a.out or a.retarget.replace(".tcl", "_p.tcl")
    write(out, lines, [f"# Beam events of {os.path.basename(a.retarget)} re-targeted onto PLANTABLE columns (no 19-24, no masked bit).",
                       f"# gen_replay.py --retarget, seed {a.seed}, msk_sha256 {G.sha256(a.msk)[:16]}: kept {kept}, moved {moved}, dropped {dropped}"])
    return out

def load_csv(path):
    """CLB rows grouped as events, in first-appearance order: [(half, {minor: [(word, bit)]}, masked_rows)]"""
    with open(path, newline="") as fh:
        first = fh.readline(); fh.seek(0)
        rd = csv.DictReader(fh) if "block_type" in first else csv.DictReader(fh, fieldnames=COLS)
        groups = {}
        for r in rd:
            if r["block_type"] != "CLB": continue
            try: col, m, w, b = (int(float(r[k])) for k in ("column_address", "minor_address", "word_of_frame", "bit_word"))
            except (ValueError, TypeError): continue
            g = groups.setdefault((r["time_tag"], r["top_bot"], r["row_address"], col), {})
            g.setdefault(m, set()).add((w, b))
    return [(0 if str(k[1]).strip().lower().startswith("t") else 1, {m: sorted(v) for m, v in g.items()}) for k, g in groups.items()]

def from_beam(a, msk):
    rng = random.Random(a.seed); events = []
    for tag, sub in (("CERN", "CERN2018/CERN2018_UPSETS.csv"), ("GSI", "GSI2019/GSI2019_UPSETS.csv")):
        ev = load_csv(os.path.join(a.beam, sub))
        multi = [e for e in ev if len(e[1]) >= 2]
        smb = sorted((e for e in ev if len(e[1]) == 1 and sum(map(len, e[1].values())) >= 2), key=lambda e: -sum(map(len, e[1].values())))
        sb = [e for e in ev if len(e[1]) == 1 and sum(map(len, e[1].values())) == 1]
        big = [e for e in multi if len(e[1]) >= 4]; f3 = [e for e in multi if len(e[1]) == 3]; f2 = [e for e in multi if len(e[1]) == 2]
        events += [(tag,) + e for e in big + rng.sample(f3, min(60, len(f3))) + rng.sample(f2, min(60, len(f2))) + smb[:10] + rng.sample(sb, min(10, len(sb)))]
    lines = []; skipped = 0
    for i, (tag, half, frames) in enumerate(events):
        col = retarget(half, frames, msk, rng)
        if col is None: skipped += 1; continue
        nb = sum(map(len, frames.values()))
        lines.append(fmt(f"{tag}_{i}_f{len(frames)}_b{nb}_p{predict(frames, a.S)}", half, col, frames))
    write(a.out or os.path.join(HERE, f"replay_events_S{a.S}_p.tcl"), lines,
          [f"# Real beam events re-targeted onto plantable columns. gen_replay.py S={a.S} seed {a.seed} msk_sha256 {G.sha256(a.msk)[:16]}",
           f"# {len(events)} selected, {skipped} not plantable in any column (minor range or masked bits)"])

def selftest(a, msk):
    ok = True; old = os.path.join(HERE, "replay_events_S2.tcl")
    why, n = audit(old, msk)
    print("1 the September S2 list contains events the guard refuses:", why.get("guarded-column", 0)); ok &= why.get("guarded-column", 0) > 0
    a.retarget = old; a.out = "/tmp/_gen_replay_selftest.tcl"; out = do_retarget(a, msk)
    why2, n2 = audit(out, msk); print("2 after re-targeting every event is plantable:", why2 == {"plantable": n2}); ok &= why2 == {"plantable": n2}
    e1 = {x[0]: x[3] for x in parse_events(old)}; e2 = {x[0]: x[3] for x in parse_events(out)}
    same = all(e1[k] == e2[k] for k in e2); print("3 minors / words / bits of every event unchanged:", same); ok &= same
    f = {4: [(10, 3), (10, 4)], 6: [(11, 3), (11, 4)]}
    print("4 model: two multi-bit frames in one subgroup -> p0 at S=2:", predict(f, 2) == 0, "; distinct subgroups at S=4 -> p1:", predict({4: f[4], 5: f[6]}, 4) == 1)
    ok &= predict(f, 2) == 0 and predict({4: f[4], 5: f[6]}, 4) == 1
    os.unlink(out); print("gen_replay selftest", "ok" if ok else "FAILED"); sys.exit(0 if ok else 1)

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("S", nargs="?", type=int, default=2)
    for k in ("msk", "retarget", "audit", "out", "ebd", "bit"): ap.add_argument("--" + k)
    ap.add_argument("--beam", default="/home/jvra/Unipi/fpgaCern/temp"); ap.add_argument("--seed", type=int, default=20261123)
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if not a.msk: sys.exit("need --msk (readback mask of the target build, builds/<name>_<rev>/<name>.msk)")
    msk = G.bit_frames(a.msk)
    if a.ebd:      # --ebd X.ebd[.xz] --bit X.bit : also keep events off the design's essential bits
        import selfupset_ebd as E
        bs = E.stream_array(G.bit_frames(a.bit)); ebd = E.load_ebd(a.ebd)
        if not E.check_alignment(E.alignment(bs, E.stream_array(msk), ebd), "ebd vs " + os.path.basename(a.bit)): sys.exit(2)
        ESS = E.ebd_at(ebd, len(bs), E.SHIFT)
    if a.selftest: selftest(a, msk)
    if a.audit: audit(a.audit, msk); sys.exit(0)
    if a.retarget: do_retarget(a, msk); sys.exit(0)
    from_beam(a, msk)
