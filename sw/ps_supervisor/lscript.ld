/* sup.elf in DDR at 1 MiB (below: OCM / boot area). Image at 0x10000000 (~2 MiB), mailbox at 0x0FF00000. */
ENTRY(_start)
MEMORY { DDR (rwx) : ORIGIN = 0x00100000, LENGTH = 0x00F00000 }
SECTIONS {
  .text : { KEEP(*(.vectors)) *(.text*) *(.rodata*) } > DDR
  .data : { *(.data*) } > DDR
  .bss (NOLOAD) : { . = ALIGN(4); __bss_start = .; *(.bss*) *(COMMON) . = ALIGN(4); __bss_end = .; } > DDR
  . = ALIGN(16); . += 0x4000; _stack_top = .;
  . += 0x1000; _irq_stack_top = .;
}
