/* rd64.h -- RawLive V64: pause, resume and step 2 of a RAW clip around display and cadence changes (LCD / viewfinder /
 * S1). Offline, never run on a camera. Pure C, no syscall, host-testable (build-v64/test_rd64.c). Called every 100 ms by
 * the watch thread (rl_v60.c), right after rd62_step, in place of rd63_step.
 *
 * Camera 06/12 14:58, V63 (owner's camera log, not in the repository):
 *   - every REC press gave a screen announcement 0x15070010 about 70 ms after the clip start: pause why=0x10 at once ;
 *     clips 12 and 13 then ended with 0 views (the stub had not run yet, state IDLE, resume refused, why=24) ; two more
 *     why=0x10 pauses in clip 15 with a steady 24 Hz (n=3, n=4). V64: the announcement never pauses (logged only).
 *   - in the viewfinder the cadence is a steady id4 47.4..48.7 Hz with IRQ 36 94..97/s (2.0 per id4) and IRQ 37 = 0 ;
 *     V63 kept "PAUSE" for 13 s (clip 14) and 18 s (clip 15). V64: capture resumes there in mode B with the stub pipeline
 *     off (2 id4 per view, about 24 views/s, the same W0 load per second as 1 view per id4 at 24 Hz).
 *   - resume after 2 s of clean 24p was felt slow. V64: 0.7 s of a clean class (0.3 s window, then 0.5 s window too).
 *   - S1 half press: 0x15010022, then the cadence goes to about 47 Hz. V64: the capture goes to step 2 at the press
 *     (pipeline off at once) and goes on through the rise instead of pausing ; the starvation guards stay on.
 *
 * Running capture, a pause is asked by the first of:
 *   HARD    id4 under 15 Hz over 0.5 s (after the arming grace) or IRQ 37 >= 2 in 0.5 s ;
 *   HI      step 1: id4 >= 34 Hz over 0.5 s on 3 samples (cadence leaves 24p: viewfinder) ;
 *           step 2: id4 >= 52 Hz over 0.5 s on 3 samples (above the viewfinder cadence) ;
 *   LO      armed at step 2 by a viewfinder resume (not S1): id4 under 40 Hz on 3 samples (back to the rear screen ; V62
 *           C0011 starved right after such a return, so the return is a clean pause and a step 1 resume) ;
 *   RATIO   IRQ 36 per id4 under 1.55 on 3 samples, id4 >= 15 Hz, 0.5 s after the arming ;
 *   RATIO3  IRQ 36 per id4 under 1.6 over 0.3 s on 2 samples (ETUDE-BASCULE-VISEUR: 1.3..1.4 in the last second of V62
 *           C0011 ; always 2.0 at 24 and 48 Hz ; counting steps give at worst 13 / 8 = 1.62 at 24 Hz) ;
 *   BUSY    lost_busy up by 3 or more within 1 s, or by 2 within 0.5 s (W0 busy at two takes in a row) ;
 *   EYE     an eye sensor event (push 0x15070061/62, 0x15070071/72, 0x15070181/82, ETUDE-BASCULE-VISEUR S-A): the pause
 *           starts before Sony switches the display.
 * Paused, a resume is allowed once a class holds for RD64_RUN_MS: id4 over 0.3 s in the class on every sample, id4 over
 * 0.5 s in the same class at the end, IRQ 37 = 0, IRQ 36 per id4 1.8..2.2 over 0.5 s, the eye state unchanged for 500 ms
 * and consistent with the class (eye present: EVF, eye gone: 24P ; any class after 2 s of a stable eye state, for
 * FINDER/MONITOR set to Monitor and for a hand in front of the sensor). id4 at 0 (no class): stay paused. Classes: 24P (21..28 Hz, step 1) and EVF
 * (45..50 Hz, step 2, only if RD64_EVF_RESUME). A RATIO / BUSY pause less than RD64_FAIL_MS after a resume is a failed
 * resume ; after RD64_FAIL_MAX of them no resume until the class changes (VISEUR shown, sound goes on). */
#ifndef RD64_H
#define RD64_H
#include <stdint.h>

