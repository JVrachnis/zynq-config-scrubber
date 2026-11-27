#!/usr/bin/env python3
"""intervals.py - Clopper-Pearson 95 % intervals for every k/n the thesis quotes
from silicon, with the grade METHODS_AUDIT.md gave the underlying measurement.
Writes intervals.md. The k/n list is transcribed from METHODS_AUDIT.md section 1
(row numbers in the 'ledger' column) and RESEARCH_AUDIT.md section 2.8 (R2.8).
Stdlib only."""
import math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '2026-09-01_validation'))
from coverage_v2 import clopper_pearson, _binom_cdf

def lower_one_sided(k, n, conf=0.95):
    """one-sided lower confidence bound for k successes in n"""
    if k == 0: return 0.0
    lo, hi = 0.0, 1.0
    for _ in range(60):
        mid = (lo + hi) / 2
        if 1 - _binom_cdf(k - 1, n, mid) < 1 - conf: lo = mid
        else: hi = mid
    return (lo + hi) / 2

def n_needed(fails, target=0.99):
    """smallest n such that n - fails successes give a one-sided 95 % lower bound >= target"""
    n = max(fails + 1, int(math.log(0.05) / math.log(target)))
    while lower_one_sided(n - fails, n) < target: n += 1
    return n

def n_at_rate(k, n, target=0.99):
    """smallest N at the observed success rate k/n whose one-sided lower bound reaches the target"""
    if k == n: return n_needed(0, target)
    if k / n <= target: return None
    N = n
    while True:
        f = int(math.ceil(N * (n - k) / n - 1e-9))
        if lower_one_sided(N - f, N) >= target: return N
        N = int(N * 1.05) + 1
        if N > 10 ** 6: return None

