.syntax unified
.thumb
/* RawLive av-cam entry, at +0 of the stub page (PROTOTYPE, never run on a camera, 06/12/2026).
 * Reached from F2 = 0x639afc24 (start of an AIF channel, r0 = id) through the 8 patched bytes
 *   0x639afc24: ldr.w pc, [pc, #0]   (f8df f000)
 *   0x639afc28: .word <stub page VA> | 1
 * F2 is a leaf: no return address can point into the patched bytes.
 * Passthrough = the 4 replaced instructions (ldr r3,[pc,#32]; movs r1,#12; ldr r2,[pc,#32]; add r3,pc)
 * replayed by their results (r3 = GOT base, r1 = 12, r2 = 0x8ed8, written by Linux in the block),
 * then F2 continues at 0x639afc2c. r12 is free there (F2 never reads it). */
.section .text.entry,"ax",%progbits
.global rl_entry
.thumb_func
rl_entry:
    push    {r0, r1, r2, r3, r4, r5, r12, lr}   @ 8 words: stack stays 8-byte aligned
    mov     r1, pc
    lsrs    r1, r1, #12
    lsls    r1, r1, #12
    add.w   r1, r1, #0xC80                      @ RL_SH_OFF (v4: stub up to 3200 bytes)
    bl      rl_frame                            @ (id, sh)
    cmp     r0, #0
    pop     {r0, r1, r2, r3, r4, r5, r12, lr}
    bne     1f
    mov     r12, pc
    lsr.w   r12, r12, #12
    lsl.w   r12, r12, #12
    add.w   r12, r12, #0xC80
    ldr.w   r3, [r12, #20]                      @ orig_r3
    ldr.w   r2, [r12, #24]                      @ orig_r2
    movs    r1, #12
    ldr.w   r12, [r12, #16]                     @ orig_cont
    bx      r12
1:  bx      lr
.section .note.GNU-stack,"",%progbits
