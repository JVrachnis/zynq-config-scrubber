# A - PS bare-metal supervisor: the PS recovers, the host only injects and observes

Status 2026-11-26: written and cross-compiled only, NEVER run on silicon. Nothing in the repo changed.

## 1. Files (this directory)
| file | what |
|---|---|
| `sup.c`, `sup_regs.h`, `startup.S`, `lscript.ld`, `Makefile` | bare-metal app, register level, no BSP (no Vitis platform/XSA exists for this design; the Vitis 2025.2 install has no aarch32 gcc, so `/usr/bin/arm-none-eabi-gcc` 15.2 is used). `make` -> `sup.elf` (8.5 KB text, runs from DDR 0x00100000, MMU and D-cache off so PCAP DMA needs no cache maintenance). Driver equivalents (XGpioPs / XScuGic / XDcfg) noted in `sup_regs.h` for a later Vitis port. |
| `bit2pcap.py` | `.bit` -> PCAP image + `.crc` file. **Byte-identical to `bootgen -arch zynq -process_bitstream bin`** (checked on r119d_s4g64; r119d_test differs from bootgen only by bootgen's trailing NOOP, which the script now appends too). |
| `r119d_test.pcap.bin(.crc)`, `r119d_s4g64.pcap.bin(.crc)` | images: crc32 0xE79CB8F4 / 0x1DA9AD06, 2083744 bytes, bit_sha256 9cde1411.. / 9653ebe3.. |
| `host/psup_lib.tcl` | xsdb side: mailbox, hold/unhold, `ps_fresh` (host ASKS the PS for a PCAP reload), `psup_boot` (the only host programming), `psup_attach`; wraps `board_up` so any host reprogram is counted (`host_reprog`) |
| `host/psup_trial.tcl` | three-arm trial loop (5 essential : 1 sham : 1 ctrl per 7 slots, list + seeded shuffle + bitstream-match exactly as `pins_sup.tcl`) |
| `host/psup.sh` | block driver (pd_sup.sh conventions: hrun.sh, `rb_cycle.sh - release` + `rb_compare.py --expect-clean`), UART logger in background |
| `host/uart_log.py` | stdlib UART logger (read-only, host ms timestamps) + `--summary` recovery table (tested on a synthetic log) |

## 2. Behaviour (sup.c)
Main loop (busy poll, ~µs period): EMIO `DATA_2_RO` (0xE000A068) b0 HEARTBEAT / b1 SELF_FAULT; GIC SPI 61 (level, CPU0,
prio 0xA0; ISR masks ID 61 and sets a flag - the source is sticky until the ack).
* alarm **HB**: no HEARTBEAT level change for `hb_timeout_ms` (default 100 = pins.tcl T);
  **SF**: pin 1 on two consecutive reads; **IRQ**: SPI 61 taken. `irq_lead_us` = IRQ vs pin decision (validates the IRQ path).
* on alarm: `ALARM` line from PS-only facts first; then `CAUSE` from the AXI slave (STATUS, CAPFLAGS, CTRL, `sf_src`
  hs/wdu/can with the same tokens as lib.tcl `sf_source`, canary page 0, live word). Policy b0 skips the AXI reads.
* recovery: CRC32 of the DDR image (refuse if != mailbox crc) -> PCAP full load (level shifters 0xA + FCLK resets
  during load; PROG_B pulse, INIT, DMA src|1, dst 0xFFFFFFFF, polled DMA_DONE + PCFG_DONE, error mask
  0x00F4C840 = XDCFG_IXR_ERROR_FLAGS_MASK) -> **DEVCFG CTRL back to the boot value with PCAP_PR = 0** (else the
  ICAP - the scrubber's only config port - stays disabled; the host's board_up does the same with 0x4600E07F) ->
  shifters 0xF, resets off -> CTRL 1/7/1 as board_up -> canary target + enable from the mailbox -> VERIFY:
  both HEARTBEAT levels within 3 s, SF pin 0, STATUS b0, no hs/wdu, canary_fail 0, canary FAR read back.
  3 tries, then FAILED. Storm guard: a 4th alarm within 60 s -> FAILED (no reprogram loop).
* policy b1 = dry run (detect + log, `LATCHED`, no reprogram: the first bring-up step).
* mailbox at 0x0FF00000 (index table in psup_lib.tcl): host writes config + `hold` (maintenance: JTAG readback,
  readframe) + `req` (fresh board by PCAP); PS publishes state / alive counter / counts / last cause.

## 3. UART log grammar (`SUP,<seq>,<t_ms>,<EVENT>{,k=v}`, 115200, ttyUSB1)
BOOT(ver,gt_hz,dc_ctrl) IMG(addr,len,crc,want,ok,crc_ms) ARMED(hb_timeout_ms,policy,can_on,pins) ALIVE(edges/10 s,pins,
n_recov,spurious) HOLD UNHOLD(pins,irq) ALARM(cause,c=HB|SF|IRQ|SF+HB|REQ,pins,hb_quiet_ms,edges,irq,irq_lead_us,pend61)
CAUSE(status,capf,ctrl,sf_src,can0,live,can_last,can_miss) PCAP(crc,img_ok,crc_ms) PCAP(rc,pcap_ms,int_sts,dc_ctrl)
ENABLE(ctrl,status,capf,can1) VERIFY(ok,hb_back_ms,sf_pin,status,capf,can0,t_total_ms) READY(n_recov,
t_detect_to_ready_ms) FAIL(try,rc | why) LATCHED(t_ms). `seq` is contiguous: a gap = lost UART bytes.

## 4. How the bitstream gets into memory
* Test sessions: **once, at session start, by JTAG** (`psup_boot`: host `board_up` programs the PL, then
  `dow -data <img> 0x10000000`, mailbox, `dow sup.elf`, `con`). The PS checks the CRC at BOOT and before every load.
  From then on the host never programs; any host reprogram is counted and voids the block.
* Production path (not built): BOOT.BIN on SD = FSBL + bitstream + sup.elf + the same PCAP image as a datafile
  partition with `[load=0x10000000]`; FSBL configures the PL and places the image, sup.elf takes over. No xilffs.
* Risk: DDR is not ECC on the Zybo; an upset image is refused by the CRC (logged `img_ok=0`, rc 10) and the
  bitstream's own CRC would stop DONE. A second copy as fallback is a 10-line change.

## 5. Adjudication by JTAG readback still works
Block ends after the first PS alarm / MISSED / FALSE_ALARM / HUNG / VOID; the PS is put in `hold` (acknowledged in the
mailbox, `HOLD` on UART), then `rb_cycle.sh <name> - release` (attach: freeze + Vivado readback + thaw, **no
reprogram**) and `rb_compare.py --expect-clean` vs `bitstream/<b>.bit` / `.msk`. A clean readback after a PS
recovery shows that the PCAP image = the golden bitstream and that nothing stayed flipped; the UART/mailbox says
WHO acted (PS reload vs scrubber correction). The next block attaches (`psup_attach`: no programming, `unhold`).
`readframe` before/after each trial also runs under hold. Check after every readback: mailbox `alive` still
moving (hw_server restart must not have stopped the core) - else stop.

## 6. Board plan (r119d_test, canary 0x401B01 w48 b15; board free; ~60 min total)
| step | what | min | PASS | FALSIFIED by |
|---|---|---|---|---|
| A1 | `psup_boot` POLICY=2 (dry), idle 120 s | 4 | BOOT/IMG ok=1/ARMED; 12 ALIVE lines, edges 2700-3100 per 10 s, 0 ALARM; dc_ctrl=0x4600E07F | any ALARM at idle; IMG ok=0 |
| A2 | 5 x `req` (PCAP reload on request) then JTAG rb attach | 6 | 5 READY, VERIFY ok=1, pcap_rc 0, hb_back < 100 ms, can1 FAR = target; rb 0 differing bits | PCAP rc != 0; heartbeat not back (= ICAP not returned); rb dirty |
| A3 | SF/IRQ path: hold, CTRL 0 for 12 s (PE_03 method -> wd_unrecoverable), CTRL 1, unhold | 3 | ALARM c=SF(+IRQ) with irq=1, sf_src=wdu, -> READY; pend61 cleared, ID 61 re-armed (a second run alarms again) | no IRQ while pin=1; sf_src wrong; READY without SF pin 0 |
| A4 | HB path: CTRL b7 TEST_FREEZE without hold | 2 | ALARM c=HB, hb_quiet_ms 100..110, READY | no alarm in 200 ms |
| A5 | `psup.sh` POLICY=0, N=70 (50:10:10), WIN 6 s | 25-35 | every fatal -> PS ALARM -> READY and the following JTAG rb clean; sham+ctrl 0/20 alarms; host_reprog 0; seq gaps 0 | any PS_RECOVER_FAILED / PS_HUNG / FALSE_ALARM / dirty rb after READY / host_reprog > 0 |
| A6 (opt) | same, N=140, other seed | +35 | as A5; compare coverage k/n with pins_sup (same pins -> same detection; only the recovery owner changes) | |
Commands (in a fresh campaign dir D, board free, `export HOUT=$D HBIT=.../bitstream/r119d_test.bit R119_CANARY="0x401B01 48 15"`):
`vivado/hrun.sh A1A2 xsdb host/psup_bringup.tcl part1 <img> sup.elf` -> `rb_cycle.sh A2_rb - release` + rb_compare ->
`hrun.sh A3A4 xsdb host/psup_bringup.tcl part2 <img> sup.elf` -> rb -> `host/psup.sh $D r119d_test` (copy the list into $D first;
its first block boots again = a fresh session). UART logger: `host/uart_log.py /dev/ttyUSB1 $D/uart.log &` for A1-A4.
Estimate per trial ~9 s (6 s window + PCAP fresh ~0.3 s + two held readframes + host polling); +1.5 min per JTAG rb.
Report: detect->ready (median/max), pcap_ms, irq_lead_us, causes, coverage with Clopper-Pearson.

## 7. Known limits (say them in the thesis)
* A broken PL AXI slave can hang the core on the CAUSE reads (no GP0 timeout on Zynq): seen as UART stopping after
  ALARM; POLICY b0 avoids it at the price of no cause. A PS watchdog (SWDT) restart path is not implemented.
* The PS itself is unprotected (its own upset, DDR image); the host watches `alive` only as an observer.
* BLIND faults with a live heartbeat are detected only via the fabric canary's SELF_FAULT - run with the canary ON.
* Untested register details to confirm on the first run: global-timer rate (BOOT gt_hz vs host clock over
  ALIVE spacing), ICDICFR3 level setting, the DC_CTRL value at BOOT.
