/* rd65.h -- RawLive V65: rd64 (see rd64.h) with fewer visible gaps in the viewfinder. Offline, never run on a camera.
 * Pure C, no syscall, host-testable (build-v65/test_rd65.c). Called every 100 ms by the watch thread (rl_v60.c) in place
 * of rd64_step. Every rd64 rule is kept unless written below.
 *
 * Camera 06/12 15:31, V64 (owner's camera log, not in the repository), clip 17: eye -> EYE pause ->
 * resume at step 2 after 1.3 s (0.7 s of 45..50 Hz) -> 0.5 s later BUSY pause (id4 dipped to 27..31 Hz, lost_busy +3) ->
 * resume -> BUSY pause again (lost_busy +2, id4 40..46 Hz, then 23 Hz with the eye still there) -> eye gone -> step 1.
 * 3 gaps, 5.6 s in 23 s. The stub was never stuck (busy_trip 3 never reached, no guard trip).
 *
 *   EVF settle  a resume in the viewfinder class (45..50 Hz) needs RD65_EVF_RUN_MS of the class on every sample (V64:
 *               700 ms) ; a step 1 resume coming back from the viewfinder (last arming class EVF) needs RD65_BACK_RUN_MS.
 *   slow cycle  at step 2 after a viewfinder resume, W0 still busy at the take id4 makes the stub wait one more id4 and
 *               take there (start N, take N+2: one view per 3 id4, about 16 views/s at 48 Hz ; rl_stub.c frame_body,
 *               busy_run < busy_trip 3). V64 paused on it (BUSY) ; V65 calls it the slow cycle and goes on. The pause
 *               comes only from RATIO, HARD, HI, EYE, or from W0 busy beyond the slow cycle: over 1 s more busy id4 than
 *               views started + RD65_SLOW_EXTRA, with at least RD65_SLOW_LB_MIN busy id4. Back to the normal cycle
 *               after RD65_SLOW_CLEAN_MS without a new busy id4 and with the cadence in the EVF class.
 *   EVF dip     LO (id4 under 40 Hz on 3 samples at step 2) with the eye still present (last eye event = present):
 *               Sony's viewfinder cadence dip (log: 23..31 Hz with the eye there) ; slow cycle, no pause ; RATIO and
 *               HARD stay armed. With the eye gone or never seen (FINDER/MONITOR by hand), LO pauses as in V64. */
#ifndef RD65_H
#define RD65_H
#include "rd64.h"

#define RD65_EVF_RUN_MS     1300u      /* V64: 700 ; the log shows Sony's viewfinder cadence moving for 1 to 2 s */
#define RD65_BACK_RUN_MS    1000u      /* step 1 resume right after the viewfinder (log: 21.4..29 Hz windows after it) */
#define RD65_SLOW_LB_MIN    4u
#define RD65_SLOW_EXTRA     2u
#define RD65_SLOW_CLEAN_MS  3000u

enum { RD65_EV_SLOW_ON = 2048u, RD65_EV_SLOW_OFF = 4096u, RD65_EV_DIP = 8192u };
enum { RD65_SLOW_BUSY = 1u, RD65_SLOW_DIP = 2u };
#ifdef RL_V66
#define RD66_UNBLOCK_SAME_MS 3000u     /* v6.6: failed class steady again this long: one more try */
#define RD66_K_EYE 4u                  /* v6.6: paused with the eye at the viewfinder ("VISEUR : PAUSE / RAW A L'ECRAN") */
#endif
#ifdef RL_V67
#define RD67_UNBLOCK_MAX 2u            /* v6.7 (audit V66 #1): unblocks by the cadence per clip ; then blocked until the clip ends */
#endif

struct rd65_in {
    struct rd64_in b;               /* same inputs as rd64 */
    uint32_t armed;                 /* stub frames_armed (views started) */
};

struct rd65 {
    /* rd64 fields, same names (rl_v60.c, rl_v63.c read them) */
    uint32_t req, why;
    uint32_t hi_n, lo_n, ratio_n, ratio3_n;
    uint32_t bh[RD64_BUSY_W], bi, bn;
    uint32_t last_scr, last_s1, scr_n, last_eye, eye_n;
    uint32_t s1, t_s1, r24, t_r24;
    uint32_t run, run_cls, t_run0, resume_ok, resume_step;
    uint32_t kind, cad, t_cad0;
    uint32_t fail_n, fail_cls, blocked, was_paused, arm_cls;
    uint32_t pauses, fails, s1_n;
    /* V65 */
    uint32_t ah[RD64_BUSY_W];       /* frames_armed history, same ring as bh */
    uint32_t slow, slow_why, t_slow_clean, lb_last;   /* slow cycle (level, read by the worker for the header), reasons */
    uint32_t slow_n, dip_n, busy_kept, run_need;      /* counters ; clean run needed for the current resume class */
    uint32_t dlb, darm;             /* last 1 s busy id4 and views started (logged) */
#ifdef RL_V66
    uint32_t ub_cls, t_ub0;         /* v6.6: other class held since t_ub0 (unblock only after RD64_RUN_MS of it) */
#endif
#ifdef RL_V67
    uint32_t unblocks, eye_clip;    /* v6.7: cadence unblocks in this clip ; an eye event was seen in this clip */
#endif
};

void     rd65_init(struct rd65 *d);
uint32_t rd65_step(struct rd65 *d, const struct rd65_in *in);   /* returns RD64_EV_* and RD65_EV_* bits */
#endif
