/* RawLive, av-cam side. Runs INSIDE av-cam, on the task that starts a CamPig0 AIF channel
 * (F2 = 0x639afc24, r0 = channel id), every frame of live view or movie standby.
 * PROTOTYPE, NEVER RUN ON A CAMERA (06/12/2026).
 *
 * Built as a position-independent blob (no global, no literal address, no call out): everything it
 * needs comes from the shared block. The entry (rl_stub_entry.S) calls rl_frame(id, sh); a return of
 * 1 skips Sony's start of that channel, 0 runs it.
 *
 * One frame (id 4 = CamPig0 W1, V24 m3), all writes CamPig0 / AIF only, none to the sensor or SG:
 *   1. end of the previous W0: AIF+0x000 bit 0x1000 set -> previous slot FILLED, ack +0x000 = 0x1000;
 *      W0 still busy -> not re-armed this frame (lost_busy).
 *   2. W0 path of the previous frame off (0x004 / 0x00C = 8), W1 path off (0x10) when asked.
 *   3. next FREE slot of the ring, else the frame is not taken (lost_ring), W1 stays skipped.
 *   4. Sony's raw frame (V39 §4, values of C_RAWDATA_MON): W0 path on (0x008 / 0x000 = 8), W0 (+0x38C,
 *      +0x3A4 = 2016, +0x3A0 = slot, +0x380 = 2, +0x3AC = lines - 1), switch 0x10504 / 0x10600 / 0x11C /
 *      0x17C / 0x178 / 0x118, RDC 0x10404 / 0x1000C / 0x10400 / 0x10414 / curve / 0x10430 / 0x10434,
 *      start +0x380 = 3 ; 0x1C0 and CamDev untouched ; at its end: ack, 0x10404 = 1, 0x11C = 0x17C = 0x38.
 *   Divider: one frame every `step` starts (47.95 -> 23.976, 59.94 -> 29.97 i/s), skipped ones counted.
 *   Guard: W0 still busy `busy_trip` starts in a row (reading changed: mode dial, menu) -> self-disarm.
 *   Disarm (arm = 0): wait for W0 (2 frames), then Sony's own stop (pbl_aif_stop 0x639b13bc, V46 §3.2)
 *   and 2 more frames ; W0 idle -> FIFO cleared, W0 path off (clock left on if it was on), every saved
 *   register back, state CLEANED, Sony starts W1 again in that same call. W0 still running after the stop
 *   request -> NOTHING is written back (no W0 address or geometry under a live transfer, V46 step 7),
 *   w0_stuck = 1: only a reboot ends it.
 * Version 2 (06/12, RELECTURE B3 to B8): "busy" = +0x380 bit 0 OR +0x384 bit 31 ; register bases fixed in
 *   the code (never read from the shared block) ; ring bounds checked before every arm ; the first armed
 *   frame needs W0 at rest ; self-disarm on a lost heartbeat (Linux gone), past the clip length (max_seq),
 *   after max_armed frames (stage 2: one view).
 * Version 3 (06/12, real camera: W0 armed once, never started, done = 0): two phases as Sony, measured on the
 *   real A6400 by RAW1-SNAP (SNAP_004, moments 3 and 4) and seen in the emulator (v39/movie 97939..98915):
 *   Sony opens W0 (+0x3A0, +0x380 = 2) 14.6 ms BEFORE the latch 0x038 of the next frame, and starts it
 *   (+0x380 = 3) right after that latch, with R1 and W2. The id4 hook runs right after the latch (normal
 *   frame: latch, ch4, ch1, ch5 within 0.2 us of emulated time). So: frame N = prepare (input block, paths with
 *   W1 off as measured, full W0 geometry, switch, RDC for type 2), frame N+1 = start only. One frame at most
 *   every 2 target starts. Type 0 (raw 16 bits, 0x1000C = 0, 4032 bytes per line, RAW1's measured recipe) or
 *   type 2 (cRAW2 through the RDC). 0x024 is not written: Sony leaves it unchanged (0x3299F) up to the start.
 * Version 4 (06/12, owner wants 23.976 i/s, v3 gives 1 view every 2 id4): pipeline on two staggered frames.
 *   View k starts at id4 of frame N+1 ; the first hook call of another channel (about 13 a frame) that finds
 *   W0 ended (end flag 0x1000 up, +0x380 bit 0 and +0x384 bit 31 down) takes view k and prepares view k+1
 *   in the next FREE slot, so the id4 of frame N+2 starts it: one view at every id4 (step 1). Nothing of W0
 *   is written during a transfer. End not seen before the id4 (or ring full): that frame is skipped and
 *   counted (miss_prep, lost_before of the next view), the view is prepared there and the next id4 starts
 *   it (v3 behaviour), seq still counts every id4. pipeline = 0 keeps v3 exactly.
 * Version 5.3b (RL_V53B, 06/12): mode B "double take" when sh->v53_mode = 1: route 0x478 = 0x10101 (bit 0 W0 AND
 *   bit 16 W1, a value Sony never writes, ETUDE-478) and 0xC68 = Sony's 0x10001 at the W0 start, W1 never skipped (every
 *   id4 returns 0 except the final cleanup call), W1 path never turned off ; read-only W1 signs (running at id4, end
 *   edges) for Linux. v53_mode = 0 is the V51 / V52 recipe unchanged (fallback).
 * Version 5.5 (RL_V55, 06/12): V53B + optional pipeline in mode B (sh->v55_pipe, set by Linux): the first call of another
 *   channel that finds W0 ended takes the view and prepares the next one, so the next id4 starts it (1 id4 per view).
 * Version 4.9 (RL_V49, 06/12, V48 rebooted 1.4 to 4.3 s after arming with 17 to 50 id4 skipped in a row):
 *   one recipe (cRAW2 + RDC fixes + route 0x478 / 0xC68 with relance). W1 breathing: per view at most
 *   RL_V49_W1_SKIP_MAX id4 skipped in a row (prepare, start, busy, take) ; at the take the route is given back
 *   and the W1 path turned on again (0x008 then 0x000 = 0x10, as CamAif::Start), return 1 ; then w1_pass id4
 *   where the stub writes nothing and returns 0. Every call that writes registers at an id4 returns 1.
 *   Set / clear pairs restored bit by bit. End flag acked by the first hook call that finds W0 idle. At disarm
 *   with W0 busy, the relance goes on up to 4 id4 before the stop request.
 */
#include "rl_shared.h"

#ifdef RL_HOST
extern volatile uint32_t rl_fake_io[];
#define PIG 0u
#define AIF 0x2000u
#define REG(base, off) (rl_fake_io[((base) + (off)) >> 2])
#define DMB() do { } while (0)
#else
#define PIG 0xf3000000u                             /* CamPig0, identity-mapped in av-cam: fixed, never from sh */
#define AIF 0xf3002000u
#define REG(base, off) (*(volatile uint32_t *)(uintptr_t)((base) + (off)))
#define DMB() __asm__ volatile("dmb" ::: "memory")
#endif

