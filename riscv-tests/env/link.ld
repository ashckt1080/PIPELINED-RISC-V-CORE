OUTPUT_ARCH("riscv")
ENTRY(_start)

SECTIONS
{
  . = 0x80000000;
  .text.init : { *(.text.init) }
  . = ALIGN(16);
  .tohost : { *(.tohost) }
  . = ALIGN(16);
  .text : { *(.text .text.*) }
  . = ALIGN(16);
  .data : { *(.data .data.*) }
  .sdata : { *(.sdata .sdata.*) }
  .bss : { *(.sbss .sbss.*) *(.bss .bss.*) *(COMMON) }
  _end = .;
}

