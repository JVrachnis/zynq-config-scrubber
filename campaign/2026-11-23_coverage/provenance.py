#!/usr/bin/env python3
"""provenance.py - where the beam data come from, and the frame-pairing statistic.

  python3 provenance.py [--data DIR] [--raw DIR] [--out DIR]

  --data  directory with CERN2018/ and GSI2019/ *_UPSETS.csv   (~/Unipi/fpgaCern/temp)
  --raw   directory with CERN2018/designfiles, GSI2019/designfiles (frame-address
          lists, .msd.bin masks)                    (~/Unipi/fpgaCern/radiation_test_files)
Optional inputs, used when present: prjxray-db zynq7 ($XRAYDB or
/tmp/offline_1123/prjxray-db/zynq7), the xc7z010 column map of this repo, and
the s4g64 readback mask /tmp/offline_1123/s4/design.msk (scratch of ANALYSIS.md).
Stdlib only, read-only, deterministic.
"""
import argparse, glob, json, math, os, re, sys
from collections import Counter, defaultdict
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '2026-09-01_validation'))
import coverage_v2 as cv

# Public PL bitstream lengths in bits: u-boot include/zynqpl.h (XILINX_XC7Zxxx_SIZE),
# https://raw.githubusercontent.com/u-boot/u-boot/master/include/zynqpl.h
BITSTREAM_BITS = {'XC7Z007S/XC7Z010': 16669920, 'XC7Z012S/XC7Z015': 28085344, 'XC7Z014S/XC7Z020': 32364512,
                  'XC7Z030': 47839328, 'XC7Z035/XC7Z045': 106571232, 'XC7Z100': 139330784}
OVERHEAD_WORDS = 482      # bitstream words that are not frame data; fixed by the xc7z010 identity below