#if defined(RL_RDCFIX) || defined(RL_SERIE)
#define RL_X_NOINLINE __attribute__((noinline))   /* v4.4 X: one copy, keeps the blob under RL_SH_OFF */
#else
#define RL_X_NOINLINE
#endif
/* in_h <= 1134: with RL_RDCFIX the explicit test is dropped (blob size), it is implied by in_h == lines and the
 * lines <= 1134 test already made just before (bounds_ok) or in the same condition (prepare) */
#ifdef RL_RDCFIX
#define INH_GT_MAX(sh) 0
#else
#define INH_GT_MAX(sh) ((sh)->in_h > 1134u)
#endif
#ifdef RL_V47
#define PIPE(sh) 0u                                 /* v4.7: pipeline compiled out (refused at arm) */
#else
#define PIPE(sh) ((sh)->pipeline)
#endif
#define NONE 0xffffffffu
#define RUN_BIT 0x80000000u                         /* +0x384 bit 31: transfer running (V46) */

static int w0_busy(rl_shared *sh) {
    uint32_t ctl = REG(AIF, 0x380u), run = REG(AIF, 0x384u);
    sh->last_aif_run = run;
    return (ctl & 1u) || (run & RUN_BIT);
}

static void trip(rl_shared *sh, uint32_t why) {
    if (!sh->guard_trip) sh->guard_trip = why;
    sh->arm = 0;
}

RL_X_NOINLINE static void take_previous(rl_shared *sh, int trusted) {
    uint32_t st = REG(AIF, 0x000u), cur = sh->cur_slot, f;
    sh->last_aif_st = st;
    if (cur == NONE || cur >= RL_MAX_SLOTS) { sh->cur_slot = NONE; return; }
    sh->slot_a390[cur] = REG(AIF, 0x390u);          /* read only, same page as +0x380 */
#ifdef RL_V50
    /* v5.0: read only, before the ack: W0 / RDC state after N ends (0x10404 / 0x10400 are in the save list) */
    sh->v50_st_take = st;
    sh->v50_p10404 = REG(PIG, 0x10404u);
    sh->v50_p10400 = REG(PIG, 0x10400u);
    sh->v50_st_hook = sh->v50_hk_run;
    sh->v50_hk_run = 0;
    sh->v50_seq = sh->slot_seq[cur];
#endif
#if defined(RL_V49)
    /* v4.9: RDC fixes always (single recipe) ; an end flag acked by the hook counts as seen */
    if (st & 0x1000u) REG(AIF, 0x000u) = 0x1000u;
    st |= sh->end_seen << 12;
    REG(PIG, 0x10404u) = 1u;
#ifdef RL_V51
    REG(PIG, 0x10504u) = 1u;                        /* v5.1: Sony's end of every raw frame: 0x10404, 0x10504, 0x10600 */
    REG(PIG, 0x10600u) = 1u;                        /* then 0x11C / 0x17C (trace v39 movie 99221..99223) */
#endif
    REG(PIG, 0x11Cu) = 0x38u;
    REG(PIG, 0x17Cu) = 0x38u;
#elif defined(RL_SERIE)
    /* v4.5: X3 when sh->rdcfix, else the default end sequence (only with the end flag) */
    if (st & 0x1000u) REG(AIF, 0x000u) = 0x1000u;
    if ((st & 0x1000u) || sh->rdcfix) {
        REG(PIG, 0x10404u) = 1u;
        REG(PIG, 0x11Cu) = 0x38u;
        REG(PIG, 0x17Cu) = 0x38u;
    }
#elif defined(RL_RDCFIX)
    /* v4.4 X: Sony's IRQ 36 handler acks the end flag first, so the end sequence must not depend on it */
    if (st & 0x1000u) REG(AIF, 0x000u) = 0x1000u;
    REG(PIG, 0x10404u) = 1u;                        /* end of Sony's raw frame (V39 §4), every taken slot */
    REG(PIG, 0x11Cu) = 0x38u;
    REG(PIG, 0x17Cu) = 0x38u;
#else
    if (st & 0x1000u) {
        REG(AIF, 0x000u) = 0x1000u;                 /* ack: Sony does not ack W0 in live view (V24) */
        REG(PIG, 0x10404u) = 1u;                    /* end of Sony's raw frame (V39 §4) */
        REG(PIG, 0x11Cu) = 0x38u;
        REG(PIG, 0x17Cu) = 0x38u;
    }
#endif
    /* v3.1: always called with W0 idle. FILLED in every case, flags say what is proven ; Linux checks the
     * sentinel and decides (stage 2: written anyway ; clip: kept only with the end flag or the sentinel). */
    f = (st & 0x1000u) ? RL_SF_ENDFLAG : 0u;
    f |= trusted ? RL_SF_IDLE : RL_SF_FORCED;
    if ((st & 0x1000u) && trusted) sh->frames_done++;
    else sh->lost_nodone++;                         /* end flag not seen: Linux proves it or drops the slot */
    sh->slot_flag[cur] = f;
#ifdef RL_V53B
    /* v5.3b, read only: route as W0 ended (before it is given back), W1 idle at this id4, W1 signs of the view */
    sh->v53_p478_end = REG(PIG, 0x478u);
    sh->v53_pC68_end = REG(PIG, 0xC68u);
    sh->v53_view = (sh->v53_cur & 0x7fffff00u) | ((REG(AIF, 0x404u) & RUN_BIT) ? 0u : 1u);
#endif
#ifdef RL_V47
    if (sh->saved_valid) {                          /* v4.7: W0 ended: input stream back to Sony's W1 */
        REG(PIG, 0x478u) = sh->saved_pig[RL_SAVE_I478];
        REG(PIG, 0xC68u) = sh->saved_pig[RL_SAVE_IC68];
    }
#endif
    DMB();
    sh->slot_state[cur] = RL_SLOT_FILLED;
    sh->cur_slot = NONE;
    sh->phase = RL_PH_IDLE;
}

/* Prepared slot never started (disarm, guard): given back, not counted as lost by W0. */
static void unprepare(rl_shared *sh) {
    uint32_t cur = sh->cur_slot;
    if (cur < RL_MAX_SLOTS) { DMB(); sh->slot_state[cur] = RL_SLOT_FREE; }
    sh->cur_slot = NONE;
    sh->phase = RL_PH_IDLE;
}

#ifndef RL_V49
static uint32_t lb_max(rl_shared *sh) { return sh->raw_type == RL_TYPE_RAW16 ? RL_LB_MAX_T0 : RL_LB_MAX_T2; }
#endif

static const uint32_t pl[RL_SAVE_PIG_N] = RL_SAVE_LIST;    /* PC-relative in the blob */
static const uint32_t al[RL_SAVE_AIF_N] = RL_SAVE_AIF_LIST;

static void save_regs(rl_shared *sh) {
    uint32_t i;
    for (i = 0; i < RL_SAVE_PIG_N; i++) sh->saved_pig[i] = REG(PIG, pl[i]);
    for (i = 0; i < RL_SAVE_AIF_N; i++) sh->saved_aif[i] = REG(AIF, al[i]);
    sh->clk_was_on = REG(PIG, 0x008u) & 8u;
    DMB();
    sh->saved_valid = 1;
}

