/* sup.c - PS bare-metal supervisor for the configuration-memory scrubber (Rev. 1.19d, Zybo Z7-10).
 *
 * Watches the two EMIO pins (HEARTBEAT = pass_count(0), SELF_FAULT) and GIC SPI 61 (IRQ_F2P[0] = SELF_FAULT),
 * and on an alarm: logs the cause (pins, STATUS, CAPFLAGS, sf source, canary page 0, live word), reprograms
 * the whole PL through PCAP from a bitstream image held in DDR, hands the config port back to ICAP, restarts
 * the scrubber exactly as lib.tcl board_up does, re-loads the fabric canary, and verifies that the heartbeat
 * resumes and SELF_FAULT is 0. The host only injects and observes (UART log + mailbox + JTAG readback).
 *
 * Log line grammar (UART1 115200 8N1, one line per event, CRLF):
 *     SUP,<seq>,<t_ms>,<EVENT>{,key=value}
 * EVENTs: BOOT IMG ARMED ALIVE HOLD UNHOLD ALARM CAUSE PCAP ENABLE VERIFY READY FAIL LATCHED
 * Keys are stable; values are decimal unless prefixed 0x. See A_PLAN.md section 3 for the full table.
 *
 * Build: make (arm-none-eabi-gcc, -mcpu=cortex-a9, runs from DDR, MMU and D-cache off: DMA coherence is trivial).
 * Start: host/psup_session.tcl (ps7_init + fpga by xsdb ONCE at session start, image + mailbox + ELF, con). */
#include <stdint.h>
#include "sup_regs.h"

#define MBOX_ADDR   0x0FF00000u
#define MBOX_MAGIC  0x5355504Du           /* "SUPM": host has filled the config part */
#define GT_HZ       333333333u            /* PERIPHCLK; reported at BOOT so the host can cross-check */

typedef struct {                          /* host writes [0..10] before `con`; PS owns the rest */
  uint32_t magic, img_addr, img_len, img_crc;
  uint32_t can_far, can_word, can_bit, can_on;
  uint32_t hb_timeout_ms;                 /* default 100 (= pins.tcl T) */
  uint32_t policy;                        /* b0 no AXI cause reads  b1 dry run (detect+log, no reprogram) */
  volatile uint32_t hold;                 /* host: 1 = maintenance hold (JTAG readback / readframe): no alarms */
  volatile uint32_t hold_ack, state, alive, n_alarm, n_recov, n_fail;
  volatile uint32_t last_cause, last_detect_ms, last_ready_ms, last_status, last_capf, seq, ver;
  volatile uint32_t req;                  /* host: 1 = reprogram now (fresh board per trial, PS does it); PS clears */
} mbox_t;
#define MB ((mbox_t *)MBOX_ADDR)
enum { ST_BOOT = 0, ST_ARMED = 1, ST_ALARM = 2, ST_PCAP = 3, ST_VERIFY = 4, ST_HOLD = 5, ST_FAILED = 6, ST_LATCHED = 7 };
#define CAUSE_HB  1u
#define CAUSE_SF  2u
#define CAUSE_IRQ 4u
#define CAUSE_REQ 8u                    /* host-requested fresh board: not an alarm, not counted in n_alarm */
#define POL_NO_AXI 1u
#define POL_DRY    2u
#define SUP_VERSION 0x0100u

/* ---------------- time ---------------- */
static uint64_t gt_now(void) { uint32_t h, l;
  do { h = REG(GT_HI); l = REG(GT_LO); } while (h != REG(GT_HI));
  return ((uint64_t)h << 32) | l; }
static uint32_t now_us(void) { return (uint32_t)(gt_now() / (GT_HZ / 1000000u)); }
static uint32_t now_ms(void) { return (uint32_t)(gt_now() / (GT_HZ / 1000u)); }
static void delay_us(uint32_t us) { uint64_t e = gt_now() + (uint64_t)us * (GT_HZ / 1000000u); while (gt_now() < e) { } }