def frames_of(bits):
    return (bits // 32 - OVERHEAD_WORDS) / 101.0

def far_list(path):
    cols = {}; n = 0; bt = Counter(); dummy = 0
    for l in open(path):
        l = l.strip(); n += 1
        if not re.fullmatch(r'[0-9a-fA-F]{8}', l): dummy += 1; continue
        far = int(l, 16); b = (far >> 23) & 7
        key = (b, 'Top' if not (far >> 22) & 1 else 'Bottom', (far >> 17) & 31, (far >> 7) & 1023)
        cols[key] = max(cols.get(key, 0), (far & 127) + 1); bt[b] += 1
    return n, dummy, bt, cols

def log10_binom_two_sided(k, n, p0):
    """log10 of the exact two-sided binomial p-value (twice the smaller tail)."""
    lg = math.lgamma
    def logpmf(i): return lg(n + 1) - lg(i + 1) - lg(n - i + 1) + i * math.log(p0) + (n - i) * math.log1p(-p0)
    def logsum(r):
        v = [logpmf(i) for i in r]
        if not v: return -math.inf
        m = max(v); return m + math.log(sum(math.exp(x - m) for x in v))
    lo, hi = logsum(range(0, k + 1)), logsum(range(k, n + 1))
    return min(0.0, (min(lo, hi) + math.log(2)) / math.log(10))

def pairing(data, static, coltype, db=3):
    """Adjacent-frame structure. Pair level: bits (m, i), (m+1, j), |j-i| <= db.
    Event level: clusters (|dm| <= 1, |db| <= db) by the set of minors they span."""
    res = defaultdict(lambda: dict(pair=Counter(), far=Counter(), ev=Counter(), by_minor=Counter(), region=Counter(), span=Counter()))
    for tt, gk, cw in cv.colwins(data, static):
        t = coltype.get(('Top' if gk[0].startswith('T') else 'Bottom', gk[1], gk[2]), 0)
        for key in (t, 'any'):
            r = res[key]
            for m, bits in cw.items():
                o = cw.get(m + 1)
                if not o: continue
                for i in bits:
                    for d in range(-40, 41):
                        if i + d in o:
                            if abs(d) <= db: r['pair'][m % 2] += 1
                            elif abs(d) >= 20: r['far'][m % 2] += 1
            for c in cv.clusters(cw, db):
                ms = sorted(c); r['span'][min(len(ms), 4)] += 1
                if len(ms) == 2 and ms[1] == ms[0] + 1:
                    r['ev'][ms[0] % 2] += 1; r['by_minor'][ms[0]] += 1
                    r['region']['INT minors (m+1 <= 25)' if ms[1] <= 25 else 'block minors (m >= 26)' if ms[0] >= 26 else 'boundary (25,26)'] += 1
                elif len(ms) >= 2:
                    r['ev']['other multi-frame'] += 1
    return res

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--data', default=cv.DEFAULT_DATA)
    ap.add_argument('--raw', default=os.path.expanduser('~/Unipi/fpgaCern/radiation_test_files'))
    ap.add_argument('--out')
    a = ap.parse_args()
    J = {}
    print('== 1. device identity from frame counts')
    print('   public PL bitstream lengths (u-boot zynqpl.h) -> frames = (bits/32 - %d)/101' % OVERHEAD_WORDS)
    for k, v in BITSTREAM_BITS.items():
        print('     %-18s %11d bits -> %9.2f frames' % (k, v, frames_of(v)))
    print('   check: xc7z010 total_frames_c in rtl/v1.8/scrubber_ip_pkg.vhd = 5153 -> overhead of %d words is exact' % OVERHEAD_WORDS)
    J['frames_public'] = {k: frames_of(v) for k, v in BITSTREAM_BITS.items()}
    raw = {'CERN 2018': ('CERN2018/designfiles/Zynq7020_frame_address_list.txt', 'CERN2018/designfiles/rad_test_1.msd.bin'),
           'GSI 2019': ('GSI2019/designfiles/frame_addresses.txt', 'GSI2019/designfiles/rad_test_3.msd.bin')}
    coltypes = {}
    for tag, (fl, msd) in raw.items():
        p = os.path.join(a.raw, fl); coltypes[tag] = {}
        if not os.path.exists(p):
            print('   %s: no frame-address list at %s' % (tag, p)); continue
        n, dummy, bt, cols = far_list(p)
        msz = os.path.getsize(os.path.join(a.raw, msd)) if os.path.exists(os.path.join(a.raw, msd)) else 0
        rows0 = sorted({(k[1], k[2]) for k in cols if k[0] == 0})
        print('   %s: %s: %d entries (%d non-address/pad lines), type-0 frames %d, type-1 frames %d; mask file = %.2f frames'
              % (tag, os.path.basename(p), n, dummy, bt[0], bt[1], msz / 404.0))
        print('      type-0 rows (half,row): %s' % rows0)
        for hr in rows0:
            seq = [cols[k] for k in sorted(k for k in cols if k[0] == 0 and (k[1], k[2]) == hr)]
            print('      %-6s row %d: %3d columns, %4d frames, minors/column %s' % (hr[0], hr[1], len(seq), sum(seq), sorted(Counter(seq).items())))
        coltypes[tag] = {(k[1], k[2], k[3]): v for k, v in cols.items() if k[0] == 0}
        J[tag] = dict(far_entries=n, type0=bt[0], type1=bt[1], rows=len(rows0), mask_frames=msz / 404.0)
    db = os.environ.get('XRAYDB', '/tmp/offline_1123/prjxray-db/zynq7')
    for part in ('xc7z010', 'xc7z020'):
        f = sorted(glob.glob('%s/%s*/part.json' % (db, part)))
        if not f: print('   prjxray-db: no %s part.json under %s' % (part, db)); continue
        g = json.load(open(f[0]))['global_clock_regions']; tot = Counter(); desc = []
        for half in sorted(g):
            for row in sorted(g[half]['rows'], key=int):
                for bus, b in g[half]['rows'][row]['configuration_buses'].items():
                    seq = [c['frame_count'] for c in b['configuration_columns'].values()]
                    tot[bus] += sum(seq)
                    if bus == 'CLB_IO_CLK': desc.append('%s %s: %d cols %s' % (half, row, len(seq), sorted(Counter(seq).items())))
        print('   prjxray-db %s: type-0 %d frames, type-1 %d; %s' % (part, tot['CLB_IO_CLK'], tot['BLOCK_RAM'], ' | '.join(desc)))
        J['prjxray_' + part] = dict(tot)

    print('\n== 2. what the CSVs contain')
    D = {}
    for tag, rel in cv.DATASETS:
        d = cv.load(os.path.join(a.data, rel)); D[tag] = d; n = d['n']
        rows = sorted({(gk[0], gk[1]) for cols in d['caps'].values() for gk in cols})
        maxcol = max(gk[2] for cols in d['caps'].values() for gk in cols)
        t = d['times']; nst = n['static']
        dur = sum(d['interval'][x] for x in t)
        frames0 = J.get(tag, {}).get('type0', 0)
        print('   %s: %d records, CLB %d (static %d, masked %d = %.1f %%), BRAM-type %d; rows %s; max column %d'
              % (tag, n['records'], n['CLB'], nst, n['masked'], 100.0 * n['masked'] / n['CLB'], n['BRAM'], rows, maxcol))
        print('      %d captures over %.0f s wall time, median interval %.1f s; summed capture windows (gaps > 5 x median replaced by the median) %.0f s'
              % (len(t), t[-1] - t[0], d['median_dt'], dur))
        if frames0:
            rate = nst / dur / (frames0 * 3232.0)
            print('      static CLB-type upset rate as recorded: %.3f bits/s over %d type-0 frames = %.3e /bit/s (= %.2e /bit/day)'
                  % (nst / dur, frames0, rate, rate * 86400))
            J.setdefault(tag, {}).update(static_bits=nst, window_seconds=dur, rate_bit_s=rate)
        # masked_bit column against the raw mask
        msd = os.path.join(a.raw, raw[tag][1])
        if os.path.exists(msd):
            m = open(msd, 'rb').read(); ok = bad = 0
            f = open(os.path.join(a.data, rel), newline='')
            hdr = f.readline().startswith('time_tag'); f.seek(0)
            import csv
            for x in (csv.DictReader(f) if hdr else csv.DictReader(f, fieldnames=cv.COLS)):
                if x['block_type'] != 'CLB': continue
                b = int(x['bit_word']); byte = int(x['frame_index']) * 404 + int(x['word_of_frame']) * 4 + (31 - b) // 8
                if (m[byte] >> (7 - (31 - b) % 8)) & 1 == int(x['masked_bit']): ok += 1
                else: bad += 1
            print('      masked_bit column vs %s: %d agree, %d disagree' % (os.path.basename(msd), ok, bad))
            # where the design's mask sits: masked bits per minor in 36-minor columns
            per = Counter(); tot = 0
            fl = [l.strip() for l in open(os.path.join(a.raw, raw[tag][0]))]
            for idx, l in enumerate(fl):
                if not re.fullmatch(r'[0-9a-fA-F]{8}', l): continue
                far = int(l, 16)
                if (far >> 23) & 7: continue
                key = ('Top' if not (far >> 22) & 1 else 'Bottom', (far >> 17) & 31, (far >> 7) & 1023)
                if coltypes[tag].get(key) != 36: continue
                c = sum(bin(x).count('1') for x in m[idx * 404:(idx + 1) * 404])
                per[far & 127] += c; tot += 1
            ncol = tot / 36.0
            print('      mask of the irradiated design, 36-minor columns (%d): masked bits per frame by minor (of 3232): %s'
                  % (ncol, ' '.join('%d:%.0f' % (k, v / ncol) for k, v in sorted(per.items()) if v)))
    msk = '/tmp/offline_1123/s4/design.msk'
    try:
        sys.path.insert(0, os.path.join(HERE, '..', '2026-11-23_offline'))
        import bitdec
        fr = bitdec.frames(msk); per = Counter(); ncol = 0; total = 0; nfr = 0
        colmin = Counter()
        for far in fr:
            if not far >> 23: colmin[far >> 7] = max(colmin[far >> 7], (far & 127) + 1)
        for far, w in fr.items():
            if far >> 23: continue
            c = sum(bin(x).count('1') for x in w); total += c; nfr += 1
            if colmin[far >> 7] == 36: per[far & 127] += c
        ncol = sum(1 for v in colmin.values() if v == 36)
        print('   xc7z010 s4g64 build, Vivado .msk: %d masked bits in %d type-0 frames (%.2f %%); 36-minor columns (%d): masked bits per frame by minor: %s'
              % (total, nfr, 100.0 * total / (nfr * 3232), ncol, ' '.join('%d:%.0f' % (k, v / ncol) for k, v in sorted(per.items()) if v / ncol >= 0.5)))
        J['z7010_msk'] = dict(masked_bits=total, frames=nfr)
    except Exception as e:
        print('   xc7z010 mask check skipped (%s: %s)' % (type(e).__name__, e))

    print('\n== 3. column types of the beam devices against the xc7z010')
    z = Counter()
    cm = os.path.join(HERE, '..', '..', 'devicefiles', 'Zynq7010_column_map.txt')
    if os.path.exists(cm):
        for l in open(cm):
            p = l.split()
            if len(p) >= 5 and p[0] == '0': z[int(p[4])] += 1
        print('   xc7z010 scrubbed range (devicefiles/Zynq7010_column_map.txt): columns by measured minor count %s' % sorted(z.items()))
    for tag in coltypes:
        c = Counter(coltypes[tag].values()); fr = Counter()
        for (h, r, col), v in coltypes[tag].items(): fr[v] += v
        tot = sum(fr.values())
        print('   %s device: columns by minor count %s; share of type-0 frames %s'
              % (tag, sorted(c.items()), ' '.join('%d:%.1f%%' % (k, 100.0 * v / tot) for k, v in sorted(fr.items()))))
        up = Counter()
        for tt, gk, cw in cv.colwins(D[tag], True):
            t = coltypes[tag].get(('Top' if gk[0].startswith('T') else 'Bottom', gk[1], gk[2]), 0)
            up[t] += len(cw)
        print('      static upset frames by column type: %s' % sorted(up.items()))

    print('\n== 4. frame pairing: adjacent-frame events at (2k, 2k+1) against (2k+1, 2k+2)')
    J['pairing'] = {}
    for tag in D:
        for bitset in ('static', 'all'):
            res = pairing(D[tag], bitset == 'static', coltypes[tag])
            print('   %s, %s bits' % (tag, bitset))
            for key in ['any'] + sorted(k for k in res if k != 'any'):
                r = res[key]; M = key if isinstance(key, int) and key else 36
                p0 = ((M - 1 + 1) // 2) / float(M - 1)
                e0, e1 = r['ev'][0], r['ev'][1]; n = e0 + e1
                if not n and not sum(r['pair'].values()): continue
                lp = log10_binom_two_sided(e1, n, 1 - p0) if n else 0.0
                up = cv.clopper_pearson(e1, n)[1] if n else float('nan')
                print('     columns %-4s two-frame events at (m, m+1): m even %6d, m odd %4d | p0(even) = %.3f, exact binomial log10(p) = %8.1f | odd share <= %.2e (95 %%)'
                      % ('all' if key == 'any' else key, e0, e1, p0, lp, up))
                print('                  bit pairs |db|<=3: even %6d, odd %5d | chance level, pairs at 20<=|db|<=40 scaled to 7 offsets: even %.1f, odd %.1f | other multi-frame events %d | regions %s'
                      % (r['pair'][0], r['pair'][1], r['far'][0] * 7 / 42.0, r['far'][1] * 7 / 42.0, r['ev']['other multi-frame'], dict(r['region'])))
                J['pairing']['%s|%s|%s' % (tag, bitset, key)] = dict(even=e0, odd=e1, p0=p0, log10p=lp, odd_share_upper95=up,
                    pair_even=r['pair'][0], pair_odd=r['pair'][1], by_minor=dict(r['by_minor']), other=r['ev']['other multi-frame'],
                    span=dict(r['span']), region=dict(r['region']))
    if a.out:
        os.makedirs(a.out, exist_ok=True)
        json.dump(J, open(os.path.join(a.out, 'provenance.json'), 'w'), indent=1, sort_keys=True, default=str)
        print('\nwrote %s/provenance.json' % a.out)

if __name__ == '__main__':
    main()