/* Only called with W0 confirmed idle. +0x380 goes back last, start bit cleared. */
static void restore_regs(rl_shared *sh) {
    uint32_t i;
    if (!sh->saved_valid) return;
    for (i = 0; i < RL_SAVE_AIF_N; i++) {
        uint32_t v = sh->saved_aif[i];
        if (al[i] == 0x380u) v &= ~1u;
        REG(AIF, al[i]) = v;
    }
    for (i = 0; i < RL_SAVE_PIG_N; i++) REG(PIG, pl[i]) = sh->saved_pig[i];
#ifdef RL_V49
    /* clear registers of the set / clear pairs: only the bits the stub touches, those clear in the saved state */
    REG(PIG, 0x17Cu) = 0x38u & ~sh->saved_pig[RL_SAVE_I178];
    REG(PIG, 0x11Cu) = 0x38u & ~sh->saved_pig[RL_SAVE_I118];
    REG(PIG, 0x104u) = 0x1D5u & ~sh->saved_pig[RL_SAVE_I100];
#endif
}

static void w0_path_off(rl_shared *sh) {
    REG(PIG, 0x004u) = 0x8u;                        /* W0 path: run off */
    if (!sh->clk_was_on) REG(PIG, 0x00Cu) = 0x8u;   /* clock off only if it was off before (sonde: bit 3 on) */
}

#ifdef RL_V49
static void w1_path_on(void) {                      /* as CamAif::Start: clock then run of W1 (bit 4) */
    REG(PIG, 0x008u) = 0x10u;
    REG(PIG, 0x000u) = 0x10u;
}
#define CLEAN_WAIT 4u                               /* v4.9: relance kept up to 4 id4, the view ends on its own */
#else
#define CLEAN_WAIT 2u
#endif

#ifdef RL_V49
static int cleanup(rl_shared *sh) {
    if (w0_busy(sh)) {
        if (!sh->stop_phase) {
            if (sh->clean_wait < CLEAN_WAIT) {      /* relance goes on: the view may end on its own */
                sh->clean_wait++;
#ifdef RL_V53B
                return sh->v53_mode ? 0 : 1;        /* v5.3b mode B: nothing written here, W1 keeps running */
#else
                return 1;
#endif
            }
            REG(AIF, 0x384u) = REG(AIF, 0x384u) & ~1u;   /* pbl_aif_stop: repeat off, start off */
            REG(AIF, 0x380u) = REG(AIF, 0x380u) & ~1u;
            if (REG(AIF, 0x384u) & RUN_BIT) {       /* P3: re-read ; stop request only if still running */
                REG(AIF, 0x384u) = REG(AIF, 0x384u) | 0x40000000u;
                sh->stop_phase = 1;
                sh->stop_tries = 0;
                return 1;
            }
        } else {
            if (sh->stop_tries < 2u) { sh->stop_tries++; return 1; }
            sh->w0_stuck = 1;                       /* nothing of W0 written back, routing only */
            if (sh->saved_valid) {
                REG(PIG, 0x478u) = sh->saved_pig[RL_SAVE_I478];
                REG(PIG, 0xC68u) = sh->saved_pig[RL_SAVE_IC68];
            }
            DMB();
            sh->state = RL_ST_CLEANED;
            return 1;
        }
    }
    if (sh->stop_phase) {
        REG(AIF, 0x388u) = REG(AIF, 0x388u) | 0x80000000u;   /* V46 step 5: FIFO */
        REG(AIF, 0x384u) = REG(AIF, 0x384u) & ~0x40000000u;  /* P3: no stop request left on an idle channel */
    }
    if (sh->phase == RL_PH_PREPARED) unprepare(sh);
    else take_previous(sh, !sh->stop_phase);
    w0_path_off(sh);
    restore_regs(sh);
    w1_path_on();
    DMB();
    sh->state = RL_ST_CLEANED;
    return 1;                                       /* registers written here: Sony's W1 from the next id4 */
}
#else
static int cleanup(rl_shared *sh) {
    if (w0_busy(sh)) {
        if (!sh->stop_phase) {
            if (sh->clean_wait < CLEAN_WAIT) {              /* V46 §3.1: 2 frames for W0 to end on its own */
                sh->clean_wait++;
                return 1;
            }
            /* V46 §3.2 steps 2 to 4, as pbl_aif_stop (0x639b13bc): repeat off, start off, stop request */
            REG(AIF, 0x384u) = REG(AIF, 0x384u) & ~1u;
            REG(AIF, 0x380u) = REG(AIF, 0x380u) & ~1u;
            REG(AIF, 0x384u) = REG(AIF, 0x384u) | 0x40000000u;
            sh->stop_phase = 1;
            sh->stop_tries = 0;
            return 1;
        }
        if (sh->stop_tries < 2u) { sh->stop_tries++; return 1; }
        /* V46 step 7: still running after the stop request: write NOTHING back (no W0 address or
         * geometry under a live transfer, no switch, no RDC), Sony gets W1 back, reboot is the way out. */
        sh->w0_stuck = 1;
#ifdef RL_V48
        if (sh->saved_valid) {                      /* v4.8: plain routing registers, not W0: always given back */
            REG(PIG, 0x478u) = sh->saved_pig[RL_SAVE_I478];
            REG(PIG, 0xC68u) = sh->saved_pig[RL_SAVE_IC68];
        }
#endif
        DMB();
        sh->state = RL_ST_CLEANED;
        return 0;
    }
    if (sh->stop_phase) REG(AIF, 0x388u) = REG(AIF, 0x388u) | 0x80000000u;   /* V46 step 5: FIFO */
    if (sh->phase == RL_PH_PREPARED) unprepare(sh);   /* opened, never started: no end flag to wait for */
    else take_previous(sh, !sh->stop_phase);
    w0_path_off(sh);                                /* only after its end is confirmed */
    restore_regs(sh);
    DMB();
    sh->state = RL_ST_CLEANED;
    return 0;                                       /* Sony starts W1 in this same call */
}
#endif

