/* Host test of the V71.1 fixes (AUDIT-V71 #1, #2, #4, #5) and of the V71.2 ones (R1 to R4 of the "contre-verification"),
 * Mac only, no camera, no adb, no sudo. RL_V712 is on unless -DNO_V712 (V71.1 behaviour of the same source, bite run).
 * REAL code: v55_b_reset, v55_pipe_ctl (rl_mod.c), v71_silent_watch (rl_v60.c), the watch thread's S1 cut (rl_v60.c), the busy
 * flag around v59_son_tick (rl_mod.c), the message expiry (rl_v60.c) and the "ready" choice (rl_mod.c), copied unchanged out of
 * mod/ by gen_v711.py ; real rd64.c + rd65.c for the S1 events. Replicas (two lines each): the push hook at an S1 press
 * (sh->v55_pipe = 0, rb.s1_ms stamped), the watch thread copying d.s1 into v64_s1, the pause (pipeline off, arm 0) and the
 * resume (v55_b_reset). Fake clock in ms ; worker every 10 ms unless it sits in a card write ; watch every 100 ms.
 * clang -std=gnu11 -O1 -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -Imod -I<dir of v711_real.inc>
 *   -o t test_v711.c ; bite run: the same test on the V71.0 source (gen_v711.py writes the V71.0 behaviour where the
 *   fixed blocks do not exist), where the checks of A, A2, B, C and D must fail. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <stdint.h>
#define RL_V55 1
#define RL_V56 1
#define RL_V64 1
#define RL_V65 1
#define RL_V66 1
#define RL_V67 1
#define RL_V71S 1
#define RL_V71R 1
#define RL_V59 1
#ifndef NO_V712
#define RL_V712 1
#endif
#include "rl_shared.h"
#include "rd64.h"
#include "rd65.h"
#include "rd64.c"
#include "rd65.c"

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

#define DMB() do {} while (0)
#define DSB() do {} while (0)
static uint32_t now;                                   /* fake clock, ms */
static uint32_t now_ms32(void) { return now; }
static uint64_t rl_udiv64(uint64_t a, uint32_t b) { return a / b; }
typedef struct { char b[240]; int n; } lbuf;
static int verbose;
static void ls(lbuf *l, const char *s) { while (*s && l->n < 239) l->b[l->n++] = *s++; }
static void lkv(lbuf *l, const char *k, uint32_t v) { char t[64]; snprintf(t, sizeof t, " %s=%u", k, v); ls(l, t); }
static void lkx(lbuf *l, const char *k, uint32_t v) { char t[64]; snprintf(t, sizeof t, " %s=0x%08x", k, v); ls(l, t); }
static void lflush(lbuf *l) { l->b[l->n] = 0; if (verbose) printf("  %6u ms  %s\n", now, l->b); }
static uint32_t n_quick_log;
static void log1(const char *w, uint32_t v) { lbuf l; l.n = 0; ls(&l, w); lkx(&l, "v", v); lflush(&l); if (!strcmp(w, "v71_s1_quick_pipe_on")) n_quick_log++; }

static rl_shared SH;
static struct {
    rl_shared *sh;
    uint32_t v53_b, v53_c_b, v53_views, v53_early; uint64_t v53_t_b;
    uint32_t v55_wn, v55_wi, v55_armed_win, v55_fail_run, v55_pipe_tries, v55_pipe_on, v55_busy0, v55_avg_mhz, v55_view_mhz;
    uint64_t v55_t_stable;
    uint32_t v56_lb_hist[8], v56_lb_i, v52_rate_win, nslots;
    uint32_t v64_step, v64_s1, v64_s1_offs;
    uint32_t v71_s1_q, v71_fi, v71_fast_offs, v71_quick_ons, v71_ft[6], v71_fc[6];
    uint32_t v711_wt_s1_offs;
    struct { uint32_t s1_ms, recording, live, prep, presses, seen_presses; } rb;
    uint32_t files_ok, v71_fail, v71_files0, v71_file_ms, v71_armed0, v71_fail_n, clip_id;
    uint32_t v63_paused, v66_busy_ms, v67_drain, v60_clip_t0_ms;
    uint32_t v60_msg, v60_msg_until;
    struct { uint32_t s1; } v63_rd;                     /* the watch thread's rd65 state (S1 step 2 level) */
    uint32_t v71_idle_n, v712_t, v712_c, v712_lo, v712_last, v712_drops;
} ST;
#define S (&ST)
struct wq { uint32_t recording, paused; };
static uint32_t msg_last;
static void v60_msg(uint32_t code, uint32_t ms, const char *txt) { (void)txt; S->v60_msg = code; S->v60_msg_until = ms ? (now + ms) | 1u : 0u; msg_last = code; }
static void v59_son_tick(void);
#include "v711_real.inc"

