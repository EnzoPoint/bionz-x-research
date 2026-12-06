/* rb_core.h -- trigger logic of RawLive V57 (start / stop a RAW clip with a button). Offline, never run on a camera.
 * Design: video-raw/rawlive/ETUDE-BOUTON-REC.md ; prototype: video-raw/rawlive/rec-bouton/ (unchanged).
 *
 * Changes from the prototype (06/12/2026, V57):
 *   - trigger chosen in the mod menu: C1 (default) or C2 listened without swallowing, or REC swallowed ;
 *   - in C1 / C2 mode REC goes to Sony: a REC press during a clip asks a clean stop (Sony films then) ;
 *   - MENU, Playback, Fn, S2 are swallowed during a clip in REC mode only ; in C1 / C2 mode MENU and
 *     Playback reach Sony and ask a clean stop ; the mode dial always reaches Sony and asks a clean stop ;
 *   - `live` gate: before the worker is ready the hook only passes ; no menu-state guess any more (the worker
 *     refuses a start from the id4 rate, which stops with Sony's menu or playback) ;
 *   - watchdog counter ; rb_resync() drops presses made while a clip was being stopped.
 *
 * Two halves, no syscall, no libc, host-testable (build-v57/test_rb57.c):
 *   rb_on_event()  runs in the EventManager::push hook (Sony's input thread): reads the event id, updates a few
 *                  words, says SWALLOW or PASS. Never blocks, never writes Sony memory.
 *   rb_poll()      runs in the RawLive worker loop: one command, START, STOP or REFUSE. */
#ifndef RB_CORE_H
#define RB_CORE_H
#include <stdint.h>

/* Event ids, ILCE-6400 8.2.5.7 (arcade/docs/TOUCHES-A6400.md, A-2-camera.md, A-10-molette.md). */
#define RB_MOVIE_PRESS    0x15010042u      /* MOVIE family 0x1501004s: emulator trace and Arcade test chart, KeyLog [NV] */
#define RB_C1_PRESS       0x150102b2u      /* KeyLog 02/12, with 0x15010322 (second code of the same press, ignored) */
#define RB_C2_PRESS       0x150100f2u      /* KeyLog 02/12 (C2, "trash") */
#define RB_MENU_PRESS     0x15010102u
#define RB_MENU_RELEASE   0x15010101u
#define RB_PLAY_PRESS     0x150100e2u
#define RB_PLAY_RELEASE   0x150100e1u
#define RB_FN_PRESS       0x15010112u
#define RB_FN_RELEASE     0x15010111u
#define RB_S2_PRESS       0x15010032u
#define RB_S2_RELEASE     0x15010031u
#define RB_EV_SCREEN      0x15070010u      /* screen-change announcement (A-9) */
#define RB_EV_MODE_DIAL   0x15070050u      /* mode dial (KeyLog 02/12b, A-10) */
#ifdef RL_V64
/* v6.4: eye sensor (key 0x708B, viewUnified2 bases 0x15070060 / 0x15070070 / 0x15070180 ; + 2 eye present, + 1 eye gone ;
 * KeyLog 04/12 lines 725..752 ; ETUDE-BASCULE-VISEUR section 1.1) */
#define RB_IS_EYE(id)     (((id) & ~0x3u) == 0x15070060u || ((id) & ~0x3u) == 0x15070070u || ((id) & ~0x3u) == 0x15070180u)
#endif

#define RB_DEBOUNCE_MS    400u             /* trigger press closer than this to the previous one: ignored */
#define RB_ANNOUNCE_MS    100u             /* announcement swallowed only this close to a swallowed key */
#define RB_WATCHDOG_MS    3000u            /* worker silent: the hook gives every event back to Sony */

