#!/usr/bin/env python3
"""figures.py [dir with results.json and provenance.json] [output dir]
PNG figures for COVERAGE_V2.md. Needs matplotlib (not installed on the host
that ran the analysis on 23/11/2026; the PNGs were rendered from the same two
JSON files in a separate environment). No analysis happens here."""
import json, os, sys
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), 'out')
dst = sys.argv[2] if len(sys.argv) > 2 else os.path.dirname(os.path.abspath(__file__))
R = json.load(open(os.path.join(src, 'results.json'))); P = json.load(open(os.path.join(src, 'provenance.json')))
COL = {'C': '#4c78a8', 'U': '#f58518', 'N': '#b22222', 'M': '#7b3294'}
LAB = {'C': 'corrected', 'U': 'uncorrected, detected', 'N': 'undetected (zero syndrome)', 'M': 'mis-corrected'}
def cfg(d, k): return d['configs'][R['datasets']['CERN 2018']['static']['alias'].get(k, k)] if k not in d['configs'] else d['configs'][k]

# 1. outcome classes of the events that need more than nothing: stacked bars, non-corrected part
fig, axes = plt.subplots(1, 2, figsize=(11, 4.2), sharey=False)
for ax, (tag, bitset) in zip(axes, (('CERN 2018', 'static'), ('CERN 2018', 'all'))):
    w = R['datasets'][tag][bitset]['window']['particle']; al = R['datasets'][tag][bitset]['alias']
    keys = ['ecc', 'sem_enh', '2d_S1G64', '2d_S2G64', '2d_S4G64', '2d_S8G64']
    names = ['ECC only', 'enhanced\nrepair', '2-D S=1', '2-D S=2', '2-D S=4', '2-D S=8']
    bottom = [0] * len(keys)
    for c in ('U', 'N', 'M'):
        v = [w['configs'][al.get(k, k)]['event'][c] for k in keys]
        ax.bar(names, v, bottom=bottom, color=COL[c], label=LAB[c]); bottom = [a + b for a, b in zip(bottom, v)]
    for i, b in enumerate(bottom): ax.text(i, b, '%d' % b, ha='center', va='bottom', fontsize=8)
    ax.set_title('%s, %s bits: events NOT corrected of %d\n(single-ion events = 6 ms pass)' % (tag, bitset, w['n_events']), fontsize=9)
    ax.set_ylabel('events'); ax.tick_params(axis='x', labelsize=8)
axes[0].legend(fontsize=8)
fig.tight_layout(); fig.savefig(os.path.join(dst, 'fig_outcomes.png'), dpi=140); plt.close(fig)

# 2. increment of the 2-D code over each baseline, per unit
fig, ax = plt.subplots(figsize=(8.5, 4.2))
groups = []; vals = {'over ECC only': [], 'over enhanced repair': []}
for tag in ('CERN 2018', 'GSI 2019'):
    for win in ('particle', 'capture'):
        w = R['datasets'][tag]['static']['window'][win]; al = R['datasets'][tag]['static']['alias']
        ev = lambda k: w['configs'][al.get(k, k)]['event']['C']
        n = w['n_events']
        groups.append('%s\n%s window' % (tag, 'single-ion' if win == 'particle' else 'capture'))
        vals['over ECC only'].append(100.0 * (ev('2d_S2G64') - ev('ecc')) / n)
        vals['over enhanced repair'].append(100.0 * (ev('2d_S2G64') - ev('sem_enh')) / n)
x = range(len(groups)); wd = 0.38
for i, (k, v) in enumerate(vals.items()):
    b = ax.bar([a + (i - 0.5) * wd for a in x], v, wd, label=k, color=('#4c78a8', '#72b7b2')[i])
    for r_, val in zip(b, v): ax.text(r_.get_x() + r_.get_width() / 2, val, '%.2f' % val, ha='center', va='bottom', fontsize=8)
ax.set_xticks(list(x)); ax.set_xticklabels(groups, fontsize=8); ax.set_ylabel('% of events (static bits)')
ax.set_title('Events corrected by the 2-D code (S=2) and not by the baseline', fontsize=10); ax.legend(fontsize=8)
fig.tight_layout(); fig.savefig(os.path.join(dst, 'fig_increment.png'), dpi=140); plt.close(fig)

# 3. frame pairing: two-frame events by the lower minor
fig, axes = plt.subplots(1, 2, figsize=(11, 3.8))
for ax, tag in zip(axes, ('CERN 2018', 'GSI 2019')):
    d = P['pairing']['%s|static|36' % tag]; bm = {int(k): v for k, v in d['by_minor'].items()}
    ms = list(range(0, 35))
    ax.bar(ms, [bm.get(m, 0) for m in ms], color=['#4c78a8' if m % 2 == 0 else '#b22222' for m in ms])
    ax.set_xlabel('lower minor m of the two-frame event (m, m+1); 36-minor columns'); ax.set_ylabel('events')
    ax.set_title('%s, static bits: %d events with m even, %d with m odd' % (tag, d['even'], d['odd']), fontsize=9)
    ax.axvline(25.5, color='grey', lw=0.8, ls='--'); ax.text(25.7, ax.get_ylim()[1] * 0.92, 'block minors', fontsize=7)
fig.tight_layout(); fig.savefig(os.path.join(dst, 'fig_pairing.png'), dpi=140); plt.close(fig)
print('wrote fig_outcomes.png fig_increment.png fig_pairing.png in', dst)
