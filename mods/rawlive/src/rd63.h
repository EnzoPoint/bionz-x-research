/* rd63.h -- RawLive V63: pause and resume a RAW clip around a display switch (LCD / viewfinder). Offline, never run on
 * a camera. Pure C, no syscall, host-testable (build-v63/test_rd63.c). Called every 100 ms by the watch thread
 * (rl_v60.c), right after rd62_step.
 *
 * Sony keeps filming when the user switches the rear screen and the viewfinder ; V63 keeps the RAW clip open too:
 * capture paused (clean disarm, W0 and route back before Sony reconfigures), clip folder, file numbering, sound and the
 * REC screen go on, capture re-armed in mode B in the same clip once the display is clean 24p again.
 *
 * Camera 06/12, V62, clip C0011 (owner's camera log, not in the repository, RLF headers): the viewfinder switch made NO id4
 * collapse and NO IRQ 37, so V62 never fired ; the clip went on in the viewfinder mode and the camera rebooted about
 * 5 s later. Per file (V52 window, about 0.5 s): normal id4 23.2..25.1 Hz with IRQ 36 46..49/s (2.0 per id4), short
 * dips 18.4..20.0 Hz with IRQ 36 34..35/s (1.72..1.85 per id4) ; at 26.5 s id4 37.5, 47.8, 48.4, 36.6, 47.4 Hz with
 * IRQ 36 65..96/s (1.78..2.02 per id4) for about 3.7 s ; then id4 23.4 and 28.5 Hz with IRQ 36 only 30 and 40/s
 * (1.28 and 1.40 per id4), lost_busy +2..3 per file (every 0.3 s), view rate 12.5 Hz, then the reboot.
 *
 * A pause is asked, during an armed RAW clip, by the first of:
 *   HARD    id4 under 15 Hz over 0.5 s (after the arming grace) or IRQ 37 >= 2 in 0.5 s (V62 triggers, own copy) ;
 *   HI      id4 >= 34 Hz over 0.5 s on 3 samples in a row (300 ms), after the grace (viewfinder 37..48 Hz in C0011 ;
 *           catch-up windows of 30.9..32.9 Hz seen in clips that went on: V56 C0001, V62 C0008) ;
 *   RATIO   IRQ 36 per id4 under 1.55 on 3 samples in a row, id4 >= 15 Hz, 0.5 s after the arming (W1 starving ; no window
 *           under 1.72 in the reels V55 C0021, V56 C0001, V57 C0002 / C0003, V62 C0008, nor in C0011 before the switch) ;
 *   BUSY    lost_busy up by 3 or more within 1 s ;
 *   SCREEN  a screen-change announcement (0x15070010) not following a swallowed key [NV: not proven to come with
 *           the eye sensor ; it also comes with MENU and the mode dial, which already end a clip].
 * Resume allowed when, for RD63_RUN_MS, id4 is 21..28 Hz over 0.5 s and 1 s, IRQ 37 = 0, IRQ 36 >= 1.7 per id4, no
 * screen announcement. A starvation pause (RATIO / BUSY) less than RD63_FAIL_MS after a resume is a failed resume ;
 * after RD63_FAIL_MAX of them no resume until the display changes again (VISEUR shown, sound goes on). */
#ifndef RD63_H
#define RD63_H
#include <stdint.h>

#define RD63_COLLAPSE_MHZ  15000u
#define RD63_IRQ37_MIN     2u
#define RD63_HI_MHZ        34000u      /* reels: catch-up windows 30.9..32.9 Hz in clips that went on (V56 C0001, V62 C0008) */
#define RD63_HI_N          3u
#define RD63_RATIO_MIN     155u        /* IRQ 36 per id4 x 100 */
#define RD63_RATIO_OK      170u
#define RD63_RATIO_N       3u
#define RD63_RATIO_MIN_MHZ 15000u
#define RD63_BUSY_N        3u
#define RD63_BUSY_W        10u         /* samples (1 s) */
#define RD63_GRACE_MS      1000u       /* id4 rate (HI, collapse) ignored in the first second after an arming */
#define RD63_RGRACE_MS     500u        /* ratio ignored in the first 0.5 s (its 0.5 s window straddles the arming) */
#define RD63_R24_LO        21000u
#define RD63_R24_HI        28000u
#define RD63_RUN_MS        2000u       /* V62: 1 s + 2 s settle before a new clip ; V63: 1 s + 1 s before a resume */
#define RD63_FAIL_MS       4000u
#define RD63_FAIL_MAX      2u
#define RD63_CAD_MS        1000u
#define RD63_CAD_TOL       3000u       /* |id4 0.5 s - id4 1 s| under this: a steady cadence */

enum { RD63_WHY_HARD = 1u, RD63_WHY_HI = 2u, RD63_WHY_RATIO = 4u, RD63_WHY_BUSY = 8u, RD63_WHY_SCREEN = 16u };
enum { RD63_K_NONE = 0, RD63_K_ECRAN = 1, RD63_K_CADENCE = 2, RD63_K_VISEUR = 3 };
enum { RD63_EV_PAUSE = 1u, RD63_EV_RESUME_OK = 2u, RD63_EV_KIND = 4u, RD63_EV_BLOCK = 8u, RD63_EV_UNBLOCK = 16u,
       RD63_EV_RUN_BROKEN = 32u, RD63_EV_FAIL = 64u };

struct rd63_in {
    uint32_t t;                     /* ms */
    uint32_t recording, paused;     /* RAW clip open ; capture paused by the worker */
    uint32_t t_arm, resumed;        /* ms of the last arming (clip start or resume) ; 1 if that arming was a resume */
    uint32_t ok5, m5, ok10, m10;    /* id4 mHz over 0.5 s and 1 s (valid flags) */
    uint32_t h36, i37;              /* IRQ 36 per s over 0.5 s, IRQ 37 count over 0.5 s */
    uint32_t lost_busy;             /* stub counter */
    uint32_t scr_ms;                /* stamp of the last screen announcement not following a swallowed key (0: none) */
};

struct rd63 {
    uint32_t req, why;              /* pause asked (level, cleared once the worker is paused), its reasons */
    uint32_t hi_n, ratio_n;
    uint32_t bh[RD63_BUSY_W], bi, bn;
    uint32_t last_scr;
    uint32_t run, t_run0, resume_ok;
    uint32_t kind, cad, t_cad0;
    uint32_t fail_n, blocked, was_paused;
    uint32_t pauses, fails;
};

void     rd63_init(struct rd63 *d);
uint32_t rd63_step(struct rd63 *d, const struct rd63_in *in);   /* returns RD63_EV_* bits of this step */
/* Views missing over a pause of us microseconds at the 23.976 views per s target, rounded. */
uint32_t rd63_gap_views(uint64_t us);
#endif
