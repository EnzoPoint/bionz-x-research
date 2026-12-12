/* Host test of F1 (V71.2, ETUDE-VRAI-24P A.5), Mac only, no camera, no adb, no sudo: the pipeline is cut on two 250 ms
 * sub-windows in a row under 20 per s, no longer on one 0.5 s window. REAL code: v712_drop_step, v55_pipe_ctl, v55_b_reset
 * (rl_mod.c) copied unchanged by gen_v711.py ; same harness as test_v711.c. -DNO_V712 = the V71.1 rule on the same source.
 * Synthetic cases, then a replay of the real clips C0018, C0020 (and C0021) from the id4 timeline of their RLF headers
 * (f1_timeline.py, proto-24p/lire_rlf.py): id4 times interpolated between written views by seq ; worker every 2 ms ; 0.5 s
 * window at 10 phases ; modelled views = one per id4 with the pipeline on, one per 2 id4 with it off. S1, pauses and card
 * writes are not replayed (same in both rules), so only the difference between the rules is meant.
 * clang -std=gnu11 -O1 -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -Imod -I<dir of v711_real.inc>
 *   -o t test_v712_f1.c ; ./t <dir of C18.tl, C20.tl, C21.tl>
 * V71.3: the harness holds the 2 s average of v55_window (real text of its mode B ring, F1_AVG in gen_v711.py) at every 0.5 s
 * window ; -DRL_V713=1 adds the N4 rule (2 s average under 20 per s cuts the pipeline) and its cases: steady 18.0 to 19.9 Hz,
 * 3 id4 skipped every 500 ms, the isolated 167 ms gap, and the replays, all with the same harness. */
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
#define F1_AVG 1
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
    uint32_t v55_wc[4], v55_wv[4]; uint64_t v55_wt[4];  /* V71.3: the 2 s ring of v55_window (V55_NWIN = 4) */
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
static void v59_son_tick(void) {}
static uint64_t T(void) { return (uint64_t)now * 1000u; }

/* ---- simulation ---- */
#define MAXEV 4000
static double ev[MAXEV];                                  /* id4 times, ms from the arming */
static int nev;
static double pz[32][2];                                  /* pauses of the clip (seq does not count id4 while disarmed) */
static int npz;
static int in_pause(uint32_t t) { for (int i = 0; i < npz; i++) if (t > pz[i][0] && t < pz[i][1]) return i + 1; return 0; }
struct res { uint32_t views, cuts, first_cut, off_ms; uint32_t cut_t[16], on_t[16]; };
/* worker turns every 2 ms from t_start to stop ; blocked (no turn) in [bl, bl + bms) ; window phase ph */
static struct res sim(double t_start, uint32_t stop, uint32_t ph, uint32_t bl, uint32_t bms) {
    struct res r; int k = 0, alt = 0; uint32_t last_c = 0, c, prev_pipe, fake = 0, fake_t = 0, last_w = (uint32_t)t_start;
    memset(&r, 0, sizeof r);
    memset(&ST, 0, sizeof ST); memset(&SH, 0, sizeof SH); S->sh = &SH; S->nslots = 12; S->v52_rate_win = 23976;
    now = (uint32_t)t_start; SH.calls_target = 0;
    while (k < nev && ev[k] <= now) k++;
    SH.calls_target = (uint32_t)k; last_c = (uint32_t)k;
    S->v64_step = 1; v55_b_reset(T());
    prev_pipe = SH.v55_pipe;
    for (; now < stop; now += 2) {
        int new_win = now > ph && (now - ph) % 500u == 0, pi = in_pause(now);
        if (pi) {   /* paused: disarmed, no worker rule, no view ; Sony's id4 keep running (24 Hz assumed), rearmed at the end */
            while (k < nev && ev[k] <= now) k++;
            if (now - fake_t >= 42u) { fake++; fake_t = now; }
            SH.calls_target = (uint32_t)k + fake;
            if (new_win) { last_c = SH.calls_target; last_w = now; }
            if (!in_pause(now + 2)) { v55_b_reset(T()); prev_pipe = SH.v55_pipe; }
            continue;
        }
        while (k < nev && ev[k] <= now) {                 /* id4 events up to now: a view per id4 (pipe on) or per 2 */
            if (SH.v55_pipe) r.views++; else if ((alt++ & 1) == 0) r.views++;
            k++;
        }
        c = (uint32_t)k + fake; SH.calls_target = c;
        if (!SH.v55_pipe) r.off_ms += 2;
        if (bms && now >= bl && now < bl + bms) continue;  /* card write: no worker turn */
        if (new_win) { real_v55_avg(c - last_c, 0, (uint64_t)(now - last_w) * 1000u); S->v52_rate_win = (c - last_c) * 2000u; last_c = c; last_w = now; }
        v55_pipe_ctl(T(), new_win, 0);
        if (prev_pipe && !SH.v55_pipe) { if (r.cuts < 16) r.cut_t[r.cuts] = now; if (!r.cuts) r.first_cut = now; r.cuts++; }
        if (!prev_pipe && SH.v55_pipe && r.cuts && r.cuts <= 16) r.on_t[r.cuts - 1] = now;
        prev_pipe = SH.v55_pipe;
    }
    return r;
}
static void steady(double hz, double from, double to) {
    if (from < 100) npz = 0; for (double t = from; t < to && nev < MAXEV; t += 1000.0 / hz) ev[nev++] = t; }

