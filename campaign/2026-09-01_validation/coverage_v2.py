#!/usr/bin/env python3
"""
coverage_v2.py - outcome model of the 2-D scrubber on the beam upset databases.

Successor of coverage.py (left untouched). It answers a different question:
not "what fraction of upset frames does the code's capacity cover" but "what
happens to each recorded upset under the scrubber as built", with explicit
outcome classes, several units, and baselines evaluated on the same data.

  python3 coverage_v2.py --selftest          synthetic cases with known answers
  python3 coverage_v2.py --legacy            reproduce the coverage.py headline
  python3 coverage_v2.py --out DIR           full run; writes results.json, tables.md

Stdlib only, deterministic (the Monte-Carlo window study uses fixed seeds).

WHAT IS COMPUTED FROM DATA, WHAT IS MODELLED
  data      CERN2018_UPSETS.csv / GSI2019_UPSETS.csv (find_errors.py output of the
            fpgaCern tree). Records with block_type == 'CLB' (FAR block type 000)
            are used; BRAM-content frames are not scanned by the scrubber.
  devices   CERN: 10,009-frame part (XC7Z020). GSI: 32,969-frame part
            (XC7Z045/XC7Z035 die). The model runs the code on the BEAM device's
            own (half, row, column, minor) geometry; nothing is mapped onto the
            xc7z010. See campaign/2026-11-23_coverage/COVERAGE_V2.md.
  static    masked_bit == 0 in the CSV = not masked by the .msd of the irradiated
            design (rad_test_1.msd / rad_test_3.msd). masked_bit == 1 records are
            LUT-RAM/SRL contents and flip-flop capture cells of the test design
            (all carry a Ram=/Latch= tag): user state, not configuration.
            Every result is printed for "all" and for "static" bits.
  ECC       7-series frame ECC, reference encoder of
            campaign/2026-11-23_audit/repro/syndrome_check.py (prjxray icap_ecc),
            used in its linear form: syndrome(flips) = XOR of per-bit codes.
  2-D code  the RTL decision table of RTL_AUDIT.md section 2 (rows 1-7), iterated
            pass after pass until nothing changes:
              row 1  exactly one registered frame in the subgroup -> whole frame
                     := frame XOR (golden XOR current subgroup parity); syndrome
                     not consulted
              row 2  several registered, odd syndrome, parity bit at the decoded
                     position set -> flip that bit, clear the parity bit
              row 3  odd, parity bit clear -> queued
              row 4  not odd -> nothing, subgroup marked uncorrectable
              row 5  two queued entries decode to the same (word, bit) -> flip it
                     in both
              row 6  one queued entry left, subgroup not marked -> row-1 write
            "registered" = Frame-ECC syndrome != 0 (the only detector).
            Subgroup = minor mod S; group = FAR >> log2(G) (column for G >= 64,
            column split at minor 32 for G = 32).
            Variant "veto": rows 1 and 6 write only if the syndrome of the
            pattern to be applied equals the frame's stored syndrome
            (RESEARCH_AUDIT 2.6); rows 2 and 5 are unchanged.
            Phase-2 handling of three or more queued entries is my reading of
            algorithm_state_machine.vhd (pair off equal decodes; a single
            leftover gets row 6; two leftovers mark the subgroup). It is never
            exercised by a single-ion event in either database.
  NOT modelled: upsets in the scrubber itself or in the golden store, the 2G
            syndrome-store limit, D1 (last-column parity phase slip), masked /
            skipped frames, arrivals during an episode. The ECC-located path is
            the RTL decode including its check-bit behaviour (RTL_AUDIT 5).

OUTCOME CLASSES (per upset frame; an event takes the worst class of its frames)
  C  corrected            frame ends equal to golden, no wrong bit ever written
  U  uncorrected-detected frame still wrong, syndrome != 0 (livelock/mark-and-skip)
  N  undetected           frame still wrong, syndrome == 0 (never registered)
  M  mis-corrected        a write set at least one previously correct bit wrong
                          (Mt = and the frame was clean again at the end)
UNITS
  frame    one (window, frame) with >= 1 upset bit
  mbframe  the same, >= 2 upset bits
  event    one time-coincident set of upsets in one column (see WINDOWS)
  bit      upset bits; "left" = original bits still wrong, "new" = bits made wrong
WINDOWS (which upsets are present together when the scrubber acts)
  particle each connected cluster alone (|d minor| <= 1, |d bit| <= --cluster-db
           inside one column and capture). This is the 6 ms pass: at the beam's
           own flux two clusters share a pass with probability ~1e-4.
  capture  everything recorded in one readback of one column (40.8 s CERN,
           13.1 s GSI median) - the assumption of coverage.py.
  T        clusters get a uniform random arrival inside their capture interval
           and are binned in windows of T seconds (2.1 s = pre-Rev-1.10 pass).
"""
import argparse, csv, json, math, os, random, statistics, sys
from collections import Counter, defaultdict

W = 101
NBITS = W * 32
DEFAULT_DATA = os.environ.get('BEAM_DATA', os.path.expanduser('~/Unipi/fpgaCern/temp'))
DATASETS = (('CERN 2018', 'CERN2018/CERN2018_UPSETS.csv'), ('GSI 2019', 'GSI2019/GSI2019_UPSETS.csv'))
COLS = ("time_tag,time_tag2,readback_capture,is_angled,golden_bit_value,frame_address,frame_index,block_type,"
        "top_bot,row_address,column_address,minor_address,word_of_frame,bit_word,bit_frame,masked_bit,masked_frame,"
        "essential_bit,non_essential_frame,logic_block,specific_logic,specific_logic_2").split(',')
CLASSES = ('C', 'U', 'N', 'M')
WORST = {'C': 0, 'U': 1, 'N': 2, 'M': 3}

# ----------------------------------------------------------------------------
# Frame ECC
# ----------------------------------------------------------------------------
def pos(idx, bit):
    """Hamming position code of data bit (word idx, bit) - prjxray icap_ecc()."""
    v = idx * 32
    if idx > 0x25: v += 0x1360
    elif idx > 0x6: v += 0x1340
    else: v += 0x1320
    return (v + bit) & 0xFFF

