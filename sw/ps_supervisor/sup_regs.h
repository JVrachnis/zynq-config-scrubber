/* sup_regs.h - register map used by the PS bare-metal supervisor (Zynq-7000, xc7z010, Zybo Z7-10).
 * Register-level on purpose: no BSP / xparameters needed (no Vitis platform exists for this design yet).
 * Driver equivalents (if the app is later moved into a Vitis platform built from the XSA):
 *   EMIO pins   -> XGpioPs_ReadPin(&gpio, 54 + n)  (EMIO pin n = GPIO 54+n, bank 2)   DATA_2_RO below
 *   IRQ 61      -> XScuGic_Connect(&gic, 61, h, 0); XScuGic_SetPriorityTriggerType(&gic, 61, 0xA0, 0x1 level)
 *   PCAP        -> XDcfg_Transfer(&dcfg, img, words, (u8*)XDCFG_DMA_INVALID_ADDRESS, 0, XDCFG_NON_SECURE_PCAP_WRITE)
 * Values checked against: lib.tcl / pins.tcl / pe_irq2.tcl (repo), xdevcfg_hw.h (embeddedsw devcfg_v3_9), UG585. */
#ifndef SUP_REGS_H
#define SUP_REGS_H
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define REG8(a) (*(volatile uint8_t *)(uintptr_t)(a))

/* --- scrubber AXI slave (lib.tcl header) --- */
#define SCR_BASE      0x43C00000u
#define SCR_FAR       (SCR_BASE + 0x00)
#define SCR_WORD      (SCR_BASE + 0x04)
#define SCR_CTRL      (SCR_BASE + 0x0C)   /* b0 enable b1 start b2 reset b14 SELF_FAULT ack (level: 1 then 0)
                                             b15 canary enable b16 canary target load b17 canary page [9:8] */
#define SCR_STATUS    (SCR_BASE + 0x10)   /* b0 synced b1 busy b4 ICAP_FREE [15:8] scan counter b16 init */
#define SCR_CAPF      (SCR_BASE + 0x14)   /* b1 capture held b3 hit-storm b14 wd_unrecoverable [18:15] sweeps */
#define SCR_DBG       (SCR_BASE + 0x1C)   /* debug word (CTRL[10:8] select) / canary pages */
#define CTRL_EN       0x1u
#define CTRL_SF_ACK   0x4000u
#define CTRL_CAN_EN   0x8000u
#define CTRL_CAN_LOAD 0x10000u
#define CTRL_CAN_PAGE 0x20000u
#define CTRL_LIVE_SEL 0x1200u             /* lib.tcl proc live */
#define CAPF_HS       0x8u
#define CAPF_WDU      0x4000u
#define CAN0_FAIL     0x10u

/* --- PS GPIO bank 2 = EMIO (pins.tcl) --- */
#define GPIO_DATA2_RO 0xE000A068u          /* b0 HEARTBEAT b1 SELF_FAULT */
#define GPIO_INTDIS2  0xE000A294u
#define GPIO_INTSTS2  0xE000A298u
#define GPIO_INTTYPE2 0xE000A29Cu
#define GPIO_INTANY2  0xE000A2A4u

/* --- SLCR --- */
#define SLCR_UNLOCK   0xF8000008u          /* 0xDF0D */
#define SLCR_LOCK     0xF8000004u          /* 0x767B */
#define SLCR_APER_CLK 0xF800012Cu          /* b22 GPIO clock */
#define SLCR_FPGA_RST 0xF8000240u          /* FPGA_RST_CTRL [3:0], 1 = asserted */
#define SLCR_LVL_SHFT 0xF8000900u          /* 0xA = PS->PL only (during config), 0xF = both */

/* --- DEVCFG / PCAP (xdevcfg_hw.h) --- */
#define DC_CTRL       0xF8007000u
#define DC_INT_STS    0xF800700Cu
#define DC_STATUS     0xF8007014u
#define DC_DMA_SRC    0xF8007018u
#define DC_DMA_DST    0xF800701Cu
#define DC_DMA_SLEN   0xF8007020u
#define DC_DMA_DLEN   0xF8007024u
#define DC_UNLOCK     0xF8007034u          /* 0x757BDF0D */
#define DC_MCTRL      0xF8007080u
#define DC_CTRL_PROG_B    0x40000000u
#define DC_CTRL_PCAP_PR   0x08000000u      /* 1 = PCAP owns config, 0 = ICAP: the scrubber NEEDS 0 afterwards */
#define DC_CTRL_PCAP_MODE 0x04000000u
#define DC_CTRL_HOSTVAL   0x4600E07Fu      /* exactly what lib.tcl board_up writes after programming */
#define DC_IXR_DMA_DONE   0x00002000u
#define DC_IXR_PCFG_DONE  0x00000004u
#define DC_IXR_ERRORS     0x00F4C840u      /* XDCFG_IXR_ERROR_FLAGS_MASK */
#define DC_ST_PCFG_INIT   0x00000010u
#define DC_ST_DMA_Q_F     0x80000000u
#define DC_MCTRL_LPBK     0x00000010u
#define DC_LAST_XFER      0x1u             /* src addr LSBs 01 = last DMA of the transfer (FSBL pcap.c) */

/* --- A9 private peripherals --- */
#define GT_LO         0xF8F00200u          /* global timer: PERIPHCLK = 333.333 MHz with this ps7_init */
#define GT_HI         0xF8F00204u
#define GT_CTRL       0xF8F00208u
#define ICCICR        0xF8F00100u
#define ICCPMR        0xF8F00104u
#define ICCIAR        0xF8F0010Cu
#define ICCEOIR       0xF8F00110u
#define ICDDCR        0xF8F01000u
#define ICDISER1      0xF8F01104u          /* b29 = ID 61 (pe_irq2.tcl) */
#define ICDICER1      0xF8F01184u
#define ICDISPR1      0xF8F01204u
#define ICDICPR1      0xF8F01284u
#define ICDIPR_B(id)  (0xF8F01400u + (id))
#define ICDIPTR_B(id) (0xF8F01800u + (id))
#define ICDICFR3      0xF8F01C0Cu          /* IDs 48..63; bit 2n+1 = 0 -> level */
#define IRQ_SF        61u
#define IRQ_SF_BIT    (1u << 29)

/* --- UART1 (Zybo USB-UART), 115200 8N1 from ps7_init --- */
#define UART_SR       0xE000102Cu          /* b4 TX FIFO full */
#define UART_FIFO     0xE0001030u
#endif
