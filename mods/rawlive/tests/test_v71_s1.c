/* Replay of clip C20 (camera 06/12 19:43, V68, owner's camera log, not in the repository) through the real
 * mod/rd64.c + mod/rd65.c, with and without RL_V71S, and a model of the worker's pipeline switch (v55_pipe_ctl):
 *   - id4 rate of each 0.5 s v55_win window, held over the window (the log has nothing finer), IRQ 36 at 2 per id4 ;
 *   - S1 presses and releases from the v57_ev lines (0x15010022 / 0x15010021), placed on the clip clock by the first s1_step2 ;
 *   - push hook: pipeline off at the press (both builds) ;
 *   - watch thread every 100 ms (m3 / m5 from the windows), worker every 10 ms: V68 = pipeline back 1 s after the S1 step 2
 *     ends (V56_STABLE_US), V71 = at once, and V71's 250 ms id4 check (36 per s) ;
 *   - V71.1: quick return at least V711_S1_SEEN_MS after the press, forgotten at a new press, watch-thread cut at RD64_EV_S1,
 *     RD71_S1_RUN_MS 500 (rd65.h) ;
 *   - views: one per id4 with the pipeline on, one per 2 id4 off ; the window_drop pipe-off of 18.4 s replayed as in the log.
 * Mac only: clang -std=gnu11 -O1 -Wall -Wextra -Werror -fsanitize=address,undefined -Imod [-DRL_V71S=1] test_v71_s1.c <log> */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#define RL_V64 1
#define RL_V65 1
#define RL_V66 1
#define RL_V67 1
#include "rd64.h"
#include "rd65.h"
#include "rd64.c"
#include "rd65.c"

#define MAXW 128
static uint32_t w_ms[MAXW], w_mhz[MAXW], w_irq[MAXW], nw;
static uint32_t press[8], rel[8], np, nr, s1_first_watch, ev_first_press;
static uint32_t drop_ms = 0;

static uint32_t rate_at(uint32_t ms, uint32_t *irq) {     /* window k covers (w_ms[k-1], w_ms[k]] */
    for (uint32_t k = 0; k < nw; k++) if (ms <= w_ms[k]) { if (irq) *irq = w_irq[k]; return w_mhz[k]; }
    if (irq) *irq = nw ? w_irq[nw - 1] : 48u;
    return nw ? w_mhz[nw - 1] : 23976u;
}
/* mean id4 rate over (ms - len, ms] from the piecewise windows */
static uint32_t mean_rate(uint32_t ms, uint32_t len) {
    uint64_t acc = 0; uint32_t i;
    for (i = 0; i < len; i += 10) acc += rate_at(ms - i, 0);
    return (uint32_t)(acc / (len / 10));
}