def bit_syndrome(w, b):
    """13-bit FRAME_ECCE2 syndrome of one flipped bit. Word 50 bits [12:0] are
    the stored check bits: bit i<12 gives (1<<i), bit 12 only the overall parity."""
    if w == 50 and b < 13:
        return 0x1000 if b == 12 else ((1 << b) | 0x1000)
    return pos(w, b) | 0x1000

SYN = [bit_syndrome(i >> 5, i & 31) for i in range(NBITS)]
SINGLE = {SYN[i]: i for i in range(NBITS)}          # syndrome -> bit index, all 3232 distinct

def syndrome(bits):
    s = 0
    for i in bits: s ^= SYN[i]
    return s

def rtl_decode(s):
    """syndrome_handler.vhd decode (RTL_AUDIT 5): (word, bit, odd)."""
    hi = (s >> 5) & 0x7F
    if hi < 32: w = (hi - 25) & 0x7F
    elif hi < 64: w = (hi - 26) & 0x7F
    else: w = (hi - 27) & 0x7F
    odd = (s >> 12) & 1 if (s & 0xFFF) else 0
    return w, s & 31, odd

def full_ecc(frame):
    """Reference encoder on a whole 101-word frame (syndrome_check.py ecc())."""
    e = 0; ones = 0
    for idx in range(W):
        d = frame[idx]
        if idx == 0x32: d &= 0xFFFFE000
        for b in range(32):
            if d >> b & 1:
                e ^= pos(idx, b); ones ^= 1
    return e | ((ones ^ (bin(e).count("1") & 1)) << 12)

def full_syndrome(frame):
    """FRAME_ECCE2 view of a whole frame (syndrome_check.py syndrome())."""
    h = (full_ecc(frame) ^ frame[50]) & 0xFFF
    ones = 0
    for idx in range(W): ones ^= bin(frame[idx]).count("1") & 1
    return h | (ones << 12)

# ----------------------------------------------------------------------------
# The 2-D code: RTL decision table, iterated to a fixed point
# ----------------------------------------------------------------------------
def simulate_group(frames, S, veto=False, head=None, max_pass=16):
    """frames: {minor: set(bit index)} = the errors present in ONE parity group
    when the scrubber meets them. head: if given, frames with minor < head are
    not registered in the first detecting pass (the scan had already read them
    when the upset arrived) although they are in the compare-pass parity - the
    partial-view hazard (RTL_AUDIT D2/V5). Returns (final, wrong, vetoed, info):
    final {minor: set}, wrong = minors that received a write setting a correct
    bit wrong, vetoed = minors whose parity write the veto refused."""
    err = {m: set(b) for m, b in frames.items() if b}
    wrong, vetoed = set(), set()
    info = {'passes': 0, 'unstable': False}
    first = True
    while True:
        syn = {m: syndrome(b) for m, b in err.items() if b}
        reg = sorted(m for m, s in syn.items() if s and not (first and head is not None and m < head))
        unseen = first and head is not None and any(s for m, s in syn.items() if m < head)
        first = False
        if not reg:
            if unseen: continue                      # nothing registered this pass; next pass sees all
            break
        info['passes'] += 1
        if info['passes'] > max_pass:
            info['unstable'] = True; break
        changed = False
        by_sg = defaultdict(list)
        for m in reg: by_sg[m % S].append(m)
        for sg, ents in by_sg.items():
            calc = set()                             # golden XOR current parity of the subgroup
            for m, b in err.items():
                if m % S == sg: calc ^= b
            if len(ents) == 1:                       # row 1
                m = ents[0]
                if veto and syndrome(calc) != syn[m]:
                    vetoed.add(m); continue
                if calc - err[m]: wrong.add(m)
                new = err[m] ^ calc
                if new != err[m]: changed = True
                err[m] = new
                continue
            uncorr = False; queue = []
            for m in ents:                           # phase 1, storage (scan) order
                w, b, odd = rtl_decode(syn[m])
                if not odd:                          # row 4
                    uncorr = True; continue
                i = w * 32 + b
                if w < W and i in calc:              # row 2
                    if i not in err[m]: wrong.add(m)
                    err[m] ^= {i}; calc.discard(i); changed = True
                else:                                # row 3
                    queue.append((m, w, b))
            unmatched = []
            while queue:                             # phase 2
                m, w, b = queue.pop(0)
                j = next((k for k, q in enumerate(queue) if q[1] == w and q[2] == b), None)
                if j is None:
                    unmatched.append(m); continue
                m2 = queue.pop(j)[0]
                if w < W:                            # row 5 (w >= 101: a write that changes nothing)
                    i = w * 32 + b
                    for mm in (m, m2):
                        if i not in err[mm]: wrong.add(mm)
                        err[mm] ^= {i}
                    changed = True
            if len(unmatched) == 1 and not uncorr:   # row 6
                m = unmatched[0]
                if veto and syndrome(calc) != syn[m]:
                    vetoed.add(m)
                else:
                    if calc - err[m]: wrong.add(m)
                    new = err[m] ^ calc
                    if new != err[m]: changed = True
                    err[m] = new
        if not changed and not unseen: break
    return err, wrong, vetoed, info