# (claim, k, n, kind, ledger, grade, status)   kind: 'pass' = success proportion, 'rate' = failure/hazard proportion
ROWS = [
 ('First live-scan campaign, corrected (thesis abstract, L1645-1665)', 12, 12, 'pass', 'R2.8', '-', 'pre-review harness; no landing check'),
 ('Double-injection stress, corrected (L1875-1877)', 28, 28, 'pass', 'R2.8', '-', 'no readback'),
 ('Honest campaign, detected and not re-captured (L1965; FINDINGS 13.1)', 147, 150, 'pass', '1', 'WEAK', 're-word: correction not read back; verdict passes on a stopped scan; 44 vectors in cols 19-24'),
 ('Rev 1.10 list (FINDINGS 13.7)', 40, 40, 'pass', '7', 'WEAK', 'same verdict'),
 ('Matrix S2G64 (L2068)', 148, 150, 'pass', '14', 'WEAK', 'same verdict; a different 150-vector list'),
 ('Matrix S2G64 wd-off / S4G64 / S4G128, each', 149, 150, 'pass', '14', 'WEAK', 'same'),
 ('Test build, detected + exact restore of the frame (L2221; FINDINGS 19 run 02)', 148, 150, 'pass', '27', 'SOLID', 'stands; valid vectors are 148 (ANALYSIS 5) -> 148/148'),
 ('The same on the 148 vectors that address real cells', 148, 148, 'pass', '27', 'SOLID', 'stands (38.6 % of scanned frames eligible, single-bit only)'),
 ('Prod build, pre-registered protocol (no re-program after a failure)', 123, 150, 'pass', '28', 'SOLID', 'the a-priori number; 146-147/150 is post hoc'),
 ('Prod build, re-program after each failed vector', 147, 150, 'pass', '28', 'SOLID (post hoc)', 'label as diagnosis'),
 ('s4g64 build, same protocol', 147, 150, 'pass', '28', 'SOLID (post hoc)', 'label as diagnosis'),
 ('Beam replay S=2 "corrected" (L2125; FINDINGS 16.3)', 299, 300, 'pass', '24', 'UNVERIFIABLE', 'WITHDRAWN: planting observed in 11 of 300'),
 ('Beam replay run 06', 354, 355, 'pass', '38', 'VACUOUS', 'WITHDRAWN: 113 events refused by the guard, planting observed in 3'),
 ('Beam replay run 07 (S=4)', 300, 300, 'pass', '38', 'VACUOUS', 'WITHDRAWN: same events as 16.3, planting observed in 3'),
 ('Beam replay total (L2399)', 653, 655, 'pass', '38', 'VACUOUS', 'WITHDRAWN'),
 ('Beam replay, events with planting observed, corrected', 18, 20, 'pass', 'N1', 'supported', 'the statement the logs support'),
 ('Coverage model agrees with silicon (L2129)', 297, 300, 'pass', '25', 'UNVERIFIABLE', 'WITHDRAWN: rule fitted to the same verdicts'),
 ('Model optimistic on the evidenced replay events', 2, 20, 'rate', 'sec. 4', 'supported', 'model said correctable, silicon failed'),
 ('Injector: one upset per grant (FINDINGS 13.4)', 15, 16, 'pass', '5', 'SOLID', 'stands'),
 ('Injector, request-first protocol', 16, 16, 'pass', '5', 'SOLID', 'stands'),
 ('Post-thaw recovery clean (FINDINGS 13.3)', 8, 8, 'pass', '4', 'SOLID', 'small n'),
 ('Capacity: two even frames in one subgroup stay dirty (case E)', 3, 3, 'pass', '12', 'SOLID', 'stands; replicated on four builds'),
 ('Capacity positives / "N = 16 singles corrected": frames seen planted', 7, 16, 'pass', '11', 'UNVERIFIABLE', 'WITHDRAWN as "all corrected, every N"'),
 ('Self-upset "self-healed" (L2111; FINDINGS 16.1)', 249, 293, 'pass', '19', 'WRONG as stated', 'WITHDRAWN as an essential-bit rate (list one frame off, cols 19-24 included)'),
 ('Self-upset fatal, same run', 19, 293, 'rate', '19', 'WRONG as stated', 'WITHDRAWN as an essential-bit rate'),
 ('Self-upset healed, AXI columns dropped (FINDINGS 18.6)', 253, 286, 'pass', '20', 'WEAK', 'list mis-aligned; build differs from the list'),
 ('Self-upset fatal, same run', 11, 286, 'rate', '20', 'WEAK', 'same'),
 ('Control arm of that run, BLIND', 1, 14, 'rate', '20', 'WEAK', 'not lower than the essential arm'),
 ('Watchdog recoveries among DEAD trials that could show one (L2143-2163)', 0, 7, 'rate', '21', 'VACUOUS', 'WITHDRAWN: "0 of 19"; verdict taken before the timeout, and the counter cannot reach it (RTL_AUDIT D9)'),
 ('Supervised fatal, prod (L2264-2272)', 24, 200, 'rate', '33', 'WEAK', 'n = 200 not 201; ~81 % of targets essential; lower bound'),
 ('Supervised fatal, s4g64', 14, 200, 'rate', '33', 'WEAK', 'same'),
 ('Supervised fatal, test build run 05 ("4 %", L2275)', 11, 200, 'rate', '33', 'WEAK', 'not a test-build rate: list from another bitstream (ANALYSIS 6); "402 trials" = 200 targets twice'),
 ('Supervised fatal, test build run 05b', 5, 200, 'rate', '33', 'WEAK', 'same'),
 ('Fatal per hit on a used routing mux, prod (ANALYSIS 6)', 16, 88, 'rate', 'A6', 'derived', 'the comparable figure'),
 ('Fatal per hit on a used routing mux, s4g64', 9, 88, 'rate', 'A6', 'derived', 'the comparable figure'),
 ('Fatal per hit on a used routing mux, test (unique bits)', 2, 49, 'rate', 'A6', 'derived', 'mismatched list'),
 ('Directed: prod 0x40150E w41 b5 BLIND', 42, 63, 'rate', '37', 'WEAK', 'censored at 4 s: lower bound'),
 ('Directed: prod 0x40158E w41 b5 BLIND', 45, 63, 'rate', '37', 'WEAK', 'lower bound'),
 ('Directed: test v93 BLIND', 36, 68, 'rate', '37', 'WEAK', 'lower bound'),
 ('Directed: s4g64 0x001508 fatal', 11, 63, 'rate', '37', 'WEAK', 'lower bound'),
 ('Deterministic loop bit 0x401405', 6, 6, 'pass', '32', 'SOLID', 'stands'),
 ('Failed supervisor recoveries (L2298), directed trials', 0, 303, 'rate', '36', 'SOLID', 'stands (0/330 by recount); host script over JTAG, not a PS supervisor'),
 ('Verdicts that changed between two runs (L2166)', 37, 300, 'rate', '22', 'WEAK', 'two placements against one map'),
 ('Golden re-learn with an error present (L1976)', 1, 150, 'rate', 'R2.8', '-', 'stands as an observation'),
 ('Vectors that never land', 2, 150, 'rate', '31', 'UNVERIFIABLE (cause)', 'readback-masked positions (ANALYSIS 5), not injector failures'),
 ('"exact = 1" rows with detected = 0 in prod run 03', 26, 150, 'rate', '29', 'WEAK', 'the exact-restore column is self-consistency, not truth'),
 ('Mis-correction livelock, landed non-void iterations of the ILA hunt', 1, 42, 'rate', 'R2.8', 'supported', 'one clean capture'),
]