#ifndef RD64_EVF_RESUME
#define RD64_EVF_RESUME    1u          /* internal flag, no menu: 0 = V63 behaviour in the viewfinder (stay paused) */
#endif
#ifdef RL_V69
/* v6.9: menu "Viseur" (Pause | Continu (essai)) read at each clip start ; the viewfinder class exists when either is on */
static uint32_t rd69_evf(void);
#define RD64_EVF_CLASS (RD64_EVF_RESUME || rd69_evf())
#else
#define RD64_EVF_CLASS RD64_EVF_RESUME
#endif
#ifndef RD64_S1_ADAPT
#define RD64_S1_ADAPT      1u          /* internal flag, no menu: 0 = S1 handled by the cadence rules only (HI pause) */
#endif
#define RD64_COLLAPSE_MHZ  15000u
#define RD64_IRQ37_MIN     2u
#define RD64_HI_MHZ        34000u
#define RD64_HI2_MHZ       52000u
#define RD64_LO_MHZ        40000u
#define RD64_HI_N          3u
#define RD64_RATIO_MIN     155u        /* IRQ 36 per id4 x 100 */
#define RD64_RATIO_OK      180u        /* resume: IRQ 36 per id4 1.8 .. 2.2 (ETUDE-BASCULE-VISEUR section 6) */
#define RD64_RATIO_OKHI    220u
#define RD64_RATIO3_MIN    160u        /* over 0.3 s */
#define RD64_RATIO3_N      2u
#define RD64_BUSY2_N       2u
#define RD64_BUSY2_W       5u          /* samples (0.5 s) */
#define RD64_EYE_MS        500u
#define RD64_EYE_ANY_MS    2000u
#define RD64_RATIO_N       3u
#define RD64_RATIO_MIN_MHZ 15000u
#define RD64_BUSY_N        3u
#define RD64_BUSY_W        10u         /* samples (1 s) */
#define RD64_GRACE_MS      1000u
#define RD64_RGRACE_MS     500u
#define RD64_R24_LO        21000u
#define RD64_R24_HI        28000u
#define RD64_R48_LO        45000u
#define RD64_R48_HI        50000u
#define RD64_RUN_MS        700u        /* V63: 2000 */
#define RD64_FAIL_MS       4000u
#define RD64_FAIL_MAX      2u
#define RD64_CAD_MS        1000u
#define RD64_CAD_TOL       3000u
#define RD64_S1_MIN_MS     1500u       /* step 2 of an S1 kept at least this long after the press */

enum { RD64_WHY_HARD = 1u, RD64_WHY_HI = 2u, RD64_WHY_RATIO = 4u, RD64_WHY_BUSY = 8u, RD64_WHY_LO = 32u, RD64_WHY_EYE = 64u };
enum { RD64_K_NONE = 0, RD64_K_ECRAN = 1, RD64_K_CADENCE = 2, RD64_K_VISEUR = 3 };
enum { RD64_C_NONE = 0, RD64_C_24P = 1, RD64_C_EVF = 2 };
enum { RD64_EV_PAUSE = 1u, RD64_EV_RESUME_OK = 2u, RD64_EV_KIND = 4u, RD64_EV_BLOCK = 8u, RD64_EV_UNBLOCK = 16u,
       RD64_EV_RUN_BROKEN = 32u, RD64_EV_FAIL = 64u, RD64_EV_SCREEN = 128u, RD64_EV_S1 = 256u, RD64_EV_S1_END = 512u, RD64_EV_EYE = 1024u };

struct rd64_in {
    uint32_t t;                     /* ms */
    uint32_t recording, paused;     /* RAW clip open ; capture paused by the worker */
    uint32_t t_arm, resumed;        /* ms of the last arming (clip start or resume) ; 1 if that arming was a resume */
    uint32_t step;                  /* step of the running capture: 1 (pipeline allowed) or 2 (viewfinder resume) */
    uint32_t ok3, m3, ok5, m5, ok10, m10;   /* id4 mHz over 0.3 s, 0.5 s and 1 s (valid flags) */
    uint32_t h36, i37;              /* IRQ 36 per s over 0.5 s, IRQ 37 count over 0.5 s */
    uint32_t h36_3;                 /* IRQ 36 per s over 0.3 s */
    uint32_t lost_busy;             /* stub counter */
    uint32_t scr_ms;                /* stamp of the last screen announcement (logged only, never a pause) */
    uint32_t s1_ms;                 /* stamp of the last S1 press (rb_core) */
    uint32_t eye_ms, eye_on;        /* stamp of the last eye sensor event (0: none yet) ; 1 eye present, 0 gone */
};

struct rd64 {
    uint32_t req, why;              /* pause asked (level, cleared once the worker is paused), its reasons */
    uint32_t hi_n, lo_n, ratio_n, ratio3_n;
    uint32_t bh[RD64_BUSY_W], bi, bn;
    uint32_t last_scr, last_s1, scr_n, last_eye, eye_n;
    uint32_t s1, t_s1, r24, t_r24;  /* S1 step 2 (level, read by the worker) ; clean 24p run that ends it */
    uint32_t run, run_cls, t_run0, resume_ok, resume_step;
    uint32_t kind, cad, t_cad0;
    uint32_t fail_n, fail_cls, blocked, was_paused, arm_cls;
    uint32_t pauses, fails, s1_n;
};

void     rd64_init(struct rd64 *d);
uint32_t rd64_step(struct rd64 *d, const struct rd64_in *in);   /* returns RD64_EV_* bits of this step */
uint32_t rd64_class(uint32_t mhz);
#endif
