/* startup.S - minimal Cortex-A9 start for sup.c (loaded by xsdb `dow`, entry _start, secure SVC, MMU off). */
    .syntax unified
    .arm
    .section .vectors, "ax"
    .align 5
    .global _vectors
_vectors:
    b _start            /* reset */
    b .                 /* undef */
    b .                 /* svc */
    b .                 /* prefetch abort */
    b .                 /* data abort: a hung/erroring GP0 access ends here -> UART stops, host sees it */
    b .
    b irq_entry
    b .                 /* fiq */

    .text
    .global _start
_start:
    cpsid if
    ldr r0, =_vectors
    mcr p15, 0, r0, c12, c0, 0          /* VBAR */
    mrc p15, 0, r0, c1, c0, 0           /* SCTLR: V=0 (VBAR used), I=1, Z=1; MMU/D-cache stay off */
    bic r0, r0, #(1 << 13)
    orr r0, r0, #(1 << 12)
    orr r0, r0, #(1 << 11)
    mcr p15, 0, r0, c1, c0, 0
    isb
    cps #0x12                           /* IRQ mode stack */
    ldr sp, =_irq_stack_top
    cps #0x13                           /* SVC */
    ldr sp, =_stack_top
    ldr r0, =__bss_start
    ldr r1, =__bss_end
    mov r2, #0
1:  cmp r0, r1
    strlo r2, [r0], #4
    blo 1b
    bl main
    b .

irq_entry:
    sub lr, lr, #4
    push {r0-r3, r12, lr}
    bl irq_dispatch
    ldmfd sp!, {r0-r3, r12, pc}^