/* Parameters come from a page any thread of im.elf can write: checked before arming. */
#ifdef RL_V49
static int bounds_ok(rl_shared *sh) {               /* v4.9: cRAW2 + RDC fixes, two phases, h_plus 0 only */
    uint32_t i, n = sh->nslots, fb = sh->line_bytes * sh->lines;
    if (n < 1u || n > RL_MAX_SLOTS || sh->raw_type != RL_TYPE_CRAW2 || sh->rdcfix != 1u || sh->pipeline || sh->h_plus) return 0;
    if (sh->line_bytes < 32u || sh->line_bytes > RL_LB_MAX_T2 || (sh->line_bytes & 31u)) return 0;
    if (sh->lines < 16u || sh->lines > 1134u || sh->rdc_blocks + 1u != (fb >> 5)) return 0;
    if (sh->w1_pass < 2u || sh->w1_pass > 3u || sh->busy_trip < 1u || sh->busy_trip > RL_V49_W1_SKIP_MAX - 2u) return 0;
    if (sh->ring_hi <= sh->ring_lo) return 0;
    for (i = 0; i < n; i++) {
        uint32_t pa = sh->slot_pa[i];
        if ((pa & 0xfffu) || pa < sh->ring_lo || pa > sh->ring_hi || sh->ring_hi - pa < fb) return 0;
    }
    return 1;
}
#else
static int bounds_ok(rl_shared *sh) {
    uint32_t i, n = sh->nslots, fb;
    if (n < 1u || n > RL_MAX_SLOTS) return 0;
    if (sh->raw_type != RL_TYPE_RAW16 && sh->raw_type != RL_TYPE_CRAW2) return 0;
    if (sh->step < (PIPE(sh) ? 1u : 2u)) return 0;   /* v3 two phases: 1 in 2 ; v4 pipeline: every start */
    if (sh->line_bytes < 32u || sh->line_bytes > lb_max(sh) || (sh->line_bytes & 31u)) return 0;
    if (sh->lines < 16u || sh->lines > 1134u) return 0;
    if (sh->h_plus > 1u) return 0;
    fb = sh->line_bytes * (sh->lines + sh->h_plus);
    if (sh->raw_type == RL_TYPE_CRAW2 && sh->rdc_blocks + 1u != (fb >> 5)) return 0;
#ifdef RL_INH
    if (sh->in_h != sh->lines || INH_GT_MAX(sh)) return 0;   /* v4.4 H: input height = W0 lines */
#endif
#ifdef RL_SERIE
    if (sh->rdcfix > 1u) return 0;                  /* v4.5: 0 or 1 only */
#endif
#ifdef RL_V47
    if (sh->pipeline) return 0;                     /* v4.7 stub has no pipeline code: v3 two phases only */
#endif
#ifdef RL_V48
    if (sh->v48_mode != 2u && sh->v48_mode != 6u) return 0;   /* v4.8: start only, or start + relance */
#endif
    if (sh->ring_hi <= sh->ring_lo) return 0;
    for (i = 0; i < n; i++) {
        uint32_t pa = sh->slot_pa[i];
        if ((pa & 0xfffu) || pa < sh->ring_lo || pa > sh->ring_hi || sh->ring_hi - pa < fb) return 0;
    }
    return 1;
}
#endif

/* Frame N, after its latch: everything Sony sets before the latch of frame N+1 (values: emulator trace
 * v39/movie 97939..98915 for the input block, switch and RDC ; RAW1-SNAP SNAP_004 moment 3 for W0, paths and
 * the input block on the real camera, identical). Nothing starts here. */
/* Returns 1 prepared, 0 not (no FREE slot, counted only when `at_id4`), -1 bounds broken (tripped: the
 * caller runs cleanup at an id4, never on another channel's call). */
#ifdef RL_V49
/* v4.9: free slot found and checked BEFORE any write: no slot = nothing written, Sony's W1 runs. cRAW2 + RDC
 * fixes only (0x10404 held at 1 until start_w0), +0x3AC = lines - 1. */