/* ---- replicas ---- */
static void push_hook_s1(void) { SH.v55_pipe = 0u; S->rb.s1_ms = now | 1u; }    /* rl_event_push at 0x15010022 */
static uint64_t T(void) { return (uint64_t)now * 1000u; }                          /* worker clock in us */
static void worker_turn(void) { SH.calls_target = now * 24u / 1000u; v55_pipe_ctl(T(), 0, 0); }
static void reset_all(void) {
    memset(&ST, 0, sizeof ST); memset(&SH, 0, sizeof SH); S->sh = &SH; S->nslots = 12; S->v52_rate_win = 23976; now = 100;
    S->v64_step = 1; v55_b_reset(T());                                              /* arming: pipeline on (V56) */
}

/* A (audit #1): pause while the S1 step 2 holds the quick flag, resume, new press: the pipeline must not come back before
 * V711_S1_SEEN_MS after the press (the watch thread sees the press within 100 ms and puts step 2 back). */
static void test_a_pause(void) {
    uint32_t first_on = 0;
    reset_all();
    CHECK(SH.v55_pipe == 1u && S->v55_pipe_on == 1u);
    now = 1000; push_hook_s1();
    for (; now < 1300; now += 10) { if (now == 1100) S->v64_s1 = 1; worker_turn(); }   /* watch saw the press at 1100 */
    CHECK(S->v71_s1_q == 1u && SH.v55_pipe == 0u);
    /* pause at 1300 (watch: pipeline off, arm 0), step 2 forgotten while paused, resume at 2000 */
    SH.v55_pipe = 0u; SH.arm = 0; S->v64_s1 = 0;
    now = 2000; v55_b_reset(T());                                                   /* v63_resume */
    CHECK(S->v71_s1_q == 0u);
    CHECK(SH.v55_pipe == 1u);                                                       /* on from the arming */
    for (now = 2010; now < 2500; now += 10) worker_turn();
    now = 2500; push_hook_s1();                                                     /* new press */
    for (now = 2502; now < 3200; now += 10) {
        if (now >= 2600) S->v64_s1 = 1;                                             /* watch saw it at 2600 */
        worker_turn();
        if (SH.v55_pipe && !first_on) first_on = now;
    }
    if (first_on) printf("  A: pipeline back %u ms after the new press\n", first_on - 2500);
    CHECK(!first_on || first_on - 2500u >= V711_S1_SEEN_MS);
    CHECK(!first_on);                                                               /* still in step 2 at 3200: off */
}

/* A2 (audit #1, variant without pause): step 2 over, quick flag pending while the worker sits in a card write with the
 * pipeline off, new press during that write, the worker comes back 50 ms after the press, before the watch saw it. */
static void test_a2_pending(void) {
    uint32_t first_on = 0;
    reset_all();
    now = 1000; push_hook_s1();
    for (; now < 1600; now += 10) { if (now == 1100) S->v64_s1 = 1; worker_turn(); }
    S->v64_s1 = 0;                                                                  /* rd65: S1 step 2 over (s1_end) at 1600 */
    CHECK(S->v71_s1_q == 1u && SH.v55_pipe == 0u);
    now = 1650; push_hook_s1();                                                     /* worker in a card write 1600..1700 */
    for (now = 1700; now < 2400; now += 10) {
        if (now >= 1750) S->v64_s1 = 1;                                             /* watch saw the new press at 1750 */
        worker_turn();
        if (SH.v55_pipe && !first_on) first_on = now;
    }
    if (first_on) printf("  A2: pipeline back %u ms after the new press\n", first_on - 1650);
    CHECK(!first_on);
}

/* B (audit #2): S1, quick return, then Sony doubles to 50 Hz while the worker sits in a 3 s card write: the watch thread's
 * real rd65 re-halves (RD64_EV_S1) and its own cut must turn the pipeline off, without the worker. */
