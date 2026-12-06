/* RawLive: guarded /dev/mem accesses (SIGBUS caught), taken from the real-camera probe of 06/12
 * (video-raw/sonde-raw/src/sraw_guard.S, itself oeil_guard.S / ax_guard.S), names changed, plus a
 * guarded store and a guarded pair of stores (the 8-byte patch of F2, two words back to back).
 *   rl_safe_ld32(addr, out)            0 read, -1 SIGBUS (the handler moves pc from an insn label to rl_safe_fix)
 *   rl_safe_st32(addr, val)            0 written, -1 SIGBUS
 *   rl_safe_st2(a1, v1, a2, v2)        *a1 = v1 then *a2 = v2, no barrier between ; 0, or -1 on SIGBUS
 * Thumb, like the rest of the mod. */
.syntax unified
.thumb
.section .text

.balign 4
.global rl_safe_ld32
.hidden rl_safe_ld32
.thumb_func
rl_safe_ld32:
.global rl_safe_ld_insn
.hidden rl_safe_ld_insn
rl_safe_ld_insn:
    ldr r2, [r0]
    str r2, [r1]
    movs r0, #0
    bx lr

.balign 4
.global rl_safe_st32
.hidden rl_safe_st32
.thumb_func
rl_safe_st32:
.global rl_safe_st_insn
.hidden rl_safe_st_insn
rl_safe_st_insn:
    str r1, [r0]
    movs r0, #0
    bx lr

.balign 4
.global rl_safe_st2
.hidden rl_safe_st2
.thumb_func
rl_safe_st2:
.global rl_safe_st2_insn_a
.hidden rl_safe_st2_insn_a
rl_safe_st2_insn_a:
    str r1, [r0]
.global rl_safe_st2_insn_b
.hidden rl_safe_st2_insn_b
rl_safe_st2_insn_b:
    str r3, [r2]
    movs r0, #0
    bx lr

.global rl_safe_fix
.hidden rl_safe_fix
.thumb_func
rl_safe_fix:
    movs r0, #0
    subs r0, #1
    bx lr

/* SA_RESTORER : rt_sigreturn (173) */
.balign 4
.global rl_sig_restorer
.hidden rl_sig_restorer
.thumb_func
rl_sig_restorer:
    movs r7, #173
    svc #0

.section .note.GNU-stack,"",%progbits
