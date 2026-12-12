/* link.ld — linker script for riscv-tests on rv32wolf (code at address 0, spec 15) */
OUTPUT_ARCH("riscv")
ENTRY(_start)

SECTIONS
{
  . = 0x00000000;
  .text.init : { *(.text.init) }
  .text      : { *(.text .text.*) }
  . = ALIGN(0x1000);
  .data      : { *(.data .data.*) *(.sdata .sdata.*) *(.rodata .rodata.*) *(.srodata .srodata.*) }
  .bss       : { *(.bss .bss.*) *(.sbss .sbss.*) }
  _end = .;
}