/* ---------------- UART log ---------------- */
static void uputc(char c) { while (REG(UART_SR) & 0x10u) { } REG(UART_FIFO) = (uint8_t)c; }
static void ups(const char *s) { while (*s) uputc(*s++); }
static void udec(uint32_t v) { char b[11]; int i = 0; do { b[i++] = (char)('0' + v % 10u); v /= 10u; } while (v); while (i) uputc(b[--i]); }
static void uhex(uint32_t v) { ups("0x"); for (int s = 28; s >= 0; s -= 4) uputc("0123456789ABCDEF"[(v >> s) & 0xFu]); }
static void lbeg(const char *ev) { ups("SUP,"); udec(++MB->seq); uputc(','); udec(now_ms()); uputc(','); ups(ev); }
static void kd(const char *k, uint32_t v) { uputc(','); ups(k); uputc('='); udec(v); }
static void kx(const char *k, uint32_t v) { uputc(','); ups(k); uputc('='); uhex(v); }
static void ks(const char *k, const char *v) { uputc(','); ups(k); uputc('='); ups(v); }
static void lend(void) { ups("\r\n"); }

/* ---------------- CRC32 (IEEE, = zlib.crc32; table-driven, word reads: D-side is uncached) ---------------- */
static uint32_t crc_tab[256];
static uint32_t crc32(const uint8_t *p, uint32_t n) { uint32_t c = 0xFFFFFFFFu;
  if (!crc_tab[1]) for (uint32_t i = 0; i < 256u; i++) { uint32_t r = i; for (int k = 0; k < 8; k++) r = (r >> 1) ^ (0xEDB88320u & (0u - (r & 1u))); crc_tab[i] = r; }
  const volatile uint32_t *w = (const volatile uint32_t *)p;
  for (uint32_t i = 0; i < n / 4u; i++) { uint32_t v = w[i];
    for (int b = 0; b < 4; b++) { c = crc_tab[(c ^ v) & 0xFFu] ^ (c >> 8); v >>= 8; } }
  return ~c; }

/* ---------------- pins ---------------- */
static inline uint32_t pins(void) { return REG(GPIO_DATA2_RO) & 3u; }

/* ---------------- GIC: SPI 61 = IRQ_F2P[0] = SELF_FAULT (level high, sticky until ack) ---------------- */
static volatile uint32_t irq_flag, irq_t_us, irq_spurious;
void irq_dispatch(void) {                 /* called from startup.S IRQ vector */
  uint32_t ack = REG(ICCIAR), id = ack & 0x3FFu;
  if (id == IRQ_SF) { REG(ICDICER1) = IRQ_SF_BIT;   /* level + sticky: mask it, main loop recovers */
    if (!irq_flag) irq_t_us = now_us();
    irq_flag = 1;
  } else if (id != 1023u) irq_spurious++;
  if (id != 1023u) REG(ICCEOIR) = ack; }
static void gic_init(void) {
  REG(ICDDCR) = 0; REG(ICCICR) = 0;
  REG8(ICDIPR_B(IRQ_SF)) = 0xA0; REG8(ICDIPTR_B(IRQ_SF)) = 0x01;          /* CPU0 */
  REG(ICDICFR3) &= ~(2u << ((IRQ_SF - 48u) * 2u));                         /* level sensitive */
  REG(ICDICPR1) = IRQ_SF_BIT; REG(ICCPMR) = 0xF0; REG(ICDDCR) = 1; REG(ICCICR) = 1; }
static void irq_arm(void) { irq_flag = 0; REG(ICDICPR1) = IRQ_SF_BIT; REG(ICDISER1) = IRQ_SF_BIT; }
static inline void cpu_irq_on(void) { __asm__ volatile("cpsie i" ::: "memory"); }

