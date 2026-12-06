/* rd62.h -- RawLive V62: display-reconfiguration window and stricter "Sony films" detector. Offline, never run on a camera.
 * Pure C, no syscall, host-testable (build-v62/test_rd62.c). Called every 100 ms by the watch thread (rl_v60.c).
 *
 * Camera 06/12 14:00 (V61 log rawlive-journal-20261206-140056): around an LCD / viewfinder switch Sony reconfigures its
 * display pipeline: id4 falls to 0 for seconds, then reads 10..47 Hz, IRQ 36 reaches 238/s and IRQ 37 about 150/s.
 * After a half press (S1: 0x15010022 + 0x15010242 + 0x150102a2, arcade/docs/TOUCHES-A6400.md, NOT an eye-sensor event)
 * id4 also climbs to 47 Hz with IRQ 36 at 95/s and IRQ 37 at 0, exactly the V60 "Sony films" signature (12:38 log).
 *
 *   hard window: id4 < 15 Hz over 0.5 s (collapse) or IRQ 37 >= 2 in 0.5 s. A RAW clip stops at once (after its first
 *                second for a collapse) ; arming is blocked until id4 stays in 21..28 Hz with IRQ 37 at 0 for 1 s,
 *                then 2 s more (settle) ; then the window closes (REARM).
 *   soft window: an S1 press, a mode-dial event, the end of a RAW clip. Never stops a clip, never blocks arming by
 *                itself ; it only freezes the Sony detector ; it closes after 1 s of 21..28 Hz.
 *   Sony films: outside any window, id4 45..50 Hz over 1 s, IRQ 36 >= 85/s, IRQ 37 = 0, held 1 s (10 samples) ;
 *               during a RAW clip id4 >= 45 Hz over 0.5 s and 1 s, IRQ 37 = 0, and only with C1 / C2 (with REC as the
 *               trigger, REC never reaches Sony during a clip, so Sony cannot start filming then).
 *               Inside a window the answer is frozen: no new detection, no clearing either (a Sony film met before
 *               the window keeps REC Sony's), except once 24p is proven (settle) or the soft window closes on 24p. */
#ifndef RD62_H
#define RD62_H
#include <stdint.h>

#define RD62_COLLAPSE_MHZ  15000u
#define RD62_IRQ37_MIN     2u          /* IRQ 37 per 0.5 s: always 0 in standby, in our clips and in Sony's film */
#define RD62_R24_LO        21000u
#define RD62_R24_HI        28000u
#define RD62_SONY_LO       45000u
#define RD62_SONY_HI       50000u
#define RD62_SONY_IRQ36    85u
#define RD62_SONY_N        10u         /* samples (100 ms apart) of signature before "Sony films" */
#define RD62_SONY_OFF_N    5u          /* samples without it before "Sony stopped" (outside a window) */
#define RD62_STABLE_MS     1000u
#define RD62_SETTLE_MS     2000u
#define RD62_CLIP_GRACE_MS 1000u       /* collapse ignored in the first second of a RAW clip */
#define RD62_END_HOLD_MS   1000u       /* no Sony signature counted in the first second after a RAW clip */

enum { RD62_W_NONE = 0, RD62_W_SOFT = 1, RD62_W_HARD = 2 };
enum { RD62_WHY_COLLAPSE = 1u, RD62_WHY_IRQ37 = 2u, RD62_WHY_S1 = 4u, RD62_WHY_DIAL = 8u, RD62_WHY_CLIPEND = 16u };
enum { RD62_EV_OPEN = 1u, RD62_EV_SOFT = 2u, RD62_EV_STABLE = 4u, RD62_EV_REARM = 8u, RD62_EV_SONY = 16u,
       RD62_EV_STOP = 32u, RD62_EV_SOFT_END = 64u, RD62_EV_BACK = 128u };

struct rd62_in {
    uint32_t t;                 /* ms */
    uint32_t ok5, m5;           /* id4 mHz over about 0.5 s (valid flag) */
    uint32_t ok10, m10;         /* id4 mHz over about 1 s */
    uint32_t h36;               /* IRQ 36 per s over 0.5 s */
    uint32_t i37;               /* IRQ 37 count over 0.5 s */
    uint32_t s1_ms, dial_ms;    /* last S1 press / mode-dial event stamps from the push hook (0: none yet) */
    uint32_t recording, clip_t0, rec_end;   /* RAW clip running ; its start ; last clip end (0: none) */
    uint32_t trig_rec;          /* REC is the trigger */
};

struct rd62 {
    uint32_t win, settle, why;  /* window kind, 1 once 24p held 1 s (hard: settle running), reasons since it opened */
    uint32_t t_open, t_run0, t_settle0, run;
    uint32_t sony, sig_n, off_n;
    uint32_t last_s1, last_dial, last_rec, last_end;
    uint32_t opens, stops, rearms;
};

void     rd62_init(struct rd62 *d);
uint32_t rd62_step(struct rd62 *d, const struct rd62_in *in);   /* returns RD62_EV_* bits of this step */
/* Readiness for rb_poll60 (RB_RDY_*): hard window = wait ; soft window and not 24p = wait (the press stays queued) ;
 * else as V60 (rate unknown or stub not clean = wait / not clean, then 24p or not). */
int      rd62_rdy(const struct rd62 *d, int rate_known, int cleaned, int rate24);
#endif
