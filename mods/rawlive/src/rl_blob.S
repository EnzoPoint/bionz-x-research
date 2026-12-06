/* The av-cam stub (out/rl_stub.bin, built from rl_stub_entry.S + rl_stub.c), embedded as data:
 * named with --data-symbol so the SMOD v2 packer never relocates its bytes. */
.section .rodata.rl_blob,"a",%progbits
.balign 4
.global rl_stub_blob
.hidden rl_stub_blob
rl_stub_blob:
#if defined(RL_V56)
.incbin "out/rl_stub_v56.bin"
#elif defined(RL_V55)
.incbin "out/rl_stub_v55.bin"
#elif defined(RL_V53B)
.incbin "out/rl_stub_v53b.bin"
#elif defined(RL_V51)
.incbin "out/rl_stub_v51.bin"
#elif defined(RL_V50)
.incbin "out/rl_stub_v50.bin"
#elif defined(RL_V49)
.incbin "out/rl_stub_v49.bin"
#elif defined(RL_V48)
.incbin "out/rl_stub_v48.bin"
#elif defined(RL_V47)
.incbin "out/rl_stub_v47.bin"
#elif defined(RL_SERIE)
.incbin "out/rl_stub_serie.bin"
#elif defined(RL_RDCFIX) && defined(RL_INH)
.incbin "out/rl_stub_hx.bin"
#elif defined(RL_RDCFIX)
.incbin "out/rl_stub_x.bin"
#elif defined(RL_INH)
.incbin "out/rl_stub_h.bin"
#else
.incbin "out/rl_stub.bin"
#endif
.global rl_stub_blob_end
.hidden rl_stub_blob_end
rl_stub_blob_end:
.balign 4
.section .note.GNU-stack,"",%progbits