/* ---------------- scrubber AXI helpers (only when the PL is configured and not in hold) ---------------- */
static uint32_t ctrl_base = CTRL_EN;
static uint32_t dbg_sel(uint32_t sel) { uint32_t c = REG(SCR_CTRL); REG(SCR_CTRL) = (c & ~0x33700u) | sel;
  uint32_t v = REG(SCR_DBG); REG(SCR_CTRL) = c; return v; }
static uint32_t canpage(uint32_t n) { return dbg_sel(CTRL_CAN_PAGE | (n << 8)); }
static uint32_t live_word(void) { return dbg_sel(CTRL_LIVE_SEL); }
static void sf_src(uint32_t capf, uint32_t can0, char *o) {  /* same tokens as lib.tcl sf_source */
  int n = 0; const char *t[3] = { "hs", "wdu", "can" }; uint32_t m[3] = { capf & CAPF_HS, capf & CAPF_WDU, MB->can_on ? (can0 & CAN0_FAIL) : 0 };
  for (int i = 0; i < 3; i++) if (m[i]) { if (n) o[n++] = '+'; for (const char *s = t[i]; *s; ) o[n++] = *s++; }
  if (!n) o[n++] = '-';
  o[n] = 0; }

/* ---------------- heartbeat monitor ---------------- */
typedef struct { uint32_t last, t_change_us, edges, sf_cnt; } hb_t;
static void hb_reset(hb_t *h) { h->last = pins() & 1u; h->t_change_us = now_us(); h->edges = 0; h->sf_cnt = 0; }
/* returns cause bits: HB = no level change for hb_timeout_ms; SF = SELF_FAULT pin 1 on two consecutive reads */
static uint32_t hb_poll(hb_t *h) { uint32_t p = pins(), t = now_us(), c = 0;
  if ((p & 1u) != h->last) { h->last = p & 1u; h->t_change_us = t; h->edges++; }
  else if (t - h->t_change_us > MB->hb_timeout_ms * 1000u) c |= CAUSE_HB;
  if (p & 2u) { if (++h->sf_cnt >= 2) c |= CAUSE_SF; } else h->sf_cnt = 0;
  if (irq_flag) c |= CAUSE_IRQ;
  return c; }
/* both HEARTBEAT levels within ms, SELF_FAULT 0 at the end; returns ms to alive or 0xFFFFFFFF */
static uint32_t hb_wait_alive(uint32_t ms) { uint32_t t0 = now_us(), seen = 0;
  while (now_us() - t0 < ms * 1000u) { seen |= 1u << (pins() & 1u); if (seen == 3u) return (now_us() - t0) / 1000u; }
  return 0xFFFFFFFFu; }

/* ---------------- PCAP full reconfiguration (UG585 6.4.2 / FSBL pcap.c, polled) ----------------
 * rc: 0 ok, 1 INIT low timeout, 2 INIT high timeout, 3 DMA queue full, 4 DMA error, 5 DMA timeout, 6 DONE timeout
 * No access to the PL AXI slave from here until scr_start(): a GP0 access to an unconfigured PL hangs the core. */