static void test_b_blocked(void) {
    struct rd65 d; struct rd65_in q;
    uint32_t rise = 2400, off_at = 0, on_at = 0, wb0 = 0, wb1 = 0, k;
    double id4 = 0; uint32_t hist_t[64], hist_c[64], hn = 0;
    reset_all(); rd65_init(&d); memset(&q, 0, sizeof q);
    for (now = 100; now <= 6000; now += 10) {
        uint32_t mhz = now >= rise ? 50000u : 23976u;
        id4 += mhz / 100000.0;
        SH.calls_target = (uint32_t)id4;
        if (now == 1000) push_hook_s1();
        if (now % 100u == 0) {                                                       /* watch thread */
            uint32_t m3 = 0, m5 = 0;
            hist_t[hn % 64] = now; hist_c[hn % 64] = (uint32_t)id4; hn++;
            if (hn > 5) {
                k = (hn - 4) % 64; m3 = (uint32_t)((uint64_t)(hist_c[(hn - 1) % 64] - hist_c[k]) * 1000000u / (now - hist_t[k]));
                k = (hn - 6) % 64; m5 = (uint32_t)((uint64_t)(hist_c[(hn - 1) % 64] - hist_c[k]) * 1000000u / (now - hist_t[k]));
            }
            q.b.t = now; q.b.recording = 1; q.b.paused = 0; q.b.t_arm = 100; q.b.step = 1;
            q.b.ok3 = q.b.ok5 = q.b.ok10 = hn > 11; q.b.m3 = m3; q.b.m5 = m5; q.b.m10 = m5;
            q.b.h36 = m5 / 500u; q.b.h36_3 = m3 / 500u; q.b.i37 = 0; q.b.lost_busy = 0; q.b.s1_ms = S->rb.s1_ms; q.armed = 0;
            uint32_t e4 = rd65_step(&d, &q);
            S->v64_s1 = d.s1; S->v63_rd.s1 = d.s1;
            { struct wq w = { 1u, 0u }; real_watch_s1_cut(e4, w); }
            if (d.req) { printf("  B: unexpected pause why 0x%x at %u\n", d.why, now); d.req = 0; }
        }
        if (SH.v55_pipe && now > 1000 && !on_at) on_at = now;
        if (!wb0 && on_at) { wb0 = now + 20; wb1 = wb0 + 3000; }                       /* worker blocked 3 s from just after the return */
        if (!(wb0 && now >= wb0 && now < wb1)) worker_turn();
        if (on_at && now >= rise && !SH.v55_pipe && !off_at) off_at = now;
    }
    printf("  B: quick return at %u ms (press 1000), worker blocked %u..%u, rise to 50 Hz at %u, pipeline off at %u (%u ms after the rise), watch cuts %u\n",
           on_at, wb0, wb1, rise, off_at, off_at ? off_at - rise : 0, S->v711_wt_s1_offs);
    CHECK(on_at && on_at - 1000u >= V711_S1_SEEN_MS);
    CHECK(rise > wb0 && rise < wb1);
    CHECK(off_at && off_at < wb1);                                                  /* cut while the worker is still blocked */
    CHECK(off_at && off_at - rise <= 400u);
#ifdef RL_V712
    CHECK(S->v711_wt_s1_offs == 1u);                                                /* R3: only the real cut (the press was cut by the hook) */
#endif
}

/* C (audit #4): a sound write that blocks 1.5 s (AUDIO.PCM block, flush or AUDIO.RLA) inside v59_son_tick, with views being
 * started meanwhile: the silent-failure watch must not fire ; a real silence (nothing written, worker idle) still fires. */
static uint32_t son_block_ms, files_flow;
static void watch_silent_every_100(uint32_t from, uint32_t to) {   /* views started at 25 per s ; a file every 300 ms if flowing */
    for (now = from; now < to; now += 10) {
        SH.frames_armed += now % 40u == 0;
        if (files_flow && now % 300u == 0) S->files_ok++;
        if (now % 100u == 0) v71_silent_watch(now);
    }
}
static void v59_son_tick(void) { if (son_block_ms) { uint32_t t0 = now; watch_silent_every_100(t0, t0 + son_block_ms); now = t0 + son_block_ms; } }
static void test_c_son_stall(void) {
    reset_all();
    S->rb.recording = 1; SH.arm = 1; S->v60_clip_t0_ms = 0; S->files_ok = 10; S->v71_files0 = 10;
    files_flow = 1; watch_silent_every_100(1000, 5000); files_flow = 0;           /* a healthy clip */
    CHECK(S->v71_fail == 0u);
    now = 5000; son_block_ms = 1500;                                                /* no file while the sound write blocks */
    real_clip_tick_son();                                                           /* the real lines of v57_clip_tick */
    son_block_ms = 0;
    CHECK(S->v66_busy_ms == 0u);
    CHECK(S->v71_fail == 0u);
    files_flow = 1; watch_silent_every_100(now, now + 1000); files_flow = 0;     /* the worker writes again */
    CHECK(S->v71_fail == 0u);
    watch_silent_every_100(now, now + 1500);                                       /* real silence: no file for 1.5 s */
    CHECK(S->v71_fail == 1u && msg_last == V71_M_FAIL);
}