def classify_2d(frames, S, G, veto=False, head=None):
    """Run every parity group of one co-presence set. Returns {minor: (class,
    transient, left, new)} for the ORIGINAL upset frames."""
    out = {}
    groups = defaultdict(dict)
    for m, b in frames.items(): groups[m // G][m] = b
    for g, fr in groups.items():
        final, wrong, vetoed, info = simulate_group(fr, S, veto, head)
        for m, b in fr.items():
            f = final.get(m, set())
            left, new = len(b & f), len(f - b)
            if m in wrong: out[m] = ('M', not f, left, new)
            elif not f: out[m] = ('C', False, 0, 0)
            elif syndrome(f) == 0: out[m] = ('N', False, left, new)
            else: out[m] = ('U', False, left, new)
    return out

# ----------------------------------------------------------------------------
# Baselines (per frame, no cross-frame information)
# ----------------------------------------------------------------------------
def adjacent_pair(bits):
    a, b = sorted(bits)
    return b - a == 1                                # consecutive bit-of-frame indices

def classify_baseline(kind, bits):
    """none      no scrubbing
    ecc       FRAME_ECCE2-driven single-bit repair, no CRC: the thesis's
              'Frame-ECC only' row made detection-aware. Odd multiplicity >= 3
              looks like a single-bit error; if the syndrome names a bit of the
              frame, that bit is flipped (mis-correction).
    sem_rep   PG036 'Repair': the same repair, plus the readback CRC as detector,
              so a zero-syndrome frame is detected (uncorrectable).
    sem_enh   PG036 'Enhanced Repair': 'single-bit errors or double-bit adjacent
              errors' per frame, ECC + per-frame CRC. Assumption: the frame CRC
              rejects a wrong candidate, so everything else is uncorrectable-
              detected and nothing is mis-corrected.
    Returns (class, left, new)."""
    n = len(bits)
    if kind == 'none': return ('U', n, 0)
    if kind == 'sem_enh':
        if n == 1 or (n == 2 and adjacent_pair(bits)): return ('C', 0, 0)
        return ('U', n, 0)
    s = syndrome(bits)
    if n == 1: return ('C', 0, 0)
    if s == 0: return ('N' if kind == 'ecc' else 'U', n, 0)
    if (s & 0x1000) and (s & 0xFFF) and s in SINGLE:
        i = SINGLE[s]
        return ('U', n - 1, 0) if i in bits else ('M', n, 1)
    return ('U', n, 0)

def legacy_both(colwin, S):
    """coverage.py 'both' rule, verbatim: (corrected, uncorrected) frame counts."""
    sub = defaultdict(list)
    for m, b in colwin.items(): sub[m % S].append(sorted(b))
    cor = unc = 0
    for m, b in colwin.items():
        peers = sub[m % S]
        if len(b) == 1 or sum(len(p) >= 2 for p in peers) <= 1: cor += 1
        elif len(peers) == 2 and all(len(p) == 1 for p in peers) and peers[0][0] == peers[1][0]: cor += 1
        else: unc += 1
    return cor, unc

def legacy_ecc(colwin):
    """coverage.py 'ecc' rule: 1 bit corrected, odd mis-corrected, even uncorrected."""
    c = Counter()
    for b in colwin.values():
        c['C' if len(b) == 1 else 'M' if len(b) % 2 else 'U'] += 1
    return c

# ----------------------------------------------------------------------------
# Data
# ----------------------------------------------------------------------------
def load(path):
    """-> dict with 'caps': {time_tag: {(half,row,col): {minor: {bit: masked}}}}
    for CLB-type records, plus counts and the sorted capture times of the file."""
    caps = defaultdict(lambda: defaultdict(lambda: defaultdict(dict)))
    n = Counter(); times = set(); dup = 0
    with open(path, newline='') as f:
        hdr = f.readline().startswith('time_tag'); f.seek(0)
        for x in (csv.DictReader(f) if hdr else csv.DictReader(f, fieldnames=COLS)):
            n['records'] += 1; n[x['block_type']] += 1
            times.add(float(x['time_tag']))
            if x['block_type'] != 'CLB': continue
            masked = x['masked_bit'] != '0'
            n['masked' if masked else 'static'] += 1
            fr = caps[x['time_tag']][(x['top_bot'], int(x['row_address']), int(x['column_address']))][int(x['minor_address'])]
            i = int(x['word_of_frame']) * 32 + int(x['bit_word'])
            if i in fr: dup += 1
            fr[i] = masked
    n['duplicates'] = dup
    t = sorted(times)
    dts = [b - a for a, b in zip(t, t[1:])]
    med = statistics.median(dts)
    interval = {}
    for k, tt in enumerate(t):                       # window that fed each capture
        d = dts[k - 1] if k else med
        interval[tt] = d if d <= 5 * med else med    # gaps (beam off / missing files) -> median
    return {'caps': caps, 'n': n, 'times': t, 'median_dt': med, 'interval': interval}

def colwins(data, static):
    """yield (time_tag, gkey, {minor: set(bits)}) per column-window."""
    for tt, cols in data['caps'].items():
        for gk, fr in cols.items():
            cw = {}
            for m, bits in fr.items():
                s = {i for i, masked in bits.items() if not (static and masked)}
                if s: cw[m] = s
            if cw: yield tt, gk, cw

def clusters(cw, db):
    """Connected components of one column-window under |d minor| <= 1,
    |d bit| <= db. -> list of {minor: set(bits)}."""
    pts = {(m, i) for m, bits in cw.items() for i in bits}
    out = []
    while pts:
        st = [pts.pop()]; comp = defaultdict(set)
        while st:
            m, i = st.pop(); comp[m].add(i)
            for dm in (-1, 0, 1):
                for d in range(-db, db + 1):
                    q = (m + dm, i + d)
                    if q in pts: pts.discard(q); st.append(q)
        out.append(dict(comp))
    out.sort(key=lambda c: (min(c), min(min(v) for v in c.values())))
    return out

# ----------------------------------------------------------------------------
# Evaluation
# ----------------------------------------------------------------------------
BASELINES = ('none', 'ecc', 'sem_rep', 'sem_enh')

def cfg_name(cfg):
    return cfg if isinstance(cfg, str) else '2d_S%dG%d%s' % (cfg[1], cfg[2], '_veto' if cfg[3] else '')

def eval_set(fr, cfg):
    """One co-presence set (one column, one window) under one configuration.
    -> list of (class, nbits, left, new, transient), one per upset frame."""
    if isinstance(cfg, str):
        return [(c, len(b), l, n, False) for b in fr.values() for c, l, n in (classify_baseline(cfg, b),)]
    r = classify_2d(fr, cfg[1], cfg[2], cfg[3])
    return [(r[m][0], len(b), r[m][2], r[m][3], r[m][1]) for m, b in fr.items()]

class Tally:
    def __init__(self):
        self.frame, self.mbframe, self.event = Counter(), Counter(), Counter()
        self.bits = Counter(); self.transient = 0
    def add(self, res):
        worst = 'C'
        for cls, n, left, new, tr in res:
            self.frame[cls] += 1
            if n >= 2: self.mbframe[cls] += 1
            self.bits['total'] += n; self.bits['left'] += left; self.bits['new'] += new
            self.transient += tr
            if WORST[cls] > WORST[worst]: worst = cls
        self.event[worst] += 1
    def as_dict(self):
        d = {u: {c: getattr(self, u)[c] for c in CLASSES} for u in ('frame', 'mbframe', 'event')}
        d['bit'] = dict(total=self.bits['total'], left=self.bits['left'], new=self.bits['new'])
        d['transient_M'] = self.transient
        return d

def syndrome_kind(bits):
    s = syndrome(bits)
    if s == 0: return 'zero'
    if not (s & 0x1000) or not (s & 0xFFF): return 'even'
    if len(bits) == 1: return 'single'
    return 'odd_alias_in_frame' if rtl_decode(s)[0] < W else 'odd_alias_out_of_range'

def diagnostics(sets, Ss):
    """Structure counts over a list of co-presence sets."""
    d = {'multiplicity': Counter(), 'syndrome_kind_mb': Counter(), 'zero_syndrome_by_mult': Counter(),
         'checkbit_frames': 0, 'two_bit': Counter(), 'frames_per_set': Counter()}
    for S in Ss:
        d['S%d' % S] = Counter()
    for fr in sets:
        d['frames_per_set'][min(len(fr), 6)] += 1
        for b in fr.values():
            n = len(b); d['multiplicity'][min(n, 6)] += 1
            if any(i >> 5 == 50 and (i & 31) < 13 for i in b): d['checkbit_frames'] += 1
            if n >= 2:
                k = syndrome_kind(b); d['syndrome_kind_mb'][k] += 1
                if k == 'zero': d['zero_syndrome_by_mult'][n] += 1
            if n == 2:
                a, c = sorted(b)
                d['two_bit']['adjacent' if c - a == 1 else 'within_8' if c - a <= 8 else 'far'] += 1
        for S in Ss:
            c = d['S%d' % S]
            sub = defaultdict(list)
            for m, b in fr.items(): sub[m % S].append(b)
            hit = set()
            for peers in sub.values():
                if len(peers) < 2: continue
                hit.add('sets_with_2+_frames_in_a_subgroup')            # partial-view exposure
                syns = [syndrome(b) for b in peers]
                if any(s == 0 for s in syns) and any(syns): hit.add('sets_invisible_with_visible')
                if sum(len(b) >= 2 for b in peers) >= 2: hit.add('sets_2+_multibit_in_a_subgroup')
                nz = Counter(s for s in syns if s)
                for s, k in nz.items():
                    if k >= 2:
                        same = [b for b in peers if syndrome(b) == s]
                        ok = all(len(b) == 1 for b in same)
                        hit.add('sets_equal_syndromes_same_single_bit' if ok else 'sets_equal_syndromes_other')
            for h in hit: c[h] += 1
    return {k: (dict(sorted(v.items(), key=lambda kv: str(kv[0]))) if isinstance(v, Counter) else v) for k, v in d.items()}

def straddle(sets, S, G, veto, nscan):
    """Scan-head straddle on single-ion events: for every head position that
    splits the event's frames, re-run with the earlier frames unregistered in
    the first pass. Returns (exposed events, head positions that produce a wrong
    write, of which the event ends dirty, expected number of mis-correcting
    events = positions / nscan)."""
    exposed = pos_bad = pos_dirty = 0
    for fr in sets:
        if len(fr) < 2: continue
        ms = sorted(fr)
        sub = Counter((m // G, m % S) for m in ms)
        if max(sub.values()) < 2: continue
        exposed += 1
        for h in range(ms[0] + 1, ms[-1] + 1):
            for g in set(m // G for m in ms):
                part = {m: b for m, b in fr.items() if m // G == g}
                final, wrong, vetoed, info = simulate_group(part, S, veto, head=h)
                if wrong:
                    pos_bad += 1
                    if any(final.values()): pos_dirty += 1
    return dict(exposed=exposed, positions_wrong_write=pos_bad, positions_end_dirty=pos_dirty,
                expected_events=pos_bad / nscan)

def analyse(data, static, Ss, Gs, db, mc, nscan, log):
    cws = sorted(colwins(data, static), key=lambda x: (float(x[0]), x[1]))
    maxminor = max(m for _, _, cw in cws for m in cw)
    cfgs = list(BASELINES)
    alias = {}
    for S in Ss:
        for G in Gs:
            for veto in (False, True):
                c = ('2d', S, G, veto)
                if G > maxminor and any(g > maxminor and g < G for g in Gs):
                    alias[cfg_name(c)] = cfg_name(('2d', S, min(g for g in Gs if g > maxminor), veto))
                else: cfgs.append(c)
    cl = [(tt, gk, clusters(cw, db)) for tt, gk, cw in cws]
    out = {'n_colwin': len(cws), 'max_minor': maxminor, 'alias': alias, 'window': {}, 'legacy': {}}
    # --- legacy rule (coverage.py), frame unit, capture window
    for S in Ss:
        cor = unc = 0
        for _, _, cw in cws:
            a, b = legacy_both(cw, S); cor += a; unc += b
        out['legacy']['both_S%d' % S] = dict(corrected=cor, uncorrected=unc)
    e = Counter()
    for _, _, cw in cws: e.update(legacy_ecc(cw))
    out['legacy']['ecc'] = dict(e)
    # --- particle and capture windows
    part_sets = [c for _, _, cs in cl for c in cs]
    cap_sets = [cw for _, _, cw in cws]
    cache = {}                                       # id(cluster) -> {cfg: result}
    for wname, sets in (('particle', part_sets), ('capture', cap_sets)):
        log('   window %-8s %6d events' % (wname, len(sets)))
        tl = {cfg_name(c): Tally() for c in cfgs}
        for fr in sets:
            rr = {}
            for c in cfgs:
                rr[c] = eval_set(fr, c); tl[cfg_name(c)].add(rr[c])
            if wname == 'particle': cache[id(fr)] = rr
        w = {'n_events': len(sets), 'configs': {k: t.as_dict() for k, t in tl.items()},
             'diagnostics': diagnostics(sets, Ss)}
        if wname == 'particle':
            G0 = min(g for g in Gs if g > maxminor) if any(g > maxminor for g in Gs) else max(Gs)
            w['straddle'] = {'S%d%s' % (S, '_veto' if v else ''): straddle(sets, S, G0, v, nscan)
                             for S in Ss for v in (False, True)}
            w['straddle_G'] = G0
        out['window'][wname] = w
    # --- intermediate windows by Monte Carlo
    for T in mc['T']:
        acc = defaultdict(lambda: defaultdict(Counter)); nev = []
        spread = defaultdict(list)
        for rep in range(mc['reps']):
            rng = random.Random(1000 * rep + int(T * 1000))
            tl = {cfg_name(c): Tally() for c in cfgs}; n = 0
            for tt, gk, cs in cl:
                if len(cs) == 1:
                    n += 1
                    for c in cfgs: tl[cfg_name(c)].add(cache[id(cs[0])][c])
                    continue
                nb = max(1, int(math.ceil(data['interval'][float(tt)] / T)))
                bins = defaultdict(list)
                for c_ in cs: bins[rng.randrange(nb)].append(c_)
                for members in bins.values():
                    n += 1
                    if len(members) == 1:
                        for c in cfgs: tl[cfg_name(c)].add(cache[id(members[0])][c])
                        continue
                    fr = defaultdict(set)
                    for c_ in members:
                        for m, b in c_.items(): fr[m] |= b
                    for c in cfgs: tl[cfg_name(c)].add(eval_set(dict(fr), c))
            nev.append(n)
            for k, t in tl.items():
                for u in ('frame', 'mbframe', 'event'):
                    acc[k][u].update(getattr(t, u))
                spread[k].append(sum(v for c_, v in t.event.items() if c_ != 'C'))
        out['window']['T=%g' % T] = {
            'reps': mc['reps'], 'n_events_mean': sum(nev) / len(nev),
            'configs': {k: dict({u: {c_: acc[k][u][c_] / mc['reps'] for c_ in CLASSES} for u in ('frame', 'mbframe', 'event')},
                                not_corrected_events_min_max=[min(spread[k]), max(spread[k])]) for k in acc}}
        log('   window T=%-6g %8.1f events (mean of %d seeded replicates)' % (T, sum(nev) / len(nev), mc['reps']))
    out['n_clusters'] = len(part_sets)
    return out

# ----------------------------------------------------------------------------
# Exact binomial interval (Clopper-Pearson), stdlib
# ----------------------------------------------------------------------------
def _binom_cdf(k, n, p):
    """P[X <= k], X ~ Bin(n, p)."""
    if k < 0: return 0.0
    if k >= n: return 1.0
    if p <= 0: return 1.0
    if p >= 1: return 0.0
    lp, lq = math.log(p), math.log1p(-p)
    lg = math.lgamma
    tot = 0.0
    for i in range(k + 1):
        tot += math.exp(lg(n + 1) - lg(i + 1) - lg(n - i + 1) + i * lp + (n - i) * lq)
    return min(tot, 1.0)

def clopper_pearson(k, n, conf=0.95):
    """Two-sided exact interval for k successes in n."""
    if n == 0: return (0.0, 1.0)
    a = (1 - conf) / 2
    def solve(f, target):                            # root of a decreasing f
        lo, hi = 0.0, 1.0
        for _ in range(60):
            mid = (lo + hi) / 2
            if f(mid) > target: lo = mid
            else: hi = mid
        return (lo + hi) / 2
    if 2 * k > n:                                    # sum the short tail
        lo, hi = clopper_pearson(n - k, n, conf)
        return (1 - hi, 1 - lo)
    lower = 0.0 if k == 0 else _bisect_up(lambda p: 1 - _binom_cdf(k - 1, n, p), a)
    upper = 1.0 if k == n else solve(lambda p: _binom_cdf(k, n, p), a)
    return (lower, upper)

def _bisect_up(f, target):
    """root of an increasing f"""
    lo, hi = 0.0, 1.0
    for _ in range(60):
        mid = (lo + hi) / 2
        if f(mid) < target: lo = mid
        else: hi = mid
    return (lo + hi) / 2

def pct(k, n, d=2):
    return '-' if not n else '%.*f' % (d, 100.0 * k / n)

# ----------------------------------------------------------------------------
# Reporting
# ----------------------------------------------------------------------------
def table(res, wname, cfgs, md):
    """One table; 2-D configurations whose every number equals an earlier row
    are folded into a note under the table."""
    w = res['window'][wname]
    rows = []; seen = {}; same = defaultdict(list)
    head = ['config', 'frames C', 'U', 'N', 'M', 'C %', 'mb-frames C / all', 'events C', 'U', 'N', 'M', 'C %', 'bits left', 'bits new']
    fmt = (lambda v: '%d' % v) if wname in ('particle', 'capture') else (lambda v: '%.1f' % v)
    for k in cfgs:
        c = w['configs'].get(res['alias'].get(k, k))
        if c is None: continue
        f, mb, ev = c['frame'], c['mbframe'], c['event']
        nf, nmb, nev = sum(f.values()), sum(mb.values()), sum(ev.values())
        bit = c.get('bit', {})
        cells = [fmt(f[x]) for x in CLASSES] + [pct(f['C'], nf, 3), '%s / %s' % (fmt(mb['C']), fmt(nmb))] \
            + [fmt(ev[x]) for x in CLASSES] + [pct(ev['C'], nev, 3), str(bit.get('left', '')), str(bit.get('new', ''))]
        sig = tuple(cells)
        if k.startswith('2d') and sig in seen:
            same[seen[sig]].append(k); continue
        if k.startswith('2d'): seen[sig] = k
        rows.append([k] + cells)
    note = '; '.join('%s = %s' % (k, ', '.join(v)) for k, v in same.items())
    if md:
        s = ['| ' + ' | '.join(head) + ' |', '|' + '|'.join(['---'] + ['---:'] * (len(head) - 1)) + '|']
        s += ['| ' + ' | '.join(r) + ' |' for r in rows]
        if note: s += ['', 'Rows with identical numbers: ' + note + '.']
        return '\n'.join(s)
    wd = [max(len(str(x)) for x in col) for col in zip(head, *rows)]
    t = '\n'.join('  '.join(str(x).rjust(wd[i]) if i else str(x).ljust(wd[0]) for i, x in enumerate(r)) for r in [head] + rows)
    return t + ('\n  identical rows folded: ' + note if note else '')

def show_cfgs(Ss, Gs):
    out = list(BASELINES)
    for S in Ss:
        for G in Gs:
            out += ['2d_S%dG%d' % (S, G), '2d_S%dG%d_veto' % (S, G)]
    return out

def legacy_report(datadir, Ss, log):
    """The coverage.py headline, recomputed (all CLB records, capture window, frame unit)."""
    expect = {('CERN 2018', 2): (32691, 66), ('CERN 2018', 4): (32691, 0), ('GSI 2019', 2): (7101, 0), ('GSI 2019', 4): (7101, 0)}
    ok = True
    for tag, rel in DATASETS:
        d = load(os.path.join(datadir, rel))
        cws = [cw for _, _, cw in colwins(d, False)]
        for S in Ss:
            cor = unc = 0
            for cw in cws:
                a, b = legacy_both(cw, S); cor += a; unc += b
            e = expect.get((tag, S)); verdict = ''
            if e:
                good = (cor + unc, unc) == e; ok &= good
                verdict = '  == thesis %d/%d' % (e[1], e[0]) if good else '  != thesis (%d uncorrected of %d)' % (e[1], e[0])
            log('%-9s S=%d  legacy rule: %d frames, %d uncorrected, coverage %.2f %%%s'
                % (tag, S, cor + unc, unc, 100.0 * cor / (cor + unc), verdict))
    log('legacy headline reproduced exactly: %s' % ('YES' if ok else 'NO'))
    return ok

# ----------------------------------------------------------------------------
# Self-test: small synthetic cases with known answers
# ----------------------------------------------------------------------------
def B(*wb):
    return {w * 32 + b for w, b in wb}

def selftest(bitfile=None):
    n = [0]
    def check(cond, what):
        n[0] += 1
        print('  %s %s' % ('ok  ' if cond else 'FAIL', what))
        if not cond: raise SystemExit('selftest failed: ' + what)
    def cls(fr, S, G=64, veto=False, head=None):
        r = classify_2d(fr, S, G, veto, head)
        return {m: r[m][0] + ('t' if r[m][1] else '') for m in sorted(r)}
    print('ECC')
    check(len(set(SYN)) == NBITS and 0 not in SYN, 'all 3232 single-bit syndromes distinct and non-zero')
    check(SYN[92 * 32 + 27] == 0x1EFB and SYN[50 * 32 + 2] == 0x1004 and SYN[50 * 32 + 1] == 0x1002,
          'silicon syndromes (ILA 2026-11-23): w92 b27 -> 0x1EFB, w50 b2 -> 0x1004, w50 b1 -> 0x1002')
    check(SYN[24 * 32 + 19] & 0xFFF == 0x653, 'thesis L1558: w24 b19 -> low twelve bits 0x653')
    rng = random.Random(1)
    ref = [rng.getrandbits(32) for _ in range(W)]
    ref[50] = (ref[50] & 0xFFFFE000) | full_ecc(ref)
    check(full_syndrome(ref) == 0, 'reference encoder: a frame with its own ECC has syndrome 0')
    good = True
    for trial in range(300):
        flips = set(rng.sample(range(NBITS), rng.randint(1, 6)))
        f = list(ref)
        for i in flips: f[i >> 5] ^= 1 << (i & 31)
        good &= full_syndrome(f) == syndrome(flips)
    check(good, 'linear form == full-frame reference encoder on 300 random 1..6-bit patterns (incl. check bits)')
    dec = sum(1 for i in range(NBITS) if not (i >> 5 == 50 and (i & 31) < 13)
              and rtl_decode(SYN[i]) == (i >> 5, i & 31, 1))
    check(dec == 3219, 'RTL decode locates all 3219 data bits (and no check bit)')
    check(rtl_decode(0x1400)[:2] == (6, 0) and rtl_decode(0x1800)[:2] == (37, 0) and rtl_decode(0x1004)[0] == 103,
          'RTL decode of check-bit syndromes: bit 10 -> w6 b0, bit 11 -> w37 b0, bit 2 -> word 103 (RTL_AUDIT 5)')
    if bitfile and os.path.exists(bitfile):
        import struct
        d = open(bitfile, 'rb').read(); i = d.find(b'\xaa\x99\x55\x66'); nw = (len(d) - i) // 4
        w = struct.unpack('>%dI' % nw, d[i:i + 4 * nw]); k = 1; frames = []
        while k < nw:
            h = w[k]; t = h >> 29
            if t == 1: k += 1 + (h & 0x7FF)
            elif t == 2:
                wc = h & 0x7FFFFFF; data = w[k + 1:k + 1 + wc]
                frames = [data[j * W:(j + 1) * W] for j in range(len(data) // W)]; break
            else: k += 1
        nz = [f for f in frames if any(f)]
        okc = sum(1 for f in nz if full_ecc(f) == (f[50] & 0x1FFF))
        check(nz and okc == len(nz), 'encoder vs %s: ECC == word 50 [12:0] in %d of %d non-zero frames'
              % (os.path.basename(bitfile), okc, len(nz)))
    else:
        print('  skip real-bitstream check (no file %s)' % bitfile)

    print('zero-syndrome frames')
    nib = B((10, 12), (10, 13), (10, 14), (10, 15))
    check(syndrome(nib) == 0 and syndrome(B((10, 2), (10, 3), (10, 4), (10, 5))) == 0
          and syndrome(B((10, 1), (10, 2), (10, 3), (10, 4))) != 0,
          'run of 4 adjacent bits: syndrome 0 when it starts on an even bit (0xF000 of FINDINGS 14.1), not on an odd one')
    check(cls({5: nib}, 2) == {5: 'N'} and cls({5: nib}, 4, veto=True) == {5: 'N'}, 'alone: UNDETECTED at any S, veto or not')
    check(classify_baseline('ecc', nib)[0] == 'N' and classify_baseline('sem_enh', nib)[0] == 'U',
          'baselines: undetected by ECC alone, detected-uncorrectable with a CRC')
    one = B((70, 5))
    check(cls({5: nib, 8: one}, 2) == {5: 'N', 8: 'C'}, 'with a single-bit frame in the OTHER subgroup: N + C')
    r = classify_2d({5: nib, 9: one}, 2, 64)
    check(r[9][0] == 'M' and r[9][3] == 4 and r[5][0] == 'N',
          'with a single-bit frame in the SAME subgroup: row 1 copies the invisible 4 bits into it (M, 4 new wrong bits)')
    check(cls({5: nib, 9: one}, 2, veto=True) == {5: 'N', 9: 'M'}, 'the veto cannot see it (syndrome of the import is 0)')

    print('pairs')
    a = B((30, 7))
    check(cls({2: a, 4: set(a)}, 2) == {2: 'C', 4: 'C'}, 'same-position pair in one subgroup: parity cancels, pair rule (row 5) repairs both')
    check(cls({2: a, 4: set(a)}, 2, head=3) == {2: 'C', 4: 'C'}, 'the same with the scan head between them: still clean, nothing wrong written')
    check(cls({6: a, 7: set(a)}, 2) == {6: 'C', 7: 'C'}, 'adjacent-frame pair at minors (2k, 2k+1), S=2: one per subgroup, both by row 1')
    check(cls({6: a, 7: set(a)}, 1) == {6: 'C', 7: 'C'}, 'the same at S=1 (one subgroup): pair rule')
    b = B((30, 6))
    check(cls({6: a, 7: b}, 1) == {6: 'C', 7: 'C'}, '(2k, 2k+1) with d bit = -1 at S=1, full view: two ECC-located repairs')
    check(cls({6: a, 7: b}, 1, head=7) == {6: 'C', 7: 'Mt'},
          'S=1, scan head between the two: frame 2k+1 gets frame 2k\'s bit (wrong write), repaired next pass (Mt)')
    check(cls({6: a, 7: b}, 1, veto=True, head=7) == {6: 'C', 7: 'C'}, 'the veto refuses that write; both corrected one pass later')
    check(cls({6: a, 7: b}, 2, head=7) == {6: 'C', 7: 'C'}, 'at S=2 the head position does not matter for a (2k, 2k+1) pair')
    check(classify_baseline('sem_enh', B((30, 7), (30, 8)))[0] == 'C' and classify_baseline('ecc', B((30, 7), (30, 8)))[0] == 'U'
          and classify_baseline('sem_enh', B((30, 7), (30, 9)))[0] == 'U',
          'adjacent double in one frame: enhanced repair corrects it, ECC-only detects it; a non-adjacent double is uncorrectable for both')

    print('capacity')
    d1, d2 = B((40, 3), (40, 4)), B((60, 9), (60, 10))
    check(cls({4: d1}, 2) == {4: 'C'}, 'one even-multiplicity frame: row 1')
    check(cls({4: d1, 8: d2}, 2) == {4: 'U', 8: 'U'}, 'two even frames in one subgroup (case E): both stay, detected')
    check(cls({4: d1, 8: d2}, 2, veto=True) == {4: 'U', 8: 'U'}, 'same with the veto')
    check(cls({4: d1, 7: d2}, 2) == {4: 'C', 7: 'C'}, 'two even frames, different subgroups (case F)')
    check(cls({4: d1, 8: d2}, 4) == {4: 'U', 8: 'U'} and cls({4: d1, 6: d2}, 4) == {4: 'C', 6: 'C'}, 'S=4: 4 and 8 still share a subgroup, 4 and 6 do not')
    check(cls({4: d1, 8: one}, 2) == {4: 'C', 8: 'C'}, 'even + single in one subgroup (case E\'): ECC first, parity one pass later')
    check(cls({30: d1, 34: d2}, 2, G=32) == {30: 'C', 34: 'C'}, 'G=32 splits the column at minor 32: the two frames are in different groups')
    t3 = B((20, 1), (20, 2), (20, 3))
    check(cls({4: t3}, 2) == {4: 'C'} and classify_baseline('sem_enh', t3)[0] == 'U', '3-bit frame alone: parity write; uncorrectable for enhanced repair')
    check(cls({4: t3, 8: one}, 2) == {4: 'C', 8: 'C'} and cls({4: one, 8: t3}, 2) == {4: 'C', 8: 'C'},
          '3-bit + single in one subgroup, either order: single by row 2, the 3-bit frame by row 6')
    e3 = classify_baseline('ecc', t3)
    check(e3[0] in ('M', 'U'), 'ECC-only on a 3-bit frame: %s' % ('mis-corrects (syndrome names another bit)' if e3[0] == 'M' else 'declines'))

    print('captured on silicon: CERN_0 pattern (column 19, 2026-11-23 ILA)')
    c0 = {8: B((50, 2)), 9: B((50, 1)), 26: B((92, 27)), 27: B((92, 27))}
    check(cls(c0, 2) == {8: 'C', 9: 'C', 26: 'C', 27: 'C'}, 'full view: all four corrected')
    r = classify_2d(c0, 2, 64, head=10)
    final = simulate_group(c0, 2, head=10)[0]
    check({m: r[m][0] for m in r} == {8: 'U', 9: 'U', 26: 'M', 27: 'M'}
          and [syndrome(final[m]) for m in (8, 9, 26, 27)] == [0x1004, 0x1002, 0x1004, 0x1002],
          'frames 8/9 unseen in the first pass: 26/27 mis-corrected, then syndromes 0x1004 0x1002 0x1004 0x1002 for ever (as captured)')
    check(cls(c0, 2, veto=True, head=10) == {8: 'C', 9: 'C', 26: 'C', 27: 'C'}, 'with the veto: both writes refused, all four corrected on the next pass')
    check(cls(c0, 4, head=10) == {8: 'C', 9: 'C', 26: 'C', 27: 'C'}, 'S=4: four different subgroups, no hazard')
    k10 = B((50, 10))
    check(cls({4: k10, 8: set(k10)}, 2) == {4: 'M', 8: 'M'} and cls({4: k10, 8: set(k10)}, 2, veto=True) == {4: 'M', 8: 'M'},
          'two frames with check-bit-10 errors in one subgroup: pair rule flips word 6 bit 0 in both (D3); not a parity write, so the veto does not apply')

    print('legacy rule and statistics')
    check(legacy_both({4: d1, 8: d2, 5: one}, 2) == (1, 2) and legacy_both({4: d1, 8: one}, 2) == (2, 0), 'coverage.py rule on two synthetic columns')
    lo, hi = clopper_pearson(147, 150)
    check(abs(lo - 0.9427) < 5e-4 and abs(hi - 0.9959) < 5e-4, 'Clopper-Pearson 147/150 = [94.3, 99.6] %')
    lo, hi = clopper_pearson(0, 303)
    check(lo == 0 and abs(hi - 0.0121) < 5e-4, 'Clopper-Pearson 0/303 = [0, 1.2] %')
    print('selftest: %d checks passed' % n[0])

# ----------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0], formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--data', default=DEFAULT_DATA, help='directory holding CERN2018/ and GSI2019/ (default %(default)s, or $BEAM_DATA)')
    ap.add_argument('--S', type=int, nargs='+', default=[1, 2, 4, 8])
    ap.add_argument('--G', type=int, nargs='+', default=[32, 64, 128])
    ap.add_argument('--cluster-db', type=int, default=3, help='bit radius of the particle-cluster definition (default 3; 1 = RESEARCH_AUDIT)')
    ap.add_argument('--mc-reps', type=int, default=20)
    ap.add_argument('--mc-T', type=float, nargs='*', default=[0.006, 2.1], help='pass times for the window study, seconds')
    ap.add_argument('--nscan', type=int, default=3251, help='frames per scan pass on the target part (xc7z010: 3251)')
    ap.add_argument('--selftest', action='store_true')
    ap.add_argument('--legacy', action='store_true', help='only reproduce the coverage.py headline')
    ap.add_argument('--bit', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'bitstream', 'night_prod.bit'),
                    help='bitstream for the encoder check of --selftest')
    ap.add_argument('--out', help='directory for results.json and tables.md')
    a = ap.parse_args()
    log = lambda s: print(s, flush=True)
    if a.selftest:
        return selftest(a.bit)
    log('== step 1: the old headline (coverage.py rule, all CLB records, capture window, frame unit)')
    ok = legacy_report(a.data, [s for s in a.S if s in (2, 4, 8)] or a.S, log)
    if a.legacy: return 0 if ok else 1
    results = {'params': dict(S=a.S, G=a.G, cluster_db=a.cluster_db, mc_reps=a.mc_reps, mc_T=a.mc_T, nscan=a.nscan),
               'legacy_reproduced': ok, 'datasets': {}}
    md = []
    for tag, rel in DATASETS:
        d = load(os.path.join(a.data, rel))
        n = d['n']
        log('\n== %s: %d records (%d CLB-type, %d BRAM-type); CLB: %d static, %d masked; %d captures, median interval %.1f s; duplicates %d'
            % (tag, n['records'], n['CLB'], n['BRAM'], n['static'], n['masked'], len(d['times']), d['median_dt'], n['duplicates']))
        results['datasets'][tag] = {'counts': dict(n), 'captures': len(d['times']), 'median_dt': d['median_dt']}
        for bitset in ('all', 'static'):
            log(' - %s bits' % bitset)
            r = analyse(d, bitset == 'static', a.S, a.G, a.cluster_db, dict(T=a.mc_T, reps=a.mc_reps), a.nscan, log)
            results['datasets'][tag][bitset] = r
            for wname in r['window']:
                title = '%s | %s bits | window = %s | %s events' % (tag, bitset, wname, (
                    '%d' % r['window'][wname]['n_events']) if 'n_events' in r['window'][wname] else '%.1f' % r['window'][wname]['n_events_mean'])
                log('\n' + title); log(table(r, wname, show_cfgs(a.S, a.G), False))
                md += ['### ' + title, '', table(r, wname, show_cfgs(a.S, a.G), True), '']
            p = r['window']['particle']
            log('\n straddle (single-ion events, head between their frames; nscan=%d, G=%d):' % (a.nscan, p['straddle_G']))
            for k, v in p['straddle'].items(): log('   %-10s %s' % (k, v))
            for wname in ('particle', 'capture'):
                log(' diagnostics %s: %s' % (wname, json.dumps(r['window'][wname]['diagnostics'])))
    if a.out:
        os.makedirs(a.out, exist_ok=True)
        with open(os.path.join(a.out, 'results.json'), 'w') as f: json.dump(results, f, indent=1, sort_keys=True)
        with open(os.path.join(a.out, 'tables.md'), 'w') as f:
            f.write('<!-- generated by coverage_v2.py --out; do not edit -->\n\n' + '\n'.join(md))
        log('\nwrote %s/results.json and tables.md' % a.out)
    return 0

if __name__ == '__main__':
    sys.exit(main())
