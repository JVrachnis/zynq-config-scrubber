#!/usr/bin/env python3
"""ila14_events.py <csv> [maxrows] [--all]
Compact event log of an ila14 (cern0 hunt) capture written by ila_arm14.tcl.
Time base: the injector's microsecond timer (us_timer_reg[17:0]); rows that are
only timer ticks are suppressed unless --all. Values are printed in hex."""
import csv, sys
fn = sys.argv[1]
maxrows = int(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2].isdigit() else 100000
show_all = '--all' in sys.argv
rd = csv.reader(open(fn))
hdr = next(rd); radix = next(rd)
short = {}
ren = {'us_timer_reg_1[5:0]': 'us_lo', 'us_timer_reg_2[6:6]': 'us6', 'us_timer_reg[17:7]': 'us_hi',
       'attr_r_1[6:0]': 'attr_minor', 'attr_r_2[16:7]': 'attr_col', 'attr_r[22:22]': 'attr_half',
       'icap_ctrl/frame_addr_1[6:0]': 'icap_minor', 'icap_ctrl/frame_addr[16:7]': 'icap_col',
       'mem_wr_data_1[31:26]': 'wr_frame', 'mem_wr_data[12:0]': 'wr_syn', 'alg_dbg[7:7]': 'alg7'}
for i, h in enumerate(hdr):
    n = h.split('inst/')[-1]
    for k, v in ren.items():
        if n.endswith(k): n = v
    n = n.replace('scrubber/syndr_handler/', '').replace('scrubber/algorithm/algorithm/', 'alg.').replace('scrubber/algorithm/icap_if/', 'if.').replace('scrubber/', '')
    for b in range(7):
        if n == 'alg_dbg_%d[%d:%d]' % (b + 1, b, b): n = 'ad%d' % b
    n = n.split('[')[0] if n not in ('us_lo', 'us6', 'us_hi') else n
    short[i] = n
idx = {v: k for k, v in short.items()}
ALG = ['IDLE', 'FETCH', 'CORR_FETCH', 'CHK_PAR', 'SCAN_SUBG', 'SCAN_SYN', 'CORR_SCAN', 'WAIT_COMPL']
def val(r, n): return int(r[idx[n]], 16)
quiet = {'injector/ecc_captured', 'us_lo', 'us6', 'us_hi', 'Sample in Buffer', 'Sample in Window', 'TRIGGER', 'fecc_syndromevalid', 'parity_calc_done',
         'attr_minor', 'attr_col', 'attr_half', 'icap_minor', 'icap_col'}
prev = None; t0 = None; n = 0; last_us = None; wraps = 0
for r in rd:
    us = (val(r, 'us_hi') << 7) | (val(r, 'us6') << 6) | val(r, 'us_lo')
    if last_us is not None and us < last_us: wraps += 1
    last_us = us; t = us + (wraps << 18)
    if t0 is None: t0 = t
    st = sum(val(r, 'ad%d' % b) << b for b in range(4))
    key = tuple(v for i, v in enumerate(r) if short[i] not in quiet)
    if show_all or key != prev:
        ev = []
        for f in ('mem_write', 'fifo_write_mem', 'fifo_read_mem', 'mem_read', 'start_parity_calc', 'pass_accepted', 'start_error_correction',
                  'error_correction_done', 'alg_icap_req_i', 'alg.err_corr_fifo_write', 'alg.err_corr_single_frame', 'if.correct_using_parity',
                  'icap_ctrl/start', 'skip_active', 'ep_had_write', 'fecc_eccerror_filt', 'parity_calc_done',
                  'hold_correction', 'test_freeze', 'fecc_eccerror', 'masked_hit', 'injector/Next_framme_ecc', 'injector/ecc_captured'):
            if f in idx and val(r, f): ev.append({'fecc_eccerror': 'RAWERR', 'hold_correction': 'HOLD', 'test_freeze': 'TFREEZE', 'injector/Next_framme_ecc': 'ack', 'injector/ecc_captured': 'cap'}.get(f, f.split('.')[-1]))
        print("%5s t=%8dus busy=%d alg=%-10s b4=%d fe=%d fpe=%d | attr %d/%02d/%02d icap %02d/%02d | last=%02x first=%02x sig=%d sf=%d mf=%d | wr a=%02x f=%02d syn=%04x | rd off=%d f=%02d cnt=%d sfs=%d w=%3d b=%2d odd=%d | ecf f=%02d fc=%d | fail=%d | %s" % (
            r[0], t - t0, val(r, 'sh_busy'), ALG[st] if st < 8 else st, val(r, 'ad4'), val(r, 'fifo_empty'), val(r, 'fifo_progempty'),
            val(r, 'attr_half'), val(r, 'attr_col'), val(r, 'attr_minor'), val(r, 'icap_col'), val(r, 'icap_minor'),
            val(r, 'sm_last_a'), val(r, 'sg_first_a'), val(r, 'syndromes_in_group'), val(r, 'single_frame_subgroup_flag'), val(r, 'multiple_frame_subgroup_flag'),
            val(r, 'mem_wr_addr'), val(r, 'wr_frame'), val(r, 'wr_syn'),
            val(r, 'syndromes_mem_offset'), val(r, 'err_frame_address'), val(r, 'err_frame_count'), val(r, 'single_frame_in_subgr'),
            val(r, 'err_frame_synword'), val(r, 'err_frame_synbit'), val(r, 'odd_errors_in_frame'),
            val(r, 'alg.err_corr_frame_address'), val(r, 'alg.frames_counter'), val(r, 'fail_cnt'), ' '.join(ev)))
        n += 1
        if n >= maxrows: break
    prev = key
