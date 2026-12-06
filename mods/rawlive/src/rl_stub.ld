/* RawLive av-cam stub blob: entry at +0, code and constants only, must end before +0xC80. */
ENTRY(rl_entry)
SECTIONS {
  . = 0;
  .text : { *(.text.entry) *(.text*) *(.rodata*) }
  /DISCARD/ : { *(.data*) *(.bss*) *(.ARM.exidx*) *(.ARM.attributes) *(.comment) *(.note*) }
  ASSERT(SIZEOF(.text) <= 0xC80, "stub larger than RL_SH_OFF")
}
