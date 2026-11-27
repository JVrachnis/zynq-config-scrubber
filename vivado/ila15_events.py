#!/usr/bin/env python3
"""ila15_events.py FILE.csv [--all-pulses]   - event list of an insert_ila15 capture (Rev. 1.17b).
One line per SYNDROMEVALID pulse near an event and per change of a handler signal; FAR is printed
for the cycle before the pulse (t-1), the pulse cycle (t) and the cycle after (t+1)."""
import sys, csv, re
f = sys.argv[1]; allp = "--all-pulses" in sys.argv
rows = list(csv.reader(open(f))); hdr = rows[0]; data = rows[2:] if not rows[1][0].lstrip('-').isdigit() else rows[1:]
def col(pat):
    for i, h in enumerate(hdr):
        if re.search(pat, h): return i
    return None
C = {k: col(p) for k, p in dict(trig=r"TRIGGER", valid=r"fecc_syndromevalid", raw=r"inst/fecc_eccerror(\[|$)", far=r"fecc_far\[", filt=r"fecc_eccerror_filt",
     mh=r"masked_hit", am=r"attr_r_1", ac=r"attr_r_2", ah=r"attr_r\[22\]", shb=r"sh_busy", pcd=r"/parity_calc_done", sec=r"start_error_correction",
     ecd=r"error_correction_done", skip=r"skip_active", ib=r"icap_busy", fw=r"fifo_write_mem", fr=r"fifo_read_mem", fe=r"fifo_empty", fp=r"fifo_progempty",
     spc=r"syndr_handler/start_parity_calc", pa=r"pass_accepted", sig=r"syndromes_in_group", st=r"current_state", mw=r"/mem_write").items()}
print("columns:", {k: (hdr[v] if v is not None else None) for k, v in C.items() if k in ("far", "am", "ac", "st", "raw", "sig")})
def v(r, k):
    i = C[k]
    if i is None: return 0
    x = r[i]
    try: return int(x, 16)
    except ValueError: return 0
def attr(r): return (v(r, "ah") << 22) | (v(r, "ac") << 7) | v(r, "am")
watch = ["shb", "pcd", "sec", "ecd", "skip", "fw", "fr", "fe", "spc", "pa", "sig", "st", "mw", "ib"]
prev = None; npulse = 0; last_ev = -10**9
for n, r in enumerate(data):
    ch = [] if prev is None else [f"{k}:{v(prev,k):x}->{v(r,k):x}" for k in watch if v(prev, k) != v(r, k)]
    if ch: print(f"{n:5d}  CHG {' '.join(ch)}   far={v(r,'far'):06X} attr={attr(r):06X}"); last_ev = n
    if v(r, "valid") and (prev is None or not v(prev, "valid") or True):
        npulse += 1
        fm = v(data[n-1], "far") if n else 0; fp = v(data[n+1], "far") if n + 1 < len(data) else 0
        near = abs(n - last_ev) < 600 or v(r, "raw") or allp or (fm & 0x7F) == 0 or (fp & 0x3F) == 0
        if near:
            print(f"{n:5d}  PULSE far(t-1)={fm:06X} far(t)={v(r,'far'):06X} far(t+1)={fp:06X} raw={v(r,'raw')} filt={v(r,'filt')} masked={v(r,'mh')} attr(t)={attr(r):06X}"
                  f" attr(t+1)={attr(data[n+1]) if n+1 < len(data) else 0:06X} state={v(r,'st'):x} sig={v(r,'sig')}")
    prev = r
print(f"{len(data)} samples, {npulse} pulse cycles")