o = ['# Confidence intervals for the silicon figures', '',
     'Generated by `intervals.py`. Exact binomial (Clopper-Pearson) two-sided 95 % intervals. The list is the claims ledger of '
     '`campaign/2026-11-23_audit/METHODS_AUDIT.md` (section 1; row numbers in the "ledger" column; N1 = finding N1, A = `ANALYSIS.md`) plus '
     '`RESEARCH_AUDIT.md` section 2.8 (R2.8). Grades and the status column are the audits\', not mine. An interval says how well k/n estimates '
     'the proportion *of whatever the verdict measured*; it does not repair a verdict that could not fail. Rows marked WITHDRAWN are kept '
     'so that the thesis text can be checked against them, not as claims.', '',
     '"n for >= 99 %": trials needed for a one-sided 95 % lower bound of 99 % - with no failure at all, and at the observed failure rate '
     '("no" = the point estimate itself is below 99 %). For hazard rates the last column gives the n at which the 95 % interval is within +-25 % of the estimate.', '',
     '| claim | k / n | point | 95 % interval | ledger | grade | status | n for >= 99 %, zero failures / at the observed rate | n for +-25 % |',
     '|---|---:|---:|---:|---|---|---|---:|---:|']
n0 = n_needed(0)
for claim, k, n, kind, led, grade, status in ROWS:
    lo, hi = clopper_pearson(k, n)
    p = k / n
    if kind == 'pass':
        at = n_at_rate(k, n)
        need = '%d / %s' % (n0, 'no' if at is None else str(at)); prec = ''
    else:
        need = ''
        prec = '-' if k == 0 else '%d' % math.ceil((1.96 / 0.25) ** 2 * (1 - p) / p)
    o.append('| %s | %d / %d | %.1f %% | %.1f - %.1f %% | %s | %s | %s | %s | %s |' % (claim, k, n, 100 * p, 100 * lo, 100 * hi, led, grade, status, need, prec))
o += ['',
      'Reference points for planning: 0 failures in %d trials give ">= 99 %% with 95 %% confidence" (one-sided); %d with one failure, %d with two, %d with three. '
      '">= 99.9 %%" needs %d clean trials. A two-sided 95 %% interval whose lower end is 99 %% needs %d clean trials.'
      % (n0, n_needed(1), n_needed(2), n_needed(3), n_needed(0, 0.999), math.ceil(math.log(0.025) / math.log(0.99))),
      '',
      '## Which thesis figures are currently without support', '',
      '* **Withdrawn by METHODS_AUDIT section 7**: the three replay counts (299/300, 354/355, 300/300, hence 653/655), the 297/300 model agreement and the coverage table built on it, '
      '"N = 1..16 all corrected", the watchdog verdict, 85 %/6-7 % and 88 %/4 % as essential-bit rates, the 66 ms alarm latency as a property of the design.',
      '* **Vacuous as stated** (the verdict could not fail): detection latency "5 ms median" (poll floor; valid as "< ~25 ms"), replay runs 06/07, soak endurance, recovery time 4.3 s as a system figure.',
      '* **Standing, with their intervals**: 148/148 on the test build with frame readback; 123/150 pre-registered on prod; case E 3/3 on four builds; 0/303 failed recoveries; '
      'the deterministic loop bits; the supervised fatal rates as lower bounds on a diluted list.',
      '* **None of the pass rates reaches 99 % at 95 % confidence.** The best supported one, 148/148, has a lower limit of 97.5 % (two-sided) and speaks for single-bit upsets in the 38.6 % of frames the list can sample.',
      '',
      '## Model figures (not silicon) for comparison', '']
try:
    import json
    R = json.load(open(os.path.join(HERE, 'out', 'results.json')))
    o += ['| figure (coverage_v2.py, CERN 2018 static bits, single-ion events) | k / n | point | 95 % interval |', '|---|---:|---:|---:|']
    w = R['datasets']['CERN 2018']['static']['window']['particle']; c = w['configs']
    for lbl, cfg, unit in (('events corrected, 2-D S=2', '2d_S2G64', 'event'), ('events corrected, enhanced repair', 'sem_enh', 'event'),
                           ('events corrected, ECC-only', 'ecc', 'event'), ('multi-bit frames corrected, 2-D S=2', '2d_S2G64', 'mbframe'),
                           ('multi-bit frames corrected, enhanced repair', 'sem_enh', 'mbframe')):
        d = c[cfg][unit]; n = sum(d.values()); k = d['C']; lo, hi = clopper_pearson(k, n)
        o.append('| %s | %d / %d | %.3f %% | %.3f - %.3f %% |' % (lbl, k, n, 100.0 * k / n, 100 * lo, 100 * hi))
    o += ['', 'These intervals treat the recorded events as a sample of the beam\'s event population; they say nothing about another environment or about the model\'s fidelity to the RTL.']
except Exception as e:
    o.append('(results.json not available: %s)' % e)
open(os.path.join(HERE, 'intervals.md'), 'w').write('\n'.join(o) + '\n')
print('wrote intervals.md: %d rows; n for >=99%%: %d' % (len(ROWS), n0))