int main(int argc, char **argv) {
    FILE *f;
    char line[1024];
    int in = 0;
    if (argc < 2 || !(f = fopen(argv[1], "r"))) { printf("usage: test_v71_s1 rawlive.old.log\n"); return 2; }
    while (fgets(line, sizeof line, f)) {
        char *p;
        if (strstr(line, "v57_clip_start n=3 clip=20")) { in = 1; continue; }
        if (!in) continue;
        if (strstr(line, "v57_stop ")) break;
        if (!strncmp(line, "v55_win ", 8) && nw < MAXW) {
            sscanf(strstr(line, "ms_arm="), "ms_arm=%u", &w_ms[nw]);
            sscanf(strstr(line, "id4_mhz="), "id4_mhz=%u", &w_mhz[nw]);
            sscanf(strstr(line, "irq36_s="), "irq36_s=%u", &w_irq[nw]);
            nw++;
        }
        if (strstr(line, "v64_watch ev=s1_step2") && !s1_first_watch) sscanf(strstr(line, "ms_arm="), "ms_arm=%u", &s1_first_watch);
        if ((p = strstr(line, "v57_ev id=0x15010022")) && np < 8) { sscanf(strstr(line, " ms="), " ms=%u", &press[np]); np++; }
        if ((p = strstr(line, "v57_ev id=0x15010021")) && nr < 8) { sscanf(strstr(line, " ms="), " ms=%u", &rel[nr]); nr++; }
        if (strstr(line, "v55_pipe_off why=window_drop")) sscanf(strstr(line, "ms_b="), "ms_b=%u", &drop_ms);
    }
    fclose(f);
    if (!nw || !np || !s1_first_watch) { printf("clip 20 not found\n"); return 2; }
    ev_first_press = press[0];
    {   /* clip clock: the first press 50 ms before the watch sample that saw it */
        uint32_t off = ev_first_press - (s1_first_watch - 50u), k;
        for (k = 0; k < np; k++) press[k] -= off;
        for (k = 0; k < nr; k++) rel[k] -= off;
    }
    struct rd65 d; struct rd65_in q;
    rd65_init(&d); memset(&q, 0, sizeof q);
    uint32_t end = w_ms[nw - 1], t, pi = 0, s1_ms = 0, pipe = 1, v64_s1 = 0, was_s1 = 0, stable_ms = 0, quick = 0;
    double id4_acc = 0, views = 0, ideal = 0, phase = 0;
    uint32_t pipe_on_fast = 0, rehalf_samples = 0, fast_offs = 0, quick_ons = 0, s1_ends = 0;
    uint32_t fc[6] = {0}, ft[6] = {0}, fi = 0; double id4_count = 0;
    for (t = 0; t <= end; t += 10) {
        uint32_t m = rate_at(t, 0);
        if (pi < np && t >= press[pi]) { s1_ms = press[pi] | 1u; pi++; pipe = 0; stable_ms = t;   /* push hook */
#ifdef RL_V71S
            quick = 0;                              /* V71.1 (audit #1): the worker forgets a pending quick return */
#endif
        }
        if (t % 100u == 0 && t >= 1000u) {          /* watch thread */
            uint32_t irq; rate_at(t, &irq);
            q.b.t = t + 100000u; q.b.recording = 1; q.b.paused = 0; q.b.t_arm = 100000u; q.b.resumed = 0; q.b.step = 1;
            q.b.ok3 = q.b.ok5 = q.b.ok10 = 1; q.b.m3 = mean_rate(t, 300); q.b.m5 = mean_rate(t, 500); q.b.m10 = mean_rate(t, 1000);
            (void)irq; q.b.h36 = q.b.m5 / 500u; q.b.h36_3 = q.b.m3 / 500u;   /* 2 IRQ 36 per id4 (the log's 0.5 s IRQ windows are not aligned with id4) */ q.b.i37 = 0; q.b.lost_busy = 10; q.b.s1_ms = s1_ms ? s1_ms + 100000u : 0u;
            q.armed = (uint32_t)views;
            uint32_t ev = rd65_step(&d, &q);
            if (ev & RD64_EV_S1_END) s1_ends++;
#ifdef RL_V71S
            if (ev & RD64_EV_S1) pipe = 0;          /* V71.1 (audit #2): the watch thread cuts the pipeline itself */
#endif
            if (d.req) { printf("  unexpected pause why 0x%x at %u ms\n", d.why, t); d.req = 0; }
            v64_s1 = d.s1;
            if (pipe && q.b.m3 >= 30000u) pipe_on_fast++;   /* a 0.3 s window at 30 Hz or more with the pipeline on */
#ifdef RL_V71S
            if (d.s1w && q.b.m3 >= 30000u) rehalf_samples++;
#endif
        }
        /* worker, every 10 ms */
        {
            uint32_t tm = t;
            if (tm - ft[fi % 6u] >= 50u || !fi) { fi++; fc[fi % 6u] = (uint32_t)id4_count; ft[fi % 6u] = tm; }
#ifdef RL_V71S
            uint32_t j = (fi + 1u) % 6u;
            if (pipe && s1_ms && t - (s1_ms & ~1u) < RD71_S1_WATCH_MS && fi >= 6u) {
                uint32_t dt = tm - ft[j], mm = dt >= 200u && dt <= 600u ? (uint32_t)((uint64_t)((uint32_t)id4_count - fc[j]) * 1000000u / dt) : 0u;
                if (mm >= 36000u) { pipe = 0; stable_ms = t; quick = 0; fast_offs++; }
            }
#endif
            if (v64_s1) { stable_ms = t; was_s1 = 1; if (pipe) pipe = 0;
#ifdef RL_V71S
                quick = 1;
#endif
            } else {
                if (drop_ms && t >= drop_ms && t < drop_ms + 10u) { pipe = 0; stable_ms = t; quick = 0; }   /* window_drop of the log */
#ifdef RL_V71S
                uint32_t qok = quick && t - (s1_ms & ~1u) >= V711_S1_SEEN_MS;   /* V71.1 (audit #1) */
#else
                uint32_t qok = quick;
#endif
                if (!pipe && (qok || t - stable_ms >= 1000u)) { pipe = 1; if (qok) quick_ons++; quick = 0; }
                was_s1 = 0;
            }
        }
        /* id4 and views */
        id4_acc += m * 0.01 / 1000.0; ideal += m * 0.01 / 1000.0;
        while (id4_acc >= 1.0) { id4_acc -= 1.0; id4_count += 1.0; if (pipe) views += 1.0; else { phase += 0.5; if (phase >= 1.0) { phase -= 1.0; views += 1.0; } } }
    }
    (void)was_s1; (void)rehalf_samples;
#ifdef RL_V71S
    printf("V71 S1 rule: ");
#else
    printf("V68 S1 rule: ");
#endif
    printf("views %.0f of %.0f id4 (lost %.0f), S1 presses %u, S1 ends %u, quick pipeline %u, fast cuts %u, 0.3 s windows >= 30 Hz with the pipeline on %u, s1_n %u\n",
           views, ideal, ideal - views, np, s1_ends, quick_ons, fast_offs, pipe_on_fast, d.s1_n);
#ifdef RL_V71S
    printf("  re-halving samples %u, rd65 s1_quick %u, s1_rehalf %u\n", rehalf_samples, d.s1_quick, d.s1_rehalf);
    if (pipe_on_fast > 1u) { printf("FAIL: pipeline left on at 30 Hz or more for %u samples\n", pipe_on_fast); return 1; }
#endif
    printf("VIEWS %.0f\n", views);
    return 0;
}
