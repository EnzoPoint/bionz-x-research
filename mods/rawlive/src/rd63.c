/* rd63.c -- RawLive V63 pause / resume decision (offline, never run on a camera). See rd63.h. */
#include "rd63.h"
#include "rl_core.h"

void rd63_init(struct rd63 *d) {
    uint32_t i;
    d->req = d->why = 0; d->hi_n = d->ratio_n = 0;
    for (i = 0; i < RD63_BUSY_W; i++) d->bh[i] = 0;
    d->bi = d->bn = 0; d->last_scr = 0;
    d->run = d->t_run0 = d->resume_ok = 0;
    d->kind = RD63_K_NONE; d->cad = d->t_cad0 = 0;
    d->fail_n = d->blocked = d->was_paused = 0;
    d->pauses = d->fails = 0;
}

static int r24(uint32_t m) { return m >= RD63_R24_LO && m < RD63_R24_HI; }

uint32_t rd63_step(struct rd63 *d, const struct rd63_in *in) {
    uint32_t ev = 0, t = in->t, screen = in->scr_ms != d->last_scr;
    d->last_scr = in->scr_ms;
    if (!in->recording) {                          /* no clip: everything per clip back to zero */
        d->req = 0; d->why = 0; d->hi_n = d->ratio_n = 0; d->bn = 0; d->bi = 0;
        d->run = 0; d->resume_ok = 0; d->kind = RD63_K_NONE; d->cad = 0;
        d->fail_n = 0; d->blocked = 0; d->was_paused = 0;
        return 0;
    }
    if (!in->paused) {
        uint32_t why = 0, graced = t - in->t_arm >= RD63_GRACE_MS, rgraced = t - in->t_arm >= RD63_RGRACE_MS, oldest;
        if (d->was_paused) { d->run = 0; d->resume_ok = 0; d->kind = RD63_K_NONE; d->cad = 0; d->hi_n = d->ratio_n = 0; d->bn = 0; d->bi = 0; }   /* lost_busy history from the arming */
        d->was_paused = 0;
        /* lost_busy over the last second */
        d->bh[d->bi] = in->lost_busy;
        d->bi = d->bi + 1u >= RD63_BUSY_W ? 0u : d->bi + 1u;
        if (d->bn < RD63_BUSY_W) d->bn++;
        oldest = d->bn >= RD63_BUSY_W ? d->bh[d->bi] : d->bh[0];
        d->hi_n = (graced && in->ok5 && in->m5 >= RD63_HI_MHZ) ? d->hi_n + 1u : 0u;
        d->ratio_n = (rgraced && in->ok5 && in->m5 >= RD63_RATIO_MIN_MHZ && in->h36 * 100000u < in->m5 * RD63_RATIO_MIN) ? d->ratio_n + 1u : 0u;
        if (in->i37 >= RD63_IRQ37_MIN || (graced && in->ok5 && in->m5 < RD63_COLLAPSE_MHZ)) why |= RD63_WHY_HARD;
        if (d->hi_n >= RD63_HI_N) why |= RD63_WHY_HI;
        if (d->ratio_n >= RD63_RATIO_N) why |= RD63_WHY_RATIO;
        if (d->bn >= 2u && in->lost_busy - oldest >= RD63_BUSY_N) why |= RD63_WHY_BUSY;
        if (screen) why |= RD63_WHY_SCREEN;
        if (why && !d->req) {
            d->req = 1; d->why = why; d->pauses++; ev |= RD63_EV_PAUSE;
            if (in->resumed && (why & (RD63_WHY_RATIO | RD63_WHY_BUSY)) && t - in->t_arm < RD63_FAIL_MS) {
                d->fails++; ev |= RD63_EV_FAIL;
                if (++d->fail_n >= RD63_FAIL_MAX && !d->blocked) { d->blocked = 1; ev |= RD63_EV_BLOCK; }
            }
        }
        return ev;
    }
    /* paused: the worker has taken the request */
    d->req = 0;
    d->was_paused = 1;
    {
        uint32_t change = screen || in->i37 >= RD63_IRQ37_MIN || (in->ok5 && (in->m5 < RD63_COLLAPSE_MHZ || in->m5 >= RD63_HI_MHZ));
        uint32_t in24 = in->ok5 && in->ok10 && r24(in->m5) && r24(in->m10) && in->i37 == 0 &&
                        in->h36 * 100000u >= in->m5 * RD63_RATIO_OK && !screen;
        uint32_t k;
        if (d->blocked && change) { d->blocked = 0; d->fail_n = 0; ev |= RD63_EV_UNBLOCK; }
        if (in24 && !d->blocked) {
            if (!d->run) { d->run = 1; d->t_run0 = t; }
            if (!d->resume_ok && t - d->t_run0 >= RD63_RUN_MS) { d->resume_ok = 1; ev |= RD63_EV_RESUME_OK; }
        } else {
            if (d->run && !d->resume_ok) ev |= RD63_EV_RUN_BROKEN;
            d->run = 0; d->resume_ok = 0;
        }
        /* what the screen says: VISEUR (no resume until the display changes), CADENCE (steady, not 24p), ECRAN */
        if (in->ok5 && in->ok10 && in->m10 >= RD63_COLLAPSE_MHZ && !r24(in->m10) && in->i37 == 0 &&
            (in->m5 > in->m10 ? in->m5 - in->m10 : in->m10 - in->m5) < RD63_CAD_TOL) {
            if (!d->cad) { d->cad = 1; d->t_cad0 = t; }
        } else d->cad = 0;
        k = d->blocked ? RD63_K_VISEUR : (d->cad && t - d->t_cad0 >= RD63_CAD_MS) ? RD63_K_CADENCE : RD63_K_ECRAN;
        if (k != d->kind) { d->kind = k; ev |= RD63_EV_KIND; }
    }
    return ev;
}

uint32_t rd63_gap_views(uint64_t us) {
    uint64_t v = rl_udiv64(us * 24u + 500500u, 1001000u);
    return v > 0xffffffffu ? 0xffffffffu : (uint32_t)v;
}