/* D (audit #5): "RAW : ECHEC" shown 4 s even though the clip closes at once ("PRET" not shown on top), then "PRET". */
static void test_d_fail_msg(void) {
    reset_all();
    S->rb.live = 1; S->rb.recording = 1;
    now = 10000; v60_msg(V71_M_FAIL, 4000u, 0);
    now = 10300; S->rb.recording = 0;                                              /* why 14: clip closed, v57_ready */
    real_ready_msg();
    CHECK(S->v60_msg == V71_M_FAIL);
    for (now = 10300; now < 13990; now += 100) real_msg_expiry(now);
    CHECK(S->v60_msg == V71_M_FAIL);
    for (; now < 14200; now += 100) real_msg_expiry(now);
    CHECK(S->v60_msg == V60_M_READY);                                              /* then PRET, as after CARTE LENTE */
    /* the usual case is unchanged: no failure message, PRET at once */
    reset_all(); S->rb.live = 1; now = 20000; real_ready_msg(); CHECK(S->v60_msg == V60_M_READY);
}

/* ---- V71.2: R1, R1b, R1c (no return of the pipeline less than 250 ms after a press), R3 (level cut), R4 (busy samples) ---- */
static void watch_sees_press(void) { struct wq w = { 1u, 0u }; S->v64_s1 = 1; S->v63_rd.s1 = 1; real_watch_s1_cut(RD64_EV_S1, w); }

/* R1: quick flag pending, worker in a card write of 1.45 s (1600..3050), s1_end meanwhile, new press at 3000, worker back
 * at 3050 before the watch (3100) saw the press */
static void test_r1_stall(void) {
    uint32_t first_on = 0;
    reset_all();
    now = 1000; push_hook_s1();
    for (; now < 1600; now += 10) { if (now == 1100) S->v64_s1 = S->v63_rd.s1 = 1; worker_turn(); }
    S->v64_s1 = S->v63_rd.s1 = 0;                                                   /* s1_end during the write */
    now = 3000; push_hook_s1();
    for (now = 3050; now < 3800; now += 10) {
        if (now >= 3100 && !S->v64_s1) watch_sees_press();
        worker_turn();
        if (SH.v55_pipe && !first_on) first_on = now;
    }
    if (first_on) printf("  R1: pipeline back %u ms after the press\n", first_on - 3000);
    CHECK(!first_on || first_on - 3000u >= V711_S1_SEEN_MS);
    CHECK(!first_on);                                                               /* step 2 still on at 3800 */
}
/* R1b: pipeline off for another reason (3 lost_busy in 2 s), stable wait of 1 s, press 50 ms before its end */
static void test_r1b_stable(void) {
    uint32_t first_on = 0, k;
    reset_all();
    now = 1000; SH.lost_busy = 3; worker_turn();
    CHECK(SH.v55_pipe == 0u && S->v55_pipe_on == 0u);
    for (k = 0; k < 8u; k++) S->v56_lb_hist[k] = 3;                                  /* the burst is history */
    for (now = 1010; now < 1950; now += 10) worker_turn();
    CHECK(SH.v55_pipe == 0u);
    now = 1950; push_hook_s1();
    for (now = 1960; now < 2600; now += 10) {
        if (now >= 2050 && !S->v64_s1) watch_sees_press();
        worker_turn();
        if (SH.v55_pipe && !first_on) first_on = now;
    }
    if (first_on) printf("  R1b: pipeline back %u ms after the press\n", first_on - 1950);
    CHECK(!first_on || first_on - 1950u >= V711_S1_SEEN_MS);
}
/* R1c: quick flag pending behind a card write, press stamped (now | 1) in the same even millisecond as the worker's return */
static void test_r1c_wrap(void) {
    reset_all();
    now = 1000; push_hook_s1();
    for (; now < 1600; now += 10) { if (now == 1100) S->v64_s1 = S->v63_rd.s1 = 1; worker_turn(); }
    S->v64_s1 = S->v63_rd.s1 = 0;
    now = 1700; push_hook_s1();                                                     /* s1_ms = 1701 */
    worker_turn();                                                                  /* same millisecond: unsigned 0xFFFFFFFF */
    CHECK(SH.v55_pipe == 0u && S->v71_quick_ons == 0u);
    for (now = 1702; now < 1950; now += 2) { worker_turn(); if (SH.v55_pipe) break; }
    CHECK(SH.v55_pipe == 0u);                                                       /* nothing before 250 ms */
}
/* R3: S1 step 2 held, the worker puts the pipeline back just after reading v64_s1 = 0 (race): the next watch step cuts it,
 * and counts it ; a step with the pipeline already off counts nothing */