static uint32_t pcap_sts, dc_ctrl_boot = DC_CTRL_HOSTVAL;
static int pcap_load(uint32_t addr, uint32_t bytes) {
  uint32_t t;
  REG(SLCR_UNLOCK) = 0xDF0D; REG(SLCR_LVL_SHFT) = 0xA; REG(SLCR_FPGA_RST) = 0xF; REG(SLCR_LOCK) = 0x767B;
  REG(DC_UNLOCK) = 0x757BDF0D;
  REG(DC_CTRL) |= DC_CTRL_PCAP_PR | DC_CTRL_PCAP_MODE;
  REG(DC_MCTRL) &= ~DC_MCTRL_LPBK;
  REG(DC_INT_STS) = 0xFFFFFFFFu;
  REG(DC_CTRL) |= DC_CTRL_PROG_B; REG(DC_CTRL) &= ~DC_CTRL_PROG_B;               /* clear the configuration */
  for (t = now_us(); REG(DC_STATUS) & DC_ST_PCFG_INIT; ) if (now_us() - t > 100000u) return 1;
  REG(DC_CTRL) |= DC_CTRL_PROG_B;
  for (t = now_us(); !(REG(DC_STATUS) & DC_ST_PCFG_INIT); ) if (now_us() - t > 100000u) return 2;
  REG(DC_INT_STS) = 0xFFFFFFFFu;
  if (REG(DC_STATUS) & DC_ST_DMA_Q_F) return 3;
  REG(DC_DMA_SRC) = addr | DC_LAST_XFER; REG(DC_DMA_DST) = 0xFFFFFFFFu;
  REG(DC_DMA_SLEN) = bytes / 4u; REG(DC_DMA_DLEN) = 0;                           /* XDcfg_Transfer: dest len 0 */
  for (t = now_us(); !((pcap_sts = REG(DC_INT_STS)) & DC_IXR_DMA_DONE); ) {
    if (pcap_sts & DC_IXR_ERRORS) return 4;
    if (now_us() - t > 2000000u) return 5; }
  for (t = now_us(); !((pcap_sts = REG(DC_INT_STS)) & DC_IXR_PCFG_DONE); ) if (now_us() - t > 500000u) return 6;
  return 0; }
/* after DONE: config port back to ICAP (PCAP_PR = 0, the value board_up writes), level shifters on, resets off */
static void pl_release(void) {
  REG(DC_CTRL) = (dc_ctrl_boot & ~DC_CTRL_PCAP_PR) | DC_CTRL_PROG_B;   /* as the host left it (expected 0x4600E07F) */
  REG(SLCR_UNLOCK) = 0xDF0D; REG(SLCR_LVL_SHFT) = 0xF; REG(SLCR_FPGA_RST) = 0x0; REG(SLCR_LOCK) = 0x767B; }
/* scrubber start, identical to lib.tcl board_up: CTRL 1, 4 ms, 7, 60 ms, 1 (the 1500 ms settle is replaced by
 * the heartbeat wait in recover()) */
static void scr_start(void) { REG(SCR_CTRL) = 0x1; delay_us(4000); REG(SCR_CTRL) = 0x7; delay_us(60000); REG(SCR_CTRL) = 0x1; ctrl_base = 0x1; }
/* lib.tcl `canary target` + `canary on`; returns canary page 1 (target readback) */
static uint32_t canary_load(void) {
  if (!MB->can_on) return 0;
  REG(SCR_FAR) = MB->can_far; REG(SCR_WORD) = MB->can_word | (MB->can_bit << 8);
  REG(SCR_CTRL) = ctrl_base | CTRL_CAN_LOAD; delay_us(2000); REG(SCR_CTRL) = ctrl_base;
  uint32_t p1 = canpage(1);
  ctrl_base |= CTRL_CAN_EN; REG(SCR_CTRL) = ctrl_base;
  return p1; }