#ifdef NO_V712
#define RULE "V71.1 (one 0.5 s window under 20 per s)"
#elif defined(RL_V713)
#define RULE "V71.3 (two 250 ms sub-windows, or the 2 s average, under 20 per s)"
#else
#define RULE "V71.2 (two 250 ms sub-windows under 20 per s)"
#endif

static void test_synthetic(void) {
    uint32_t ph, off, cut_ph = 0, worst = 0;
    struct res r;
    /* 1. steady 23.976 Hz, 30 s, every phase: no cut */
    for (ph = 0; ph < 500; ph += 50) { nev = 0; steady(23.976, 50, 30000); r = sim(0, 30000, ph, 0, 0); CHECK(r.cuts == 0u); }
    /* 2. one isolated gap of Sony (3 jobs not run: 167 ms between two id4) at every offset against the windows */
    for (off = 0; off < 500; off += 1) {
        double t; nev = 0;
        for (t = 50; t < 20000; t += 1000.0 / 23.976) { if (t > 10000 + off && t < 10000 + off + 125) continue; ev[nev++] = t; }
        r = sim(0, 20000, 0, 0, 0);
        if (r.cuts) cut_ph++;
    }
    printf("  isolated 167 ms gap, 500 offsets: pipeline cut at %u offsets (%s)\n", cut_ph, RULE);
#ifndef NO_V712
    CHECK(cut_ph == 0u);
#else
    CHECK(cut_ph > 0u);                                    /* the V71.1 rule cuts on it */
#endif
    /* 3. Sony really slower: 17 Hz from 10 s: cut, and soon */
    for (ph = 0; ph < 500; ph += 50) {
        nev = 0; steady(23.976, 50, 10000); steady(17.0, 10000, 20000);
        r = sim(0, 20000, ph, 0, 0);
        CHECK(r.cuts >= 1u && r.first_cut >= 10000u);
        if (r.first_cut - 10000u > worst) worst = r.first_cut - 10000u;
    }
    printf("  17 Hz from 10 s: cut after %u ms at worst over 10 phases\n", worst);
#ifndef NO_V712
    CHECK(worst <= 800u);
#endif
    /* 4. 14 Hz: cut too (the single-window mode B abort at 12 per s is elsewhere, v55_rate_check, unchanged) */
    nev = 0; steady(23.976, 50, 10000); steady(14.0, 10000, 20000); r = sim(0, 20000, 0, 0, 0); CHECK(r.cuts >= 1u && r.first_cut - 10000u <= 800u);
    /* 5. worker in a card write of 1.45 s with Sony steady: no cut when it comes back (one long sub-window) */
    for (ph = 0; ph < 500; ph += 50) { nev = 0; steady(23.976, 50, 20000); r = sim(0, 20000, ph, 8003 + ph, 1450); CHECK(r.cuts == 0u); }
    /* 6. card write of 1.45 s that hides a real drop to 15 Hz lasting after it: cut soon after the return */
    nev = 0; steady(23.976, 50, 8000); steady(15.0, 8000, 20000); r = sim(0, 20000, 0, 8003, 1450);
    CHECK(r.cuts >= 1u && r.first_cut <= 8003u + 1450u + 600u);
    /* 7. (audit V71.2 N4) Sony steady at 18.0 to 19.9 Hz from 10 s, 10 phases: V71.2 never cuts (sub-windows 4, 5, 4, 5),
     * V71.3 cuts on the 2 s average */
    {
        static const double HZ[] = { 18.0, 18.1, 18.5, 19.0, 19.5, 19.7, 19.8, 19.9 };
        for (unsigned h = 0; h < sizeof HZ / sizeof HZ[0]; h++) {
            uint32_t n_cut = 0, w = 0;
            for (ph = 0; ph < 500; ph += 50) {
                nev = 0; steady(23.976, 50, 10000); steady(HZ[h], 10000, 30000);
                r = sim(0, 30000, ph, 0, 0);
                if (r.cuts && r.first_cut >= 10000u) { n_cut++; if (r.first_cut - 10000u > w) w = r.first_cut - 10000u; }
            }
            printf("  steady %.1f Hz from 10 s: cut at %u phases of 10, after %u ms at worst (%s)\n", HZ[h], n_cut, w, RULE);
#ifdef RL_V713
            /* the harness closes its windows at exactly 500 ms: near 20 Hz a 2 s ring of 40 id4 reads 20.000 Hz, not under ;
             * only a ring holding a 9-id4 window reads under 20 (every 1 / (20 - f) s: 10 s at 19.9 Hz, as in V71.1) */
            CHECK(n_cut == 10u && w <= (HZ[h] <= 19.5 ? 2600u : (uint32_t)(1000.0 / (20.0 - HZ[h])) + 600u));
#elif !defined(NO_V712)
            CHECK(n_cut == 0u);                            /* the N4 gap of V71.2, kept as a bite check */
#endif
        }
    }
    /* 8. (N4) 3 id4 skipped every 500 ms (about 18 Hz on average, one sub-window in two still at 20 Hz or more) */
    {
        uint32_t n_cut = 0, w = 0;
        for (ph = 0; ph < 500; ph += 50) {
            double t; int j = 0; nev = 0;
            for (t = 50; t < 30000 && nev < MAXEV; t += 1000.0 / 23.976, j++) { if (t > 10000 && j % 12 >= 9) continue; ev[nev++] = t; }
            r = sim(0, 30000, ph, 0, 0);
            if (r.cuts && r.first_cut >= 10000u) { n_cut++; if (r.first_cut - 10000u > w) w = r.first_cut - 10000u; }
        }
        printf("  3 id4 skipped every 500 ms from 10 s: cut at %u phases of 10, after %u ms at worst (%s)\n", n_cut, w, RULE);
#ifdef RL_V713
        CHECK(n_cut == 10u && w <= 2600u);
#endif
    }
}

