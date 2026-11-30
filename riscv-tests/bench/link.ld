OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY { ram (rwx) : ORIGIN = 0x80000000, LENGTH = 2M }

SECTIONS
{
  .text.init : { *(.text.init) } > ram
  . = ALIGN(16);
  .tohost : { *(.tohost) } > ram
  . = ALIGN(16);
  .text : { *(.text .text.*) } > ram
  .rodata : { *(.rodata .rodata.*) } > ram
  .data : { *(.data .data.*) } > ram
  .sdata : {
    __global_pointer$ = . + 0x800;
    *(.srodata .srodata.*)
    *(.sdata .sdata.*)
  } > ram
  .bss (NOLOAD) : {
    *(.sbss .sbss.*)
    *(.bss .bss.*)
    *(COMMON)
  } > ram
  _end = .;
  __stack_top = ORIGIN(ram) + LENGTH(ram) - 16;
}

