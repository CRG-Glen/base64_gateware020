/* Link script for AmigaOS hunk executables (see tools/elf2hunk.py).
   Each output section gets its own base address so elf2hunk can tell
   which hunk a relocation points to. Put data the custom chips read
   (copper lists, bitplanes, samples) in .datachip / .bsschip with the
   CHIP / CHIPBSS macros from src/os/os.h. */
ENTRY(_start)
SECTIONS
{
  .text 0x00000000 : { *(.text.start) *(.text .text.*) }
  .data 0x10000000 : { *(.rodata .rodata.*) *(.data .data.*) }
  .bss  0x20000000 (NOLOAD) : { *(.bss .bss.*) *(COMMON) }
  .datachip 0x30000000 : { *(.datachip .datachip.*) }
  .bsschip  0x40000000 (NOLOAD) : { *(.bsschip .bsschip.*) }
  /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) *(.gnu*) }
}