#ifdef RL_V55
__attribute__((noinline))                           /* v5.5: two callers (id4 and poll), one copy keeps the blob under RL_SH_OFF */
#endif
static int prepare(rl_shared *sh) {
    uint32_t s, n, k, pa;
    n = sh->nslots;
    if (n > RL_MAX_SLOTS) n = RL_MAX_SLOTS;
    s = NONE;
    for (k = 0; k < n; k++) {
        uint32_t c = sh->next_hint + k;
        while (c >= n) c -= n;
        if (sh->slot_state[c] == RL_SLOT_FREE) { s = c; break; }
    }
    if (s == NONE) { sh->lost_ring++; return 0; }
    pa = sh->slot_pa[s];
    if (pa < sh->ring_lo || pa > sh->ring_hi || sh->line_bytes > RL_LB_MAX_T2 || sh->lines > 1134u ||
        sh->ring_hi - pa < sh->line_bytes * sh->lines) {   /* block changed under us: never aim W0 outside */
        trip(sh, RL_TRIP_BOUNDS);
        return -1;
    }
    sh->slot_state[s] = RL_SLOT_ARMED;
    sh->cur_slot = s;
    sh->prep_pa = pa;
    DMB();
#ifdef RL_V53B
    if (!sh->v53_mode) {                            /* v5.3b mode B: W1 keeps its path, Sony starts it every id4 */
#endif
    REG(PIG, 0x004u) = 0x10u;                       /* W1 path off (SNAP_004), run then clock */
    REG(PIG, 0x00Cu) = 0x10u;
#ifdef RL_V53B
    }
#endif
    REG(PIG, 0x100u) = 0x1D4u;
    REG(PIG, 0x104u) = 1u;
    REG(PIG, 0x1C0u) = 0x68B4u;
    REG(PIG, 0x884u) = 0x7D8u;
    REG(PIG, 0x11200u) = 0;
    REG(PIG, 0x11204u) = 0x046E07D8u;               /* 2008 x 1134 */
    REG(PIG, 0x11208u) = 0x046E07D8u;
    REG(PIG, 0x1120Cu) = 0x046E07D8u;
    REG(PIG, 0x120u) = 3u;
    REG(PIG, 0x1C4u) = 0x13u;
    REG(PIG, 0x128u) = 3u;
    REG(PIG, 0x1C8u) = 2u;
    REG(PIG, 0x1D8u) = 7u;
    REG(PIG, 0x1DCu) = 0x101u;
    REG(PIG, 0x1E0u) = 4u;
    REG(PIG, 0x1D4u) = 0x303u;
    REG(PIG, 0x008u) = 0x8u;  REG(PIG, 0x000u) = 0x8u;
    REG(PIG, 0x008u) = 0x2u;  REG(PIG, 0x000u) = 0x2u;
    REG(PIG, 0x008u) = 0x20u; REG(PIG, 0x000u) = 0x20u;
    REG(AIF, 0x38Cu) = 0;
    REG(AIF, 0x3A4u) = sh->line_bytes;
    REG(AIF, 0x3A0u) = pa;
    REG(AIF, 0x380u) = 2u;
    for (k = 0; k < 2u; k++) {
        uint32_t o;
        for (o = 0x3A8u; o <= 0x3C4u; o += 4u) REG(AIF, o) = (k && o == 0x3ACu) ? sh->lines - 1u : 0u;
        if (!k) for (o = 0x3D0u; o <= 0x3DCu; o += 4u) REG(AIF, o) = 0;
    }
    REG(PIG, 0x10504u) = 1u;
    REG(PIG, 0x10600u) = 1u;
    REG(PIG, 0x11Cu) = 0x30u;
    REG(PIG, 0x17Cu) = 0x30u;
    REG(PIG, 0x178u) = 8u;
    REG(PIG, 0x118u) = 8u;
    REG(PIG, 0x10404u) = 1u;
    REG(PIG, 0x1000Cu) = 1u;
#ifdef RL_V51
    REG(PIG, 0x1040Cu) = 0;                         /* v5.1: Sony, every cRAW2 raw frame, between 0x1000C and 0x10400 */
#endif
    REG(PIG, 0x10400u) = 0;
    REG(PIG, 0x10414u) = sh->rdc_blocks;
    REG(PIG, 0x10420u) = sh->curve[0];
    REG(PIG, 0x10424u) = sh->curve[1];
    REG(PIG, 0x10428u) = sh->curve[2];
    REG(PIG, 0x1042Cu) = sh->curve[3];
    REG(PIG, 0x10430u) = sh->rdc_430;
    REG(PIG, 0x10434u) = sh->rdc_434;
    sh->slot_seq[s] = sh->seq;
    sh->phase = RL_PH_PREPARED;
    sh->frames_prepared++;
    return 1;
}
#else
static int prepare(rl_shared *sh, int at_id4) {
    uint32_t s, n, k, pa, t0 = (sh->raw_type == RL_TYPE_RAW16);
    if (sh->phase != RL_PH_IDLE) return 0;
#ifdef RL_SERIE
    {                                               /* v4.5: Linux always sets stop_w1_path = 1 (size) */
#else
    if (sh->stop_w1_path) {                         /* measured: 0x000 / 0x008 bit 4 (W1) off at W0 start */
#endif
        REG(PIG, 0x004u) = 0x10u;
        REG(PIG, 0x00Cu) = 0x10u;
    }
    /* next FREE slot, searched from the one after the last used (no division: no hardware divide) */
    n = sh->nslots;
    if (n > RL_MAX_SLOTS) n = RL_MAX_SLOTS;
    s = NONE;
    for (k = 0; k < n; k++) {
        uint32_t c = sh->next_hint + k;
        while (c >= n) c -= n;
        if (sh->slot_state[c] == RL_SLOT_FREE) { s = c; break; }
    }
    if (s == NONE) {
        if (at_id4) sh->lost_ring++;                /* polled calls retry many times a frame: not counted */
        return 0;
    }
    pa = sh->slot_pa[s];
    if (pa < sh->ring_lo || pa > sh->ring_hi || sh->h_plus > 1u || sh->ring_hi - pa < sh->line_bytes * (sh->lines + sh->h_plus) ||
        sh->line_bytes > lb_max(sh) || sh->lines > 1134u
#ifdef RL_INH
        || sh->in_h != sh->lines || INH_GT_MAX(sh)
#endif
        ) {   /* block changed under us: never aim W0 outside */
        trip(sh, RL_TRIP_BOUNDS);
        return -1;
    }
    sh->slot_state[s] = RL_SLOT_ARMED;
    sh->cur_slot = s;
    sh->prep_pa = pa;
    DMB();
    /* input block (Sony every frame, same values in live view: SNAP moments 2 and 3) */
    REG(PIG, 0x100u) = 0x1D4u;
    REG(PIG, 0x104u) = 1u;
#ifdef RL_SERIE
    REG(PIG, 0x1C0u) = 0x68B4u;                     /* v4.5: Linux always sets clk_val = 0 (size) */
#else
    REG(PIG, 0x1C0u) = sh->clk_val ? sh->clk_val : 0x68B4u;
#endif
    REG(PIG, 0x884u) = 0x7D8u;
    REG(PIG, 0x11200u) = 0;
#ifdef RL_INH
    {   /* v4.4 H: 2008 x in_h, as Sony (height = W0 lines) */
        uint32_t iw = (sh->in_h << 16) | 0x7D8u;
        REG(PIG, 0x11204u) = iw;
        REG(PIG, 0x11208u) = iw;
        REG(PIG, 0x1120Cu) = iw;
    }
#else
    REG(PIG, 0x11204u) = 0x046E07D8u;               /* 2008 x 1134 */
    REG(PIG, 0x11208u) = 0x046E07D8u;
    REG(PIG, 0x1120Cu) = 0x046E07D8u;
#endif
    REG(PIG, 0x120u) = 3u;
    REG(PIG, 0x1C4u) = 0x13u;
    REG(PIG, 0x128u) = 3u;
    REG(PIG, 0x1C8u) = 2u;
    REG(PIG, 0x1D8u) = 7u;
    REG(PIG, 0x1DCu) = 0x101u;
    REG(PIG, 0x1E0u) = 4u;
    REG(PIG, 0x1D4u) = 0x303u;
    /* paths, clock then run: W0 (8), R1 (2), W2 (0x20), Sony's order */
    REG(PIG, 0x008u) = 0x8u;  REG(PIG, 0x000u) = 0x8u;
    REG(PIG, 0x008u) = 0x2u;  REG(PIG, 0x000u) = 0x2u;
    REG(PIG, 0x008u) = 0x20u; REG(PIG, 0x000u) = 0x20u;
    /* W0 opened, not started (+0x380 = 2), then the whole geometry, twice as Sony */
    REG(AIF, 0x38Cu) = 0;
    REG(AIF, 0x3A4u) = sh->line_bytes;
    REG(AIF, 0x3A0u) = pa;
    REG(AIF, 0x380u) = 2u;
    for (k = 0; k < 2u; k++) {
        uint32_t o;
        for (o = 0x3A8u; o <= 0x3C4u; o += 4u) REG(AIF, o) = (k && o == 0x3ACu) ? sh->lines - 1u + sh->h_plus : 0u;
        if (!k) for (o = 0x3D0u; o <= 0x3DCu; o += 4u) REG(AIF, o) = 0;
    }
    /* switch and output selector */
    REG(PIG, 0x10504u) = 1u;
    REG(PIG, 0x10600u) = 1u;
    if (t0) {                                       /* type 0, RDC bypassed (V39 §2.3, RAW1 measured 0xFC0) */
        REG(PIG, 0x11Cu) = 0x38u;
        REG(PIG, 0x17Cu) = 0x38u;
        REG(PIG, 0x10404u) = 1u;
        REG(PIG, 0x1000Cu) = 0;
    } else {                                        /* type 2, cRAW2 through the RDC */
        REG(PIG, 0x11Cu) = 0x30u;
        REG(PIG, 0x17Cu) = 0x30u;
        REG(PIG, 0x178u) = 8u;
        REG(PIG, 0x118u) = 8u;
#ifdef RL_SERIE
        {   /* v4.5: X1 / X2 when sh->rdcfix (read once, 0 or 1 checked at arm), else the default recipe */
            uint32_t fx = sh->rdcfix ? 1u : 0u;     /* only 0 or 1 can reach the register */
            REG(PIG, 0x10404u) = fx;                /* 1: held until start_w0 ; 0: default */
            REG(PIG, 0x1000Cu) = 1u;
            if (!fx) REG(PIG, 0x1040Cu) = 0;
        }
#elif defined(RL_RDCFIX)
        REG(PIG, 0x10404u) = 1u;                    /* v4.4 X: RDC held until start_w0, as Sony's late window */
        REG(PIG, 0x1000Cu) = 1u;                    /* 0x1040C not written (not in C_RAWDATA_MON type 2), still restored */
#else
        REG(PIG, 0x10404u) = 0;
        REG(PIG, 0x1000Cu) = 1u;
        REG(PIG, 0x1040Cu) = 0;
#endif
        REG(PIG, 0x10400u) = 0;
        REG(PIG, 0x10414u) = sh->rdc_blocks;
        REG(PIG, 0x10420u) = sh->curve[0];
        REG(PIG, 0x10424u) = sh->curve[1];
        REG(PIG, 0x10428u) = sh->curve[2];
        REG(PIG, 0x1042Cu) = sh->curve[3];
        REG(PIG, 0x10430u) = sh->rdc_430;
        REG(PIG, 0x10434u) = sh->rdc_434;
    }
#if defined(RL_V47) && !defined(RL_V48)
    REG(PIG, 0xC68u) = 0x00010000u;                 /* v4.7: Sony's raw frame, after W0 / R1 / W2 open and RDC */
    REG(PIG, 0x478u) = 0x00000101u;                 /* input stream to W0 (bit 0) ; Sony's setup of N+1 rewrites it */
#endif
    sh->slot_seq[s] = sh->seq;                      /* seq already counts this prepare start: frame = seq */
    sh->phase = RL_PH_PREPARED;
    sh->frames_prepared++;
    return 1;
}
#endif

/* v4 pipeline, any hook call that is not the target (about 13 a frame on the real camera, 06/12 log:
 * calls 362 for id4 26): once W0 of the running view has ended, take it and prepare the next one, so the
 * next id4 starts it. W0 address and geometry are never written while +0x380 bit 0 or +0x384 bit 31 is
 * set, nor before the end flag 0x1000. Always returns 0: Sony's start of that channel always runs. */
#ifndef RL_V47
static void poll_prepare(rl_shared *sh) {
    if (!sh->pipeline || !sh->arm || sh->state != RL_ST_RUNNING || sh->guard_trip || sh->stop_phase) return;
    if (sh->phase == RL_PH_STARTED) {
        /* v4.1: Sony's IRQ 36 handler may ack the end flag first (real camera, v3: done 0, aif_st 0). Ended =
         * W0 idle AND (end flag, or +0x384 bit 31 seen running since the start, or 4 calls since the start:
         * never the calls of the same moment as the id4). Linux proves the content by the sentinel. */
        if (sh->polls < 0xffffu) sh->polls++;
        if (w0_busy(sh)) { if (sh->last_aif_run & RUN_BIT) sh->run_seen = 1; return; }
        if (!(REG(AIF, 0x000u) & 0x1000u) && !sh->run_seen && sh->polls < 4u) return;
        sh->busy_run = 0;
        take_previous(sh, 1);
        REG(PIG, 0x004u) = 0x8u;                    /* W0 path off, as at an id4 (v3) ; prepare turns it on */
        REG(PIG, 0x00Cu) = 0x8u;
    }
    if (sh->phase != RL_PH_IDLE || w0_busy(sh)) return;
#ifdef RL_SERIE
    if (sh->max_seq && sh->seq + 1u >= sh->max_seq) return;   /* v4.5: no stage 2 one view, max_armed unused */
#else
    if ((sh->max_armed && sh->frames_armed >= sh->max_armed) || (sh->max_seq && sh->seq + 1u >= sh->max_seq)) return;
#endif
    if (prepare(sh, 0) == 1) sh->prep_poll++;
}
#endif

/* Frame N+1, right after its latch (where Sony writes +0x380 = 3, then R1 and W2 start): W0 start only. */
RL_X_NOINLINE static int start_w0(rl_shared *sh) {
    uint32_t s = sh->cur_slot;
    if (sh->phase != RL_PH_PREPARED || s >= RL_MAX_SLOTS) { sh->seq++; return 1; }   /* nothing prepared */
    if (w0_busy(sh) || REG(AIF, 0x3A0u) != sh->prep_pa || REG(AIF, 0x3A4u) != sh->line_bytes ||
        sh->slot_pa[s] != sh->prep_pa) {            /* changed since the prepare: never start */
        sh->start_refused++;
#ifdef RL_V49
        trip(sh, RL_TRIP_START);                    /* v4.9: everything given back now, in this call (returns 1) */
        return cleanup(sh);
#endif
        unprepare(sh);
        sh->lost_pending++;
        sh->seq++;
        return 1;
    }
    sh->slot_seq[s] = sh->seq;
    sh->slot_lost_before[s] = sh->lost_pending;
    sh->lost_pending = 0;
    DMB();
    sh->run_seen = 0;
    sh->polls = 0;
    DMB();
#if defined(RL_V49)
    REG(PIG, 0x10404u) = 0;                         /* v4.9: cRAW2, RDC on right before W0 */
    DMB();
    sh->end_seen = 0;
#elif defined(RL_SERIE)
    if (sh->rdcfix) { REG(PIG, 0x10404u) = (sh->raw_type == RL_TYPE_RAW16); DMB(); }   /* v4.5: X1 at runtime */
#elif defined(RL_RDCFIX)
    /* v4.4 X: RDC on right before W0 in type 2 (0) ; type 0 keeps its bypass value 1 (raw_type is 0 or 2, bounds) */
    REG(PIG, 0x10404u) = (sh->raw_type == RL_TYPE_RAW16);
    DMB();
#endif
#ifdef RL_V47
    /* v4.7: after the latch of this frame, Sony's setup has put 0x478 / 0xC68 back to normal: raw values again,
     * last thing before the start, then read back for the log */
    sh->p038_start = REG(PIG, 0x038u);
#ifdef RL_V48
    sh->p478_pre = REG(PIG, 0x478u);                /* v4.8: what Sony left, before our write */
    sh->pC68_pre = REG(PIG, 0xC68u);
    sh->take_done = 0;
#endif
#ifdef RL_V53B
    sh->v53_cur = 0;
    {   /* v5.3b mode B (m = 1): 0xC68 stays Sony's 0x10001 (W1 chain on) and 0x478 gets bit 0 (W0) ON TOP of bit 16
         * (W1): 0x10101, a value Sony never writes ; mode 0: V52 values 0x10000 / 0x101 */
        uint32_t m = sh->v53_mode & 1u;
        REG(PIG, 0xC68u) = 0x10000u | m;
        REG(PIG, 0x478u) = 0x101u | (m << 16);
    }
#else
    REG(PIG, 0xC68u) = 0x00010000u;
    REG(PIG, 0x478u) = 0x00000101u;
#endif
    DMB();
    sh->rbC68 = REG(PIG, 0xC68u);
    sh->rb478 = REG(PIG, 0x478u);
    sh->v47_starts++;
#endif
    REG(AIF, 0x380u) = 3u;                          /* start W0 */
    sh->phase = RL_PH_STARTED;
    sh->next_hint = (s + 1u >= sh->nslots) ? 0u : s + 1u;
    sh->frames_armed++;
    sh->seq++;
#ifdef RL_V53B
    if (sh->v53_mode) return 0;                     /* v5.3b mode B: Sony starts W1 in this same call */
#endif
    return 1;
}

static int frame_body(uint32_t id, rl_shared *sh);

#ifdef RL_V55
/* v5.5, call of another channel (not the id4): in mode B with the pipeline on, a view whose W0 has ended (idle AND end flag,
 * acked by the hook or still up) is taken here and the next one prepared, so the next id4 starts it: one view per id4 when
 * W0 ends before the next latch, as Sony prepares its own raw frame 14.6 ms before the latch. End not seen before the id4:
 * the id4 takes and prepares as in V53B (2 id4 per view). Nothing of W0 is written while it runs. */
static void v55_poll(rl_shared *sh) {
    /* arm = 0 covers a guard trip and the stop phase (both clear arm first) ; STARTED with arm = 1 implies RUNNING */
    if (!sh->v55_pipe || !sh->v53_mode || !sh->arm || sh->phase != RL_PH_STARTED) return;
    if (w0_busy(sh)) { sh->v55_pbusy++; return; }
    if (!sh->end_seen && !(REG(AIF, 0x000u) & 0x1000u)) { sh->v55_pnoend++; return; }
    sh->busy_run = 0;
    take_previous(sh, 1);                           /* end sequence, route given back, slot FILLED */
    sh->v53_view |= 2u;                             /* for Linux: taken mid-frame, W1 may be running (not a failure) */
    REG(PIG, 0x004u) = 0x8u;                        /* W0 path off: run then clock (prepare turns it on) */
    REG(PIG, 0x00Cu) = 0x8u;
    sh->v55_ptake++;
    /* 0: ring full, the id4 tries again ; -1: tripped, cleanup at the id4 ; past max_seq the id4 trips and unprepares */
    if (prepare(sh) == 1) sh->prep_poll++;
}
#endif

#ifdef RL_V48
/* v4.8, every hook call (any channel), before the dispatch: while our W0 is started and not yet taken back,
 * the first call records what 0x478 / 0xC68 / 0x038 hold ; in mode 6, as long as W0 is busy (started, not
 * ended) and nothing is stopping, the two routing registers are written again if Sony changed them. W0 address
 * and geometry are never touched here. */
static void v48_hook(rl_shared *sh) {
    if (sh->phase != RL_PH_STARTED || sh->state != RL_ST_RUNNING) return;
    if (!sh->take_done) {
        sh->p478_take = REG(PIG, 0x478u);
        sh->pC68_take = REG(PIG, 0xC68u);
        sh->p038_take = REG(PIG, 0x038u);
        sh->take_done = 1;
    }
#ifdef RL_V49
    /* v4.9: relance always (single recipe), also after arm = 0 or a guard until the stop request, so a view
     * under way at the end of the clip ends on its own ; W0 idle: end flag acked once, counted */
    if (sh->stop_phase) return;
    if (!w0_busy(sh)) {
#ifdef RL_V50
        if (!sh->end_seen) {
            uint32_t a = REG(AIF, 0x000u);
            if (a & 0x1000u) {
                sh->v50_hk_run = a;                 /* v5.0: value before the ack, latched at the take */
                REG(AIF, 0x000u) = 0x1000u;
                sh->end_seen = 1;
                sh->end_acks++;
            }
        }
#else
        if (!sh->end_seen && (REG(AIF, 0x000u) & 0x1000u)) {
            REG(AIF, 0x000u) = 0x1000u;
            sh->end_seen = 1;
            sh->end_acks++;
        }
#endif
        return;
    }
#else
    if (!(sh->v48_mode & 4u) || !sh->arm || sh->stop_phase || sh->guard_trip || !w0_busy(sh)) return;
#endif
#ifdef RL_V53B
    {   /* v5.3b: mode B relance keeps bit 16 (W1) and Sony's 0xC68, only bit 0 (W0) is put back on */
        uint32_t m = sh->v53_mode & 1u, r478 = 0x101u | (m << 16), rC68 = 0x10000u | m;   /* B: 0x10101 / 0x10001 */
        if (REG(PIG, 0x478u) != r478 || REG(PIG, 0xC68u) != rC68) {
            REG(PIG, 0xC68u) = rC68;
            REG(PIG, 0x478u) = r478;
            DMB();
            sh->relances++;
        }
    }
#else
    if (REG(PIG, 0x478u) != 0x00000101u || REG(PIG, 0xC68u) != 0x00010000u) {
        REG(PIG, 0xC68u) = 0x00010000u;
        REG(PIG, 0x478u) = 0x00000101u;
        DMB();
        sh->relances++;
    }
#endif
}
#endif

int rl_frame(uint32_t id, rl_shared *sh) {
    int r;
    sh->calls++;
    if (sh->magic != RL_SH_MAGIC) return 0;
    if (sh->in_frame) {                             /* preempted inside a call: touch nothing */
        sh->reent++;
        if (id != sh->target_id || sh->state != RL_ST_RUNNING) return 0;
        sh->calls_target++;
        sh->seq++;                                  /* synchro kept: this start is a lost frame */
        sh->lost_pending++;
        sh->miss_prep++;
        return 1;
    }
    sh->in_frame = 1;
    DMB();
#ifdef RL_V53B
    if (id <= 5u) {                                 /* v5.3b, read only: rising edge of W1's end flag (Sony acks it) */
        uint32_t f = REG(AIF, 0x000u) & 0x10000u, c = sh->v53_cur;
        if (f && !(c & 0x80000000u)) { sh->v53_w1_ends++; c += 0x10000u; }   /* < 0x7fff edges per view */
        sh->v53_cur = (c & 0x7fffffffu) | (f << 15);
    }
#endif
#if defined(RL_V49)
    if (id <= 5u) v48_hook(sh);                     /* P2: W0 / W1 channel ids only */
#elif defined(RL_V48)
    v48_hook(sh);
#endif
#if defined(RL_V55)
    if (id != sh->target_id) { v55_poll(sh); r = 0; }   /* v5.5: pipeline of mode B, Sony's start always runs */
#elif defined(RL_V47)
    if (id != sh->target_id) r = 0;                 /* v4.7: no pipeline, other channels untouched */
#else
    if (id != sh->target_id) { poll_prepare(sh); r = 0; }
#endif
    else {
        r = frame_body(id, sh);
#ifdef RL_V49
        if (r) { if (++sh->w1_skip > sh->w1_skip_max) sh->w1_skip_max = sh->w1_skip; }
        else sh->w1_skip = 0;
#endif
    }
    DMB();
    sh->in_frame = 0;
    return r;
}

#ifdef RL_V49
/* v4.9 cycle of one view, all at id4: prepare (1), start (1), W0 busy (1, at most busy_trip - 1 times), take (1),
 * then w1_pass id4 where nothing is written (0). busy_trip busy id4 in a row: stop requested at once. */
static int frame_body(uint32_t id, rl_shared *sh) {
    int p;
    (void)id;
    sh->calls_target++;
#ifdef RL_V53B
    if (REG(AIF, 0x404u) & RUN_BIT) {               /* v5.3b, read only: W1 still running when Sony starts it again */
        sh->v53_w1b++;
        if (sh->phase == RL_PH_STARTED) sh->v53_cur += 0x100u;   /* < busy_trip + 2 per view */
    }
#endif
    if (sh->arm) {                                  /* self-disarm guards, all lead to cleanup() */
        if (sh->hb_limit) {
            if (sh->hb != sh->hb_seen) { sh->hb_seen = sh->hb; sh->hb_age = 0; }
            else if (++sh->hb_age >= sh->hb_limit) trip(sh, RL_TRIP_HEARTBEAT);   /* Linux gone */
        }
        if (sh->max_seq && sh->seq >= sh->max_seq) trip(sh, RL_TRIP_MAXSEQ);
    }
    if (!sh->arm) {
        if (sh->state == RL_ST_RUNNING) return cleanup(sh);
        return 0;
    }
    if (sh->state != RL_ST_RUNNING) {               /* first armed id4 */
        if (w0_busy(sh)) {                          /* W0 not at rest: never armed, Sony untouched */
            if (++sh->first_busy >= 2u) trip(sh, RL_TRIP_FIRST_BUSY);
            return 0;
        }
        if (!bounds_ok(sh)) { trip(sh, RL_TRIP_BOUNDS); return 0; }
        save_regs(sh);
        if (sh->saved_pig[RL_SAVE_I478] != 0x00010100u || sh->saved_pig[RL_SAVE_IC68] != 0x00010001u) {
            trip(sh, RL_TRIP_ROUTE);                /* unknown routing state: nothing written, never armed */
            return 0;
        }
        sh->cur_slot = NONE;
        sh->phase = RL_PH_IDLE;
        sh->clean_wait = 0;
        sh->stop_phase = 0;
        sh->stop_tries = 0;
        sh->busy_run = 0;
        sh->pass_left = 0;
        sh->state = RL_ST_RUNNING;
    }
    if (sh->phase == RL_PH_PREPARED) return start_w0(sh);   /* counts seq itself */
    sh->seq++;
    if (sh->phase == RL_PH_STARTED) {
        if (w0_busy(sh)) {
            sh->lost_busy++;
            if (++sh->busy_run >= sh->busy_trip) {  /* W0 stuck in its view: no natural wait, stop now */
                trip(sh, RL_TRIP_BUSY);
                sh->clean_wait = CLEAN_WAIT;
                return cleanup(sh);
            }
#ifdef RL_V53B
            return !sh->v53_mode;                   /* v5.3b mode B: W1 started by Sony while W0 runs */
#else
            return 1;
#endif
        }
        sh->busy_run = 0;
        take_previous(sh, 1);                       /* end sequence, route given back */
        REG(PIG, 0x004u) = 0x8u;                    /* W0 path off: run then clock */
        REG(PIG, 0x00Cu) = 0x8u;
#ifdef RL_V53B
        if (!sh->v53_mode) {                        /* v5.3b mode B: no breathing (W1 never skipped), prepare now */
#endif
        w1_path_on();                               /* Sony's W1 can start from the next id4 */
        sh->pass_left = sh->w1_pass;
        return 1;
#ifdef RL_V53B
        }
#endif
    }
    if (sh->pass_left) {                            /* breathing: Sony's own W1 start, nothing written */
        sh->pass_left--;
        sh->w1_passed++;
        sh->skipped++;
        return 0;
    }
    p = prepare(sh);
    if (p < 0) return cleanup(sh);
    if (!p) { sh->lost_pending++; sh->w1_passed++; return 0; }   /* no free slot: nothing written */
#ifdef RL_V53B
    return !sh->v53_mode;                           /* v5.3b mode B: prepared, Sony's W1 still starts */
#else
    return 1;
#endif
}
#else
static int frame_body(uint32_t id, rl_shared *sh) {
    int first = 0;
    (void)id;
    sh->calls_target++;
    if (sh->arm) {                                  /* self-disarm guards, all lead to cleanup() */
        if (sh->hb_limit) {
            if (sh->hb != sh->hb_seen) { sh->hb_seen = sh->hb; sh->hb_age = 0; }
            else if (++sh->hb_age >= sh->hb_limit) trip(sh, RL_TRIP_HEARTBEAT);   /* Linux gone */
        }
        if (sh->max_seq && sh->seq >= sh->max_seq) trip(sh, RL_TRIP_MAXSEQ);
#ifndef RL_SERIE
        if (sh->max_armed && sh->frames_armed >= sh->max_armed) trip(sh, RL_TRIP_MAXARMED);
#endif
    }
    if (!sh->arm) {
        if (sh->state == RL_ST_RUNNING) return cleanup(sh);
        return 0;
    }
    if (sh->state != RL_ST_RUNNING) {               /* first armed frame */
        if (w0_busy(sh)) {                          /* W0 not at rest: never armed, Sony untouched */
            if (++sh->first_busy >= 2u) trip(sh, RL_TRIP_FIRST_BUSY);
            return 0;
        }
        if (!bounds_ok(sh)) { trip(sh, RL_TRIP_BOUNDS); return 0; }
        save_regs(sh);
#ifdef RL_V48
        if (sh->saved_pig[RL_SAVE_I478] != 0x00010100u || sh->saved_pig[RL_SAVE_IC68] != 0x00010001u) {
            trip(sh, RL_TRIP_ROUTE);                /* v4.8: unknown routing state: nothing written, never armed */
            return 0;
        }
#endif
        sh->cur_slot = NONE;
        sh->phase = RL_PH_IDLE;
        sh->clean_wait = 0;
        sh->stop_phase = 0;
        sh->stop_tries = 0;
        sh->div = sh->step - 1u;                    /* this first start prepares, the next one starts W0 */
        sh->busy_run = 0;
        sh->state = RL_ST_RUNNING;
        first = 1;
    } else if (sh->phase == RL_PH_STARTED) {
        if (w0_busy(sh)) {                          /* W0 has not finished the previous frame */
            sh->lost_busy++;
            sh->lost_pending++;
            sh->seq++;
            if (sh->busy_trip && ++sh->busy_run >= sh->busy_trip) {   /* reading changed under W0 */
                trip(sh, RL_TRIP_BUSY);
                return cleanup(sh);
            }
            return 1;
        }
        sh->busy_run = 0;
        take_previous(sh, 1);
        REG(PIG, 0x004u) = 0x8u;                    /* W0 path off: run then clock */
        REG(PIG, 0x00Cu) = 0x8u;
    }
    {   /* divider: d == 0 start, d == step - 1 prepare, else skip ; Sony's W1 stays skipped every start */
        uint32_t d = sh->div;
        int p;
        sh->div = (d + 1u >= sh->step) ? 0u : d + 1u;
        if (first && PIPE(sh)) sh->div = 0u;    /* v4: first start prepares, the next one starts */
        if (d == 0u && !first) {
            if (sh->phase == RL_PH_PREPARED) return start_w0(sh);
            if (PIPE(sh)) {                     /* v4: nothing ready (end of W0 too late, ring full) */
                sh->miss_prep++;
                sh->lost_pending++;
                sh->seq++;
                p = prepare(sh, 1);                 /* late: the next id4 starts it */
                if (p < 0) return cleanup(sh);
                if (p > 0) sh->prep_late++;
                return 1;
            }
            return start_w0(sh);                    /* v3: refuses and counts if not prepared */
        }
        sh->seq++;
        sh->skipped++;                              /* not a taken frame (prepare or divider) */
        if (sh->phase == RL_PH_IDLE && (first || PIPE(sh) || d + 1u == sh->step)) {
            p = prepare(sh, 1);
            if (p < 0) return cleanup(sh);
            if (p == 0 && !PIPE(sh)) sh->lost_pending++;
        }
        return 1;
    }
}
#endif