enum { RB_TRIG_C1 = 0, RB_TRIG_C2 = 1, RB_TRIG_REC = 2 };
enum { RB_PASS = 0, RB_SWALLOW = 1 };
enum { RB_CMD_NONE = 0, RB_CMD_START, RB_CMD_STOP, RB_CMD_REFUSE };
enum { RB_WHY_NONE = 0, RB_WHY_TRIG, RB_WHY_MENU, RB_WHY_PLAY, RB_WHY_DIAL, RB_WHY_SONYREC };
enum { RB_REF_NONE = 0, RB_REF_NOT_READY, RB_REF_NOT_24P, RB_REF_SONY_REC };
#ifdef RL_V60
#define RB_PREP_MAX_MS    60000u           /* prep longer than this (30 s menu wait + margin): keys back to Sony */
enum { RB_CMD_PENDING = 4, RB_CMD_CANCEL = 5 };     /* v6.0: start queued (shown), queued start cancelled */
enum { RB_RDY_WAIT = 0, RB_RDY_OK, RB_RDY_NOT_CLEAN, RB_RDY_NOT_24P };   /* readiness given to rb_poll60 */
#define RB_REF_CANCEL 4u
#endif
#ifdef RL_V62
#define RB_S1_PRESS       0x15010022u      /* half press S1 (TOUCHES-A6400.md: 0x15010022 + 0x15010242 + 0x150102a2) */
#define RB_WHY_DISP       6u               /* v6.2: display reconfiguring (LCD / viewfinder), asked by the watch thread */
#define RB_PEND_MAX_MS    5000u            /* v6.2: a press queued during a display window is dropped after this */
#endif

struct rb_state {
    /* set once before live */
    uint32_t trig;                        /* RB_TRIG_* */
    volatile uint32_t live;               /* 1 while the worker is in its ready / clip loops */
    /* written by the hook, read by the worker */
    volatile uint32_t presses;            /* counted trigger press edges (after debounce) */
    volatile uint32_t stop_why;           /* RB_WHY_* asked by the hook while recording, 0 none */
    volatile uint32_t swallowed, passed, wd_passes;
    uint32_t last_trig_ms, last_swallow_ms, swallow_release; /* hook private */
    /* written by the worker, read by the hook */
    volatile uint32_t recording;          /* 1 between START and the end of STOP */
    volatile uint32_t beat_ms;            /* worker heartbeat */
    /* worker private */
    uint32_t seen_presses;
#ifdef RL_V60
    /* v6.0: from rl_on (push hook live) to the first ready, REC is queued, never given to Sony, unless Sony films */
    volatile uint32_t prep;               /* 1 while the worker prepares (before live) */
    volatile uint32_t sony_rec;           /* written by the watch thread: Sony films (id4 45..50 Hz or IRQ 36 >= 80/s) */
    volatile uint32_t sony_known;         /* 1 once the watch thread has 0.5 s of samples */
    volatile uint32_t watch_ms;           /* watch thread heartbeat (prep watchdog) */
    uint32_t prep_t0_ms;                  /* prep start (hard cap) */
    volatile uint32_t passed_sony;        /* REC presses given to Sony because Sony films */
    uint32_t said_presses;                /* worker private: presses already announced as pending */
#endif
#ifdef RL_V62
    volatile uint32_t s1_ms, dial_ms;     /* v6.2: stamps of the last S1 press / mode-dial event (hook), read by rd62 */
    uint32_t pend_ms;                     /* worker private: when the queued press was announced (PENDING) */
#endif
#ifdef RL_V63
    volatile uint32_t scr_ms;             /* v6.3: stamp of the last screen announcement 0x15070010 not following a swallowed key */
#endif
#ifdef RL_V64
    volatile uint32_t eye_ms, eye_on;     /* v6.4: stamp of the last eye sensor event (base + 1 / + 2), 1 eye present */
#endif
};

void     rb_init(struct rb_state *s, uint32_t trig, uint32_t now_ms);
int      rb_is_trigger(const struct rb_state *s, uint32_t id);
int      rb_on_event(struct rb_state *s, uint32_t id, uint32_t now_ms);
/* cleaned: stub CLEANED or idle, no w0_stuck, no guard trip ; rate24: id4 rate of the last window in the 24p window ;
 * sony_rec: Sony seems to be filming (IRQ 37 moving) */
int      rb_poll(struct rb_state *s, uint32_t now_ms, int cleaned, int rate24, int sony_rec, uint32_t *why);
void     rb_resync(struct rb_state *s);
#ifdef RL_V60
/* v6.0 worker side. rdy: RB_RDY_* ; sony_rec: Sony films now. A press while not ready stays queued (PENDING, said once),
 * an even number of presses before ready cancels it (CANCEL) ; never a START while Sony films ; a clip stops if it does. */
int      rb_poll60(struct rb_state *s, uint32_t now_ms, int rdy, int sony_rec, uint32_t *why);
#endif
#ifdef RL_V62
/* v6.2 worker side: a press queued (PENDING) for more than max_ms is dropped ; 1 if it was. */
int      rb_expire62(struct rb_state *s, uint32_t now_ms, uint32_t max_ms);
#endif
#endif