/* ---------------- recovery ---------------- */
static uint32_t img_check(void) { return crc32((const uint8_t *)(uintptr_t)MB->img_addr, MB->img_len); }
/* one PCAP reprogram + restart + verify. Returns 0 = healthy again. t0 = detection time (ms). */
static int recover(uint32_t t0) {
  uint32_t ts = now_us(), crc = img_check(), tcrc = now_us() - ts;
  MB->state = ST_PCAP;
  lbeg("PCAP"); kx("crc", crc); kd("img_ok", crc == MB->img_crc); kd("crc_ms", tcrc / 1000u); lend();
  if (crc != MB->img_crc) return 10;                         /* never load a corrupted image */
  ts = now_us(); int rc = pcap_load(MB->img_addr, MB->img_len); uint32_t tp = now_us() - ts;
  if (!rc) pl_release();
  lbeg("PCAP"); kd("rc", (uint32_t)rc); kd("pcap_ms", tp / 1000u); kx("int_sts", pcap_sts); kx("dc_ctrl", REG(DC_CTRL)); lend();
  if (rc) return rc;
  MB->state = ST_VERIFY;
  delay_us(10000);                                           /* PL clocks / resets settle before the first GP0 access */
  scr_start();
  uint32_t p1 = canary_load();
  lbeg("ENABLE"); kx("ctrl", REG(SCR_CTRL)); kx("status", REG(SCR_STATUS)); kx("capf", REG(SCR_CAPF)); kx("can1", p1); lend();
  uint32_t hb = hb_wait_alive(3000);
  uint32_t p = pins(), st = REG(SCR_STATUS), cf = REG(SCR_CAPF), c0 = MB->can_on ? canpage(0) : 0;
  int ok = hb != 0xFFFFFFFFu && !(p & 2u) && (st & 1u) && !(cf & (CAPF_HS | CAPF_WDU)) && !(c0 & CAN0_FAIL);
  if (MB->can_on && ok) { if (((p1 & 0x3FFFFFFu) != MB->can_far)) ok = 0; }
  lbeg("VERIFY"); kd("ok", (uint32_t)ok); kd("hb_back_ms", hb); kd("sf_pin", (p >> 1) & 1u); kx("status", st); kx("capf", cf);
  kx("can0", c0); kd("t_total_ms", now_ms() - t0); lend();
  return ok ? 0 : 20; }

static void handle_alarm(uint32_t cause, hb_t *h) {
  uint32_t t0 = now_ms(), p = pins(), tirq = irq_flag ? irq_t_us : 0, tus = now_us();
  MB->state = ST_ALARM; if (cause != CAUSE_REQ) MB->n_alarm++; MB->last_cause = cause; MB->last_detect_ms = t0;
  /* PS-only facts first (always safe), then the AXI reads (can hang the core if the PL slave is broken) */
  lbeg("ALARM"); kd("cause", cause); ks("c", cause == CAUSE_REQ ? "REQ" : cause & CAUSE_SF ? (cause & CAUSE_HB ? "SF+HB" : "SF") : (cause & CAUSE_HB ? "HB" : "IRQ"));
  kd("pins", p); kd("hb_quiet_ms", (tus - h->t_change_us) / 1000u); kd("edges", h->edges);
  kd("irq", irq_flag); kd("irq_lead_us", tirq ? tus - tirq : 0); kd("pend61", (REG(ICDISPR1) >> 29) & 1u); lend();
  if (!(MB->policy & POL_NO_AXI)) {
    uint32_t st = REG(SCR_STATUS), cf = REG(SCR_CAPF), ct = REG(SCR_CTRL), c0 = canpage(0), lv = live_word(); char s[16];
    sf_src(cf, c0, s); MB->last_status = st; MB->last_capf = cf;
    lbeg("CAUSE"); kx("status", st); kx("capf", cf); kx("ctrl", ct); ks("sf_src", s); kx("can0", c0); kx("live", lv);
    kd("can_last", (c0 >> 12) & 0xFu); kd("can_miss", (c0 >> 8) & 0xFu); lend(); }
  if ((MB->policy & POL_DRY) && cause != CAUSE_REQ) { MB->state = ST_LATCHED; lbeg("LATCHED"); kd("t_ms", now_ms() - t0); lend(); return; }
  int rc = 1;
  for (int k = 0; k < 3 && rc; k++) { rc = recover(t0); if (rc) { MB->n_fail++; lbeg("FAIL"); kd("try", (uint32_t)k + 1u); kd("rc", (uint32_t)rc); lend(); } }
  if (rc) { MB->state = ST_FAILED; return; }
  REG(GPIO_INTSTS2) = 3u; irq_arm(); hb_reset(h);
  MB->n_recov++; MB->last_ready_ms = now_ms(); MB->state = ST_ARMED;
  lbeg("READY"); kd("n_recov", MB->n_recov); kd("t_detect_to_ready_ms", MB->last_ready_ms - t0); lend(); }