static void test_r3_level(void) {
    struct wq w = { 1u, 0u };
    reset_all();
    S->v63_rd.s1 = 1; SH.v55_pipe = 0u;
    real_watch_s1_cut(0, w);
    CHECK(S->v711_wt_s1_offs == 0u);
    SH.v55_pipe = 1u;                                                               /* the worker's late write of 1 */
    real_watch_s1_cut(0, w);                                                        /* no new event: level only */
#ifdef RL_V712
    CHECK(SH.v55_pipe == 0u && S->v711_wt_s1_offs == 1u);
#endif
    { struct wq p = { 1u, 1u }; SH.v55_pipe = 1u; real_watch_s1_cut(RD64_EV_S1, p); CHECK(SH.v55_pipe == 1u); }   /* paused: inert */
}
/* R4: real silence (no file, views started) with the busy flag up one watch sample in `every`: seen after about 10 idle
 * samples (1 s) ; V71.1 reset its timer at each busy sample and never fired with one in ten */
static uint32_t r4_delay(uint32_t every) {
    uint32_t k, fired = 0;
    reset_all();
    S->rb.recording = 1; SH.arm = 1; S->v60_clip_t0_ms = 0; S->files_ok = 10;
    now = 3000; v71_silent_watch(now);                                              /* reference taken at 3000 */
    for (k = 1; k <= 600u && !S->v71_fail; k++) {
        now = 3000u + k * 100u;
        SH.frames_armed = k * 2u;                                                   /* 20 views started per s */
        S->v66_busy_ms = (k % every) == 0 ? (now | 1u) : 0u;
        v71_silent_watch(now);
        if (S->v71_fail) fired = now - 3000u;
    }
    S->v66_busy_ms = 0;
    printf("  R4: busy one sample in %u: silent failure seen after %u ms (0 = not in 60 s)\n", every, fired);
    return fired;
}
static void test_r4(void) {
    uint32_t d10 = r4_delay(10), d2 = r4_delay(2), dn = r4_delay(1000);
#ifdef RL_V712
    CHECK(d10 && d10 <= 1200u);
    CHECK(d2 && d2 <= 2100u);
#else
    (void)d2; CHECK(d10 && d10 <= 1200u);                                          /* bite run: expected to fail */
#endif
    CHECK(dn && dn <= 1100u);                                                       /* no busy sample: 1 s as before */
}

int main(int argc, char **argv) {
    verbose = argc > 1; (void)argv;
    printf("== A pause in S1 step 2, resume, new press\n"); test_a_pause();
    printf("== A2 quick flag pending behind a card write, new press\n"); test_a2_pending();
    printf("== B S1 rise to 50 Hz while the worker is in a 3 s card write\n"); test_b_blocked();
    printf("== C sound write stall of 1.5 s\n"); test_c_son_stall();
    printf("== D RAW : ECHEC kept 4 s\n"); test_d_fail_msg();
    printf("== R1 press 50 ms before the end of a 1.45 s card write\n"); test_r1_stall();
    printf("== R1b press 50 ms before the end of the 1 s stable wait\n"); test_r1b_stable();
    printf("== R1c press and worker turn in the same even millisecond\n"); test_r1c_wrap();
    printf("== R3 level cut of the watch thread\n"); test_r3_level();
    printf("== R4 silent failure with busy samples\n"); test_r4();
    printf("test_v711: %d checks, %d failures\n", checks, fails);
    return fails != 0;
}
