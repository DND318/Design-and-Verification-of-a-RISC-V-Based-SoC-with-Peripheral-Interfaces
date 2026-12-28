/* Firmware memory layout: everything in the 16 KB SRAM at 0x0000_0000 */
OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY
{
  SRAM (rwx) : ORIGIN = 0x00000000, LENGTH = 16K
}

SECTIONS
{
  .text : {
    KEEP(*(.text.start))
    *(.text .text.*)
  } > SRAM

  .rodata : { *(.rodata .rodata.* .srodata .srodata.*) } > SRAM

  .data : {
    . = ALIGN(4);
    *(.data .data.* .sdata .sdata.*)
  } > SRAM

  .bss (NOLOAD) : {
    . = ALIGN(4);
    _bss_start = .;
    *(.bss .bss.* .sbss .sbss.* COMMON)
    . = ALIGN(4);
    _bss_end = .;
  } > SRAM

  _stack_top = ORIGIN(SRAM) + LENGTH(SRAM);

  _stack_reserve = DEFINED(__stack_reserve) ? __stack_reserve : 1024;
  ASSERT(_bss_end <= _stack_top - _stack_reserve, "program leaves less stack than its reserve")
}