/* ---------------- main loop ---------------- */
int main(void) {
  hb_t h; uint32_t t_alive, recent[4] = { 0 }, ri = 0;
  REG(GT_CTRL) |= 1u; dc_ctrl_boot = REG(DC_CTRL);
  MB->ver = SUP_VERSION; MB->seq = 0; MB->state = ST_BOOT; MB->hold_ack = 0; MB->req = 0; MB->n_alarm = MB->n_recov = MB->n_fail = 0;
  lbeg("BOOT"); kx("ver", SUP_VERSION); kd("gt_hz", GT_HZ); kx("mbox", MBOX_ADDR); kx("magic", MB->magic); kx("dc_ctrl", REG(DC_CTRL)); lend();
  if (MB->magic != MBOX_MAGIC || !MB->img_len || (MB->img_len & 3u)) { lbeg("FAIL"); ks("why", "mailbox"); lend(); MB->state = ST_FAILED; for (;;) { } }
  if (!MB->hb_timeout_ms) MB->hb_timeout_ms = 100;
  uint32_t ts = now_us(), crc = img_check();
  lbeg("IMG"); kx("addr", MB->img_addr); kd("len", MB->img_len); kx("crc", crc); kx("want", MB->img_crc); kd("ok", crc == MB->img_crc);
  kd("crc_ms", (now_us() - ts) / 1000u); lend();
  if (crc != MB->img_crc) { MB->state = ST_FAILED; for (;;) { } }
  /* GPIO clock + EMIO edge latch exactly as pins.tcl pins_init; GIC for SPI 61 */
  REG(SLCR_UNLOCK) = 0xDF0D; REG(SLCR_APER_CLK) |= 0x400000u; REG(SLCR_LOCK) = 0x767B;
  REG(GPIO_INTDIS2) = 3u; REG(GPIO_INTTYPE2) |= 1u; REG(GPIO_INTANY2) |= 1u; REG(GPIO_INTSTS2) = 3u;
  gic_init(); irq_arm(); cpu_irq_on();
  ctrl_base = REG(SCR_CTRL) & (CTRL_EN | CTRL_CAN_EN);       /* PL was configured by the host at session start */
  hb_reset(&h); MB->state = ST_ARMED; t_alive = now_ms();
  lbeg("ARMED"); kd("hb_timeout_ms", MB->hb_timeout_ms); kx("policy", MB->policy); kd("can_on", MB->can_on); kd("pins", pins()); lend();
  for (;;) {
    MB->alive++;
    if (MB->hold) {                                          /* host maintenance window (JTAG readback / readframe) */
      if (!MB->hold_ack) { MB->hold_ack = 1; MB->state = ST_HOLD; lbeg("HOLD"); lend(); }
      continue; }
    if (MB->hold_ack) {                                      /* leaving hold: fresh reference, latched IRQ honoured */
      MB->hold_ack = 0; MB->state = ST_ARMED; hb_reset(&h); lbeg("UNHOLD"); kd("pins", pins()); kd("irq", irq_flag); lend(); }
    if (MB->req) { MB->req = 0; handle_alarm(CAUSE_REQ, &h); t_alive = now_ms(); continue; }   /* also the way out of LATCHED / FAILED */
    if (MB->state == ST_FAILED || MB->state == ST_LATCHED) continue;
    uint32_t c = hb_poll(&h);
    if (c) {
      uint32_t t = now_ms();                                 /* storm guard: 4 recoveries in 60 s -> stop reprogramming */
      if (recent[ri & 3u] && t - recent[ri & 3u] < 60000u) { MB->state = ST_FAILED; lbeg("FAIL"); ks("why", "realarm_4_in_60s"); kd("cause", c); lend(); continue; }
      recent[ri++ & 3u] = t;
      handle_alarm(c, &h); t_alive = now_ms(); continue; }
    if (now_ms() - t_alive >= 10000u) { t_alive = now_ms();
      lbeg("ALIVE"); kd("edges", h.edges); kd("pins", pins()); kd("n_recov", MB->n_recov); kd("spurious", irq_spurious); lend(); h.edges = 0; }
  }
}