static int load(const char *dir, int n, uint32_t *stop, double *t_first) {
    char p[512]; FILE *f; double t, pt = 0; long s, ps = -1; int lines = 0;
    snprintf(p, sizeof p, "%s/C%d.tl", dir, n);
    if (!(f = fopen(p, "r"))) { printf("  no %s\n", p); return -1; }
    if (fscanf(f, "stop_ms %u", stop) != 1) { fclose(f); return -1; }
    nev = 0; npz = 0;
    while (fscanf(f, "%lf %ld", &t, &s) == 2) {
        if (ps >= 0 && t - pt > 400.0 && npz < 32) { pz[npz][0] = pt + 1; pz[npz][1] = t - 1; npz++; }   /* pause: no id4 inside */
        else if (ps >= 0 && s > ps) for (long q = ps + 1; q < s && nev < MAXEV; q++) ev[nev++] = pt + (t - pt) * (double)(q - ps) / (double)(s - ps);
        if (nev < MAXEV) ev[nev++] = t;
        if (!lines) *t_first = t;
        pt = t; ps = s; lines++;
    }
    fclose(f);
    return lines;
}
static void replay(const char *dir, int n, uint32_t expect_cuts_max) {
    uint32_t stop, ph, cuts_tot = 0, v_min = 0xffffffffu, v_max = 0, v_sum = 0, k;
    double t0;
    int w = load(dir, n, &stop, &t0);
    if (w <= 0) { CHECK(0); return; }
    for (ph = 0; ph < 500; ph += 50) {
        struct res r = sim(t0 - 20, stop, ph, 0, 0);
        cuts_tot += r.cuts; v_sum += r.views; if (r.views < v_min) v_min = r.views; if (r.views > v_max) v_max = r.views;
        if (ph == 0 || ph == 250) {
            printf("  C%d phase %3u: %u modelled views, %u cuts, %u ms off", n, ph, r.views, r.cuts, r.off_ms);
            for (k = 0; k < r.cuts && k < 4; k++) printf(" [%.2f..%.2f s]", r.cut_t[k] / 1000.0, r.on_t[k] / 1000.0);
            printf("\n");
        }
    }
    printf("RESULT C%d %s: %d views written on the card, %d id4, %d pauses left out ; modelled views over 10 phases: mean %.1f (min %u, max %u), cuts %u\n",
           n, RULE, w, nev, npz, v_sum / 10.0, v_min, v_max, cuts_tot);
    CHECK(cuts_tot <= expect_cuts_max);
}

int main(int argc, char **argv) {
    printf("== F1 synthetic, %s\n", RULE); test_synthetic();
    if (argc > 1) {
        printf("== F1 replay of the real clips, %s\n", RULE);
#ifdef RL_V713
        replay(argv[1], 20, 0); replay(argv[1], 18, 0); replay(argv[1], 21, 0);
#elif !defined(NO_V712)
        replay(argv[1], 20, 0); replay(argv[1], 18, 0); replay(argv[1], 21, 100);
#else
        replay(argv[1], 20, 100); replay(argv[1], 18, 100); replay(argv[1], 21, 100);
#endif
    }
#ifdef RL_V713
    printf("test_v713_f1: %d checks, %d failures\n", checks, fails);
    return fails != 0;
#endif
    printf("test_v712_f1: %d checks, %d failures\n", checks, fails);
    return fails != 0;
}
