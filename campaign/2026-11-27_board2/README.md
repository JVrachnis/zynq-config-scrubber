# 2026-11-27 board session 2 (afternoon): harness fixes, re-placed prod list A, PS supervisor bring-up

Board: Zybo Z7-10. Harness: `fl.sh` / `canoff.tcl` copied from campaign/2026-11-26_r119d_run/ (HOUT = this dir).
PLAIN planting only. Lock /tmp/board.lock = `claude-board2` (HLOCK_OWNER) while on the board. Criteria are
written here BEFORE each step runs; results appended after. vivado/ changes keep a `.orig` copy beside them.
Nothing committed (the main session commits).

## Step 1 - harness fixes

Changes (applied 11:31, before running):
- (a) vivado/rb_cycle.sh (orig: rb_cycle.sh.orig): last line `[ -z "${HLOCK_OWNER:-}" ] && rm -f $LOCK` (status 1
  under a lock owner -> rb_event_cycle.sh `|| exit 2` before rb_compare) replaced by
  `if [ -z "${HLOCK_OWNER:-}" ]; then rm -f $LOCK; fi` + `exit 0`. No other vivado/*.sh ends with an `&&` line.
- (b) vivado/r117_idle.tcl (orig: r117_idle.tcl.orig): gmask 0x00FFFFF8 -> 0x00F87FF8 (0x14[18:15] = Rev. 1.18
  pass_count excluded) and IDLE_QUIET additionally requires pass_count to move (pc_moves > 0), as idle_pc.tcl of
  campaign/2026-11-27_followup.

Criterion 1a (before running): `fl.sh ev E1a_ev_check r119d_test <capacity_events_r119d_test.tcl> capA8_p1 capB_p1`
under HLOCK_OWNER ends with `rb_event_cycle rc=0`, a `_compare.txt` written by rb_event_cycle itself with
`0 differing bits` and `rb_compare rc=0`; events CORRECTED in the log.
Criterion 1b: `fl.sh run E1b_idle30 r119d_test r117_idle.tcl 30` -> `verdict=IDLE_QUIET`, pc_moves > 0, changes 0.

**Step 1 result (11:32-11:34): PASS.**
- 1a E1a_ev_check: capA8_p1 (8 frames) and capB_p1 (2 frames) CORRECTED, `rb_event_cycle rc=0`, E1a_ev_check_compare.txt
  written by rb_event_cycle itself: alignment 100 % pad 101, `0 differing bits in 0 frames`, `rb_compare rc=0`.
  Before the fix this path returned 2 before comparing (record S2_04/S4_03, follow-up S2_01).
- 1b E1b_idle30: `pc_moves=30 changes=0 wd_fires=0 raw_d=0 verdict=IDLE_QUIET`.

## Step 2 - list A on the RE-PLACED prod (thesis-extras/prod-timing/r119d_prod_eto_a607a84+dirty, WNS +0.267 ns)

Bit sha256 12621d98.. (MANIFEST matches), msk 5a61c9de... bitstream/ and builds/ NOT touched: the board step runs
hrun.sh with HBIT = the re-placed .bit directly (fl.sh would take bitstream/<build>.bit).
List: mklistsP.sh = the record mklists.sh generator line for r119d_prod (gen_vectors.py --n 160 --seed 20261124 --tag
r119d_prod --avoid-essential) on the re-placed archive -> lists/campaign_vectors_r119d_prod_eto.tcl, 204 rows,
header `ebd for bit_sha256=12621d9872186c1e`, body sha a6df5e8a.. (same kind counts: single 102, colend 30, w50ecc 30,
w50hclk 10, sham 16, ctrl 8, neg_refuse 4, neg_masked 4). vl_load_vectors refuses a list of another bitstream.
Canary as record S6: RUN_CANARY 0x401B01 48 15 (canary_hw 0); `selfupset_ebd --query` on this build: value 0,
non-essential, unmasked, CFG-INT - same as on the archived prod.
Criterion (before running): `# vectors: ... (verified) list_bit=12621d98.. board_bit=12621d98..`; the closing
`=== VL` line equals record S6 on r119d_prod: rows 204, PASS 173 (172 injected + at most one neg_masked landing),
SHAM_OK 16, CTRL_OK 8, REFUSED 4, NOTLANDED 3 (neg_masked 3-4 NOTLANDED, the 4th may PASS), FAIL 0, VOID <= 5 %
(<= 10 rows), jtag_recoveries 0, canary end f0 / m0. No JTAG adjudication possible on prod (no TEST_FREEZE).
Any FAIL on a planted row = finding, reported (not re-run).

## Step 3 - PS bare-metal supervisor bring-up (thesis-extras/board-prep/A_ps_supervisor, A_PLAN.md)

Everything in psup/ (logs, UART log uart.log with host ms timestamps, readbacks). Host side: psup/bring.tcl (parts
boot / fatal / corr, uses A_ps_supervisor/host/psup_lib.tcl), psup/s3.sh (one part, then PS hold + canary off +
`rb_cycle.sh <tag>_rb - release` (attach, no reprogram) + `rb_compare.py --expect-clean` vs bitstream/r119d_test.bit
/.msk). Image r119d_test.pcap.bin crc32 0xE79CB8F4 (bit_sha256 9cde1411..). Canary 0x401B01 48 15 (as the record S5).
sup.elf rebuilt from the unchanged sources before the run: byte-identical text to the prepared sup.elf.

Pre-run review fixes (host side, before any board use):
- host/psup_lib.tcl (orig .orig): `psup_attach` did not select a target; in a fresh xsdb the first `mrd` fails and
  lib.tcl's wrapper calls hard_recover = `rst -system` + board_up (kills the PS, counted as host reprogram).
  Now `select_arm` first (what vl_attach does).
- JTAG adjudication with the canary OFF (fl.sh convention): bring.tcl switches CTRL b15 off after the hold and the
  next attach part switches it back on (target stays loaded).

Criteria (before running):
- S3a boot (`s3.sh boot S3a_boot 60 300`): UART BOOT / IMG ok=1 / ARMED; BOOT gt_hz cross-checked against host time
  over ALIVE spacing (10 s +- 2 %); A1 dry 60 s 0 alarms; **(i) idle 300 s POLICY 0: 0 ALARM, 0 recoveries**, ALIVE
  edges ~3000 / 10 s; then 3 x `req` (PCAP reload on request): READY each, VERIFY ok=1, PCAP rc 0, hb_back < 100 ms,
  **(iii) DEVCFG CTRL bit 27 (PCAP_PR) = 0 after every reload and a scrubber correction of a non-essential bit
  (0x401191 w84 0x00100000) restores the frame with no PS alarm (CORR ... PASS)**; JTAG attach readback 0 bits.
- S3b dead class (`s3.sh fatal S3b_dead 0x40160E 78 7`) and S3c blind class (`s3.sh fatal S3c_blind 0x401408 17 21`):
  **(ii)** UART ALARM (dead: c=HB, sf_src may be can; blind: c=SF or HB, canary MISS / sf_src=can) + CAUSE, PCAP rc 0,
  ENABLE, VERIFY ok=1, READY; mailbox n_recov +1, n_fail 0; afterwards pins alive (no pins alarm), CTRL b0 = 1, canary
  e1 with passes growing and f0, PCAP_PR 0, CORR PASS; JTAG attach readback **0 differing bits** (the planted bit was
  removed by the PCAP reload; the image = the golden bitstream).
- S3d block: psup.sh (A_PLAN A5 method) N=70 slots 5:1:1 -> 50 essential / 10 sham / 10 ctrl from the record list
  selfupset_targets_r119d_test.out (same seed 20261127), POLICY 0, canary on (canary_hw 1 as S5), WIN 8000 ms.
  Expected from S5 (same list, same pins): ~5 % of essential bits fatal (DEAD/BLIND), the rest ALIVE_HEALED.
  PASS: every PS alarm on an essential trial -> PS_RECOVERED (READY, frame = pre-image) and the following JTAG attach
  readback clean; sham + ctrl 0/20 alarms (false actions 0); host_reprog 0; no PS_RECOVER_FAILED / PS_HUNG / MISSED;
  UART seq gaps 0. Report PS-recovered k/n, detect->ready (UART t_detect_to_ready_ms), pcap_ms.
- STOP: board not recoverable, a bit left flipped after a PS recovery (JTAG non-zero), or repeated false PS actions.
End state wanted: r119d_test, canary off, JTAG clean, PS halted (`stop` on ARM #0), lock removed.

**Step 2 result (P2_01_stratA_r119d_prod_eto.log, 11:35-11:47): injected rows all PASS; class counts differ from the
record only in neg_masked (list-generation issue on this placement, not a scrubber failure).**
- `# vectors: ... (verified) list_bit=12621d9872186c1e board_bit=12621d9872186c1e`.
- `=== VL r119d_prod_eto: rows=204 CTRL_OK=8 NOTLANDED=2 PASS=174 REFUSED=4 SHAM_OK=16 board_ups=1 jtag_recoveries=0`;
  0 FAIL, 0 VOID; canary end f0/m0, 80 passes, t0.
- By kind: single 102/102, colend 30/30, w50ecc 30/30, w50hclk 10/10 PASS (= 172/172, CP 95 % [0.979, 1.000]),
  sham 16/16, ctrl 8/8, neg_refuse 4/4 REFUSED, neg_masked 2 NOTLANDED + 2 PASS.
- Record S6 (archived prod): PASS 173 = 172 + one neg_masked (0x40119F w39 0x00080000) landing. Here the same
  0x40119F w39 row lands again (row 61) plus row 108 `0x00141F w32 0x10000000 neg_masked CLB ess=1`: both landed and
  were corrected exactly (clean=1 exact=1). The generator's "masked" pick does not hold for these two bits on this
  placement - as in the record run, a list-expectation issue. Counting them, 174/174 landed plants corrected.
- No JTAG adjudication possible on prod (no TEST_FREEZE); restore evidence = per-vector injector readback only.
- Verdict vs criterion: PASS on every planted class; the criterion's "NOTLANDED 3" is not met (2), explained above.

**Step 3 results so far.** UART = /dev/ttyUSB1 (FTDI 0403:6010 interface B), psup/uart.log (S3a-S3c),
psup/block/uart.log (S3d).

S3a_boot (11:47-11:56): **PASS.**
- BOOT ver 0x100 gt_hz 333333333 dc_ctrl 0x4600E07F; IMG crc 0xE79CB8F4 ok=1 (crc 303 ms); ARMED hb 100 ms, can_on 1.
  Clock cross-check: ALIVE lines 10000 ms apart on the PS = 9999-10016 ms host -> gt_hz correct.
- A1 dry 60 s: 0 alarms. **(i) idle 300 s POLICY 0: 0 ALARM, 0 recoveries** (ALIVE edges 2929-2930 / 10 s, every
  line; canary 370 passes, m0 f0).
- 3 x req: each ALARM c=REQ -> PCAP crc ok (310-312 ms) -> PCAP rc=0 pcap_ms=21 int_sts 0x50023004 (DMA_DONE+PCFG_DONE)
  -> ENABLE can1=0x00401B01 -> VERIFY ok=1 hb_back 2 ms -> READY, detect->ready 434-437 ms (host 447-499 ms).
- **(iii) after every PCAP reload DEVCFG CTRL = 0x4600E07F (PCAP_PR bit 27 = 0)** and the non-essential plant
  0x401191 w84 was corrected by the scrubber (frame restored, 0 PS alarms): CORR req1/req2/req3 PASS -> ICAP works.
- JTAG attach readback (PS in hold, canary off): **0 differing bits**, rb_compare rc=0.

S3b_dead 0x40160E w78 b7 (11:57): **PASS.** UART `ALARM c=HB hb_quiet_ms=100 edges=782` -> `CAUSE status=0x0F01D809
capf=0x0B068000 sf_src=- live=0x00092600` -> PCAP rc 0 (21 ms) -> VERIFY ok=1 -> READY **detect->ready 468 ms** (host:
alarm seen <= 28 ms after the inject call returned, ready 598 ms). After: pins alive, CTRL 0x8001 (scrubber + canary on),
canary e1 f0 passes 3 -> 6 in 3 s, DEVCFG 0x4600E07F, CORR post_fatal PASS (capfar 0x401193). n_fail 0.
JTAG attach readback: **0 differing bits**.

S3c_blind 0x401408 w17 b21 (11:59): **PASS.** Heartbeat stayed alive (hb_quiet 2 ms); the fabric canary missed twice
(MISS_TIMEOUT, can_miss 2) -> SELF_FAULT -> **IRQ 61**: `ALARM c=IRQ pins=2 irq=1 irq_lead_us=5 pend61=1` (IRQ path
validated: the ISR beat the SF pin poll by 5 us), `CAUSE sf_src=can capf=0x1A068176` -> PCAP rc 0 -> VERIFY ok=1 ->
READY **detect->ready 464 ms** (host: alarm 1465 ms after the plant, ready 2026 ms). After: as S3b, CORR PASS.
JTAG attach readback: **0 differing bits**.

S3d first attempt (12:03, psup/block_fail1_ddr_crash/): **supervisor-harness bug, board recovered, no data.**
psup_boot calls board_up (fpga + ps7_init) while sup.elf from the previous session was still running FROM DDR:
ps7_init re-initialises the DDR controller under the running A9 -> `Cannot read memory if not stopped ... APB AP
transaction error`, DAP wedged; the follow-up attach readback could not run (PREP FAILED). Recovery: `fl.sh run
R1_timeline_recover r119d_test r117_timeline.tcl 9` (board_up's DAP recovery, rst -system) -> init=1, scan alive at
the first sample. Fix (host/psup_lib.tcl): psup_boot halts ARM #0 (`select_arm; stop`) before board_up. Re-run 12:05.

S3d second attempt (12:05-12:07, psup/block_fail2_tcl_verdict/): 5 essential trials ALIVE_HEALED, then the first
sham trial killed the block with a Tcl error in host/psup_trial.tcl (`expr {$healed ? [string toupper $arm]_OK : ...}`:
a bare word in expr). The block ended without `ps_hold`, and psup.sh then took the JTAG attach readback with the PS
ARMED: the freeze stopped the heartbeat -> 2 PS HB alarms -> PCAP reloads DURING the Vivado readback (first PCAP try
rc=6 PCFG_DONE timeout, int_sts 0x00023000, retry rc=0, READY 2081 / 1255 ms) -> rb_compare rc=2 (self-check, the readback
straddled a reconfiguration). Harness-induced, not a scrubber/PS result (no fault planted; those rows are not counted
as false actions of the policy, but they show the PS retry path works: FAIL try=1 rc=6 -> try 2 OK).
Fixes: psup_trial.tcl verdict string built outside expr; psup.sh refuses the readback unless the block log shows
`HOLD for the readback: hold_ack=1` (stops instead).
S3d third attempt (12:08, psup/block_fail3_thumb_con/): psup_boot (with the halt fix) loaded sup.elf but the PS never
started (no UART BOOT, alive 0). D1_diag.log: A9 #0 at pc 0x000FFB24, CPSR 0x40000173 (Thumb, SVC) - the core had been
stopped inside the previous sup.elf (VBAR, SCTLR I/Z, CPSR with IRQs enabled kept) and `dow` + `con` did not give a
clean start. Fix (psup_lib.tcl psup_boot): `rst -processor` (+ stop) before loading (DDR / SLCR / PL untouched) and
`rwr cpsr 0x1D3` (SVC, I/F masked, ARM) after `dow`. Fourth attempt 12:11: BOOT/IMG ok/ARMED, trials running.

S3d block (12:11-12:26, psup/block/, blk.sh -> host/psup.sh N=70 WIN=8000 POLICY 0, canary on, seed 20261127): **PASS.**
| arm | n | verdicts |
|---|---|---|
| essential | 50 | 46 ALIVE_HEALED (scrubber corrected, no PS action), **4 PS_RECOVERED** |
| sham | 10 | 10 SHAM_OK, 0 PS alarms |
| ctrl | 10 | 10 CTRL_OK, 0 PS alarms |
- **PS-recovered k/n = 4/4** (every PS alarm on a fatal plant -> PCAP reload -> VERIFY ok=1 -> READY, frame = pre-image):
  0x40160E w78 b7, 0x401805 w50 b24, 0x401921 w43 b14, 0x40139A w53 b14; all c=HB (hb_quiet 100 ms); UART
  **detect->ready 463 / 470 / 477 / 464 ms** (CRC check of the DDR image ~305-340 ms, PCAP 21 ms, restart + verify
  ~80 ms); host saw the alarm 18-29 ms after its inject call returned. PCAP rc 0 on every load, n_fail 0.
- Plus 65 host-requested fresh-board PCAP reloads (one before each trial): 65/65 READY, 435-437 ms, VERIFY ok=1.
- **False PS actions: 0** (20 sham/ctrl trials + 46 healed essential trials + the 300 s idle of S3a). host_reprog 0
  in every row (the host never reprogrammed after the boot). UART: 796 events, 1 BOOT, **seq gaps 0**.
- **JTAG attach baselines: 5/5 blocks 0 differing bits** (PS_rb_b001..b005; b001-b004 directly after each PS recovery).
- Versus the record S5 (same list, same seed -> same 50 essential bits): 45 ALIVE_HEALED = ALIVE_HEALED, the 4
  PS_RECOVERED = S5 DEAD x2 / BLIND x2 (caught by HB there too). **One discordant bit: 0x4015A1 w55 b17 was BLIND in S5
  (HB alarm at 3.3 s) but ALIVE_HEALED here** (no heartbeat loss, no SF in 8 s, frame restored). Not a missed fatal by
  the PS (pins stayed healthy) - looks like a state/timing-dependent essential bit; worth a targeted repeat.

## End state (12:27)
Board on r119d_test (last configured by the PS's PCAP image of bitstream/r119d_test.bit, crc 0xE79CB8F4), JTAG attach
readback 0 differing bits (PS_rb_b005, 12:26); F1_final_halt.log: A9 #0 stopped (PS supervisor halted while in hold),
CTRL 0x1 (fabric canary off), wd_fires 0, unrec 0, sf 0, init 1, heartbeat pins alive, DEVCFG 0x4600E07F.
/tmp/board.lock removed, no xsdb / hw_server / UART logger left. Nothing committed; docs/ untouched; bitstream/,
builds/ untouched; the Rev. 1.20 Vivado processes not touched.

## Files changed outside this directory (originals kept beside them as *.orig)
- vivado/rb_cycle.sh, vivado/r117_idle.tcl (step 1).
- thesis-extras/board-prep/A_ps_supervisor/host/psup_lib.tcl: psup_attach select_arm; psup_boot halts the core before
  board_up, `rst -processor` before loading, `rwr cpsr 0x1D3` before `con`.
- .../host/psup_trial.tcl: rf_held syncs CTRL (canary bit) before readframe; attach re-enables the canary; hold +
  canary off before the readback; sham/ctrl verdict Tcl error fixed.
- .../host/psup.sh: no JTAG readback unless the block ended in an acknowledged hold.
- sup.c / sup.elf: NOT changed (sup.elf rebuilt once, byte-identical; .orig copies made before the run). No firmware
  bug was found on silicon; all register-level details A_PLAN listed as untested (gt_hz, ICDICFR3 level, DC_CTRL at
  BOOT 0x4600E07F, PCAP_PR return to 0) confirmed.
