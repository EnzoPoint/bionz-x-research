/* rd64.c -- RawLive V64 pause / resume / step 2 decision (offline, never run on a camera). See rd64.h. */
#include "rd64.h"

void rd64_init(struct rd64 *d) {
    uint32_t i;
    d->req = d->why = 0; d->hi_n = d->lo_n = d->ratio_n = d->ratio3_n = 0;
    for (i = 0; i < RD64_BUSY_W; i++) d->bh[i] = 0;
    d->bi = d->bn = 0; d->last_scr = d->last_s1 = 0; d->scr_n = 0; d->last_eye = 0; d->eye_n = 0;
    d->s1 = d->t_s1 = d->r24 = d->t_r24 = 0;
    d->run = d->run_cls = d->t_run0 = d->resume_ok = 0; d->resume_step = 1u;
    d->kind = RD64_K_NONE; d->cad = d->t_cad0 = 0;
    d->fail_n = d->fail_cls = d->blocked = d->was_paused = 0; d->arm_cls = RD64_C_24P;
    d->pauses = d->fails = d->s1_n = 0;
}

uint32_t rd64_class(uint32_t m) {
    if (m >= RD64_R24_LO && m < RD64_R24_HI) return RD64_C_24P;
    if (RD64_EVF_RESUME && m >= RD64_R48_LO && m < RD64_R48_HI) return RD64_C_EVF;
    return RD64_C_NONE;
}

/* IRQ 36 per id4 x 100 in the resume band 1.8 .. 2.2 */
static int ratio_ok(uint32_t h36, uint32_t m) { return h36 * 100000u >= m * RD64_RATIO_OK && h36 * 100000u <= m * RD64_RATIO_OKHI; }

uint32_t rd64_step(struct rd64 *d, const struct rd64_in *in) {
    uint32_t ev = 0, t = in->t, screen = in->scr_ms != d->last_scr, s1new = in->s1_ms != d->last_s1, eye = in->eye_ms != d->last_eye;
    d->last_scr = in->scr_ms; d->last_s1 = in->s1_ms; d->last_eye = in->eye_ms;
    if (eye) { d->eye_n++; ev |= RD64_EV_EYE; }
    if (!in->recording) {                          /* no clip: everything per clip back to zero */
        d->req = 0; d->why = 0; d->hi_n = d->lo_n = d->ratio_n = d->ratio3_n = 0; d->bn = 0; d->bi = 0;
        d->run = 0; d->resume_ok = 0; d->resume_step = 1u; d->kind = RD64_K_NONE; d->cad = 0;
        d->fail_n = 0; d->fail_cls = 0; d->blocked = 0; d->was_paused = 0; d->s1 = 0; d->r24 = 0; d->arm_cls = RD64_C_24P;
        return 0;
    }
    if (screen) { d->scr_n++; ev |= RD64_EV_SCREEN; }   /* V64: logged only, never a pause (camera 14:58: REC press) */
    if (!in->paused) {
        uint32_t why = 0, graced = t - in->t_arm >= RD64_GRACE_MS, rgraced = t - in->t_arm >= RD64_RGRACE_MS, oldest, old5, hi;
        if (d->was_paused) { d->run = 0; d->resume_ok = 0; d->kind = RD64_K_NONE; d->cad = 0; d->hi_n = d->lo_n = d->ratio_n = d->ratio3_n = 0; d->bn = 0; d->bi = 0; }
        d->was_paused = 0;
        if (s1new && RD64_S1_ADAPT && !d->req) {   /* S1: step 2 at once (pipeline off), the rise to 47 Hz is not a pause */
            if (!d->s1) { d->s1_n++; ev |= RD64_EV_S1; }
            d->s1 = 1; d->t_s1 = t; d->r24 = 0;
        }
        if (d->s1) {                               /* back to a clean 24p for RD64_RUN_MS, at least 1.5 s after the press */
            uint32_t c24 = in->ok3 && in->ok5 && rd64_class(in->m3) == RD64_C_24P && rd64_class(in->m5) == RD64_C_24P &&
                           in->i37 == 0 && ratio_ok(in->h36, in->m5);
            if (!c24) d->r24 = 0;
            else if (!d->r24) { d->r24 = 1; d->t_r24 = t; }
            if (d->r24 && t - d->t_s1 >= RD64_S1_MIN_MS && t - d->t_r24 >= RD64_RUN_MS) { d->s1 = 0; d->r24 = 0; ev |= RD64_EV_S1_END; }
        }
        /* lost_busy over the last second */
        d->bh[d->bi] = in->lost_busy;
        d->bi = d->bi + 1u >= RD64_BUSY_W ? 0u : d->bi + 1u;
        if (d->bn < RD64_BUSY_W) d->bn++;
        oldest = d->bn >= RD64_BUSY_W ? d->bh[d->bi] : d->bh[0];
        old5 = d->bn > RD64_BUSY2_W ? d->bh[(d->bi + RD64_BUSY_W - RD64_BUSY2_W - 1u) % RD64_BUSY_W] : oldest;   /* 0.5 s ago */
        hi = (in->step == 2u || d->s1) ? RD64_HI2_MHZ : RD64_HI_MHZ;
        d->hi_n = (graced && in->ok5 && in->m5 >= hi) ? d->hi_n + 1u : 0u;
        d->lo_n = (graced && in->step == 2u && in->ok5 && in->m5 < RD64_LO_MHZ) ? d->lo_n + 1u : 0u;
        d->ratio_n = (rgraced && in->ok5 && in->m5 >= RD64_RATIO_MIN_MHZ && in->h36 * 100000u < in->m5 * RD64_RATIO_MIN) ? d->ratio_n + 1u : 0u;
        if (in->i37 >= RD64_IRQ37_MIN || (graced && in->ok5 && in->m5 < RD64_COLLAPSE_MHZ)) why |= RD64_WHY_HARD;
        if (d->hi_n >= RD64_HI_N) why |= RD64_WHY_HI;
        if (d->lo_n >= RD64_HI_N && !(why & RD64_WHY_HARD)) why |= RD64_WHY_LO;
        d->ratio3_n = (rgraced && in->ok3 && in->m3 >= RD64_RATIO_MIN_MHZ && in->h36_3 * 100000u < in->m3 * RD64_RATIO3_MIN) ? d->ratio3_n + 1u : 0u;
        if (d->ratio_n >= RD64_RATIO_N || d->ratio3_n >= RD64_RATIO3_N) why |= RD64_WHY_RATIO;
        if (d->bn >= 2u && (in->lost_busy - oldest >= RD64_BUSY_N || in->lost_busy - old5 >= RD64_BUSY2_N)) why |= RD64_WHY_BUSY;
        if (eye) why |= RD64_WHY_EYE;
        if (why && !d->req) {
            d->req = 1; d->why = why; d->pauses++; ev |= RD64_EV_PAUSE;
            d->s1 = 0; d->r24 = 0;                 /* the resume class decides the step from here */
            if (in->resumed && (why & (RD64_WHY_RATIO | RD64_WHY_BUSY)) && t - in->t_arm < RD64_FAIL_MS) {
                d->fails++; ev |= RD64_EV_FAIL; d->fail_cls = d->arm_cls;
                if (++d->fail_n >= RD64_FAIL_MAX && !d->blocked) { d->blocked = 1; ev |= RD64_EV_BLOCK; }
            }
        }
        return ev;
    }
    /* paused: the worker has taken the request */
    d->req = 0;
    d->was_paused = 1;
    {
        uint32_t c3 = in->ok3 ? rd64_class(in->m3) : RD64_C_NONE, c5 = in->ok5 ? rd64_class(in->m5) : RD64_C_NONE;
        uint32_t clean = c3 && in->i37 == 0 && (!in->ok5 || ratio_ok(in->h36, in->m5));
        uint32_t eye_age = in->eye_ms ? t - in->eye_ms : 0xffffffffu;
        uint32_t eye_ok = eye_age >= RD64_EYE_ANY_MS ||
                          (eye_age >= RD64_EYE_MS && c3 == (in->eye_on ? RD64_C_EVF : RD64_C_24P));
        uint32_t change = in->i37 >= RD64_IRQ37_MIN || (in->ok5 && in->m5 < RD64_COLLAPSE_MHZ) || (c3 && c3 != d->fail_cls);
        uint32_t k;
        if (d->blocked && change) { d->blocked = 0; d->fail_n = 0; ev |= RD64_EV_UNBLOCK; }
        if (eye) { if (d->run && !d->resume_ok) ev |= RD64_EV_RUN_BROKEN; d->run = 0; d->resume_ok = 0; }
        if (clean && !d->blocked) {                /* the clean run counts from the cadence ; the eye state gates the end */
            if (!d->run || d->run_cls != c3) { d->run = 1; d->run_cls = c3; d->t_run0 = t; d->resume_ok = 0; }
            if (!d->resume_ok && t - d->t_run0 >= RD64_RUN_MS && c5 == c3 && eye_ok) {
                d->resume_ok = 1; d->resume_step = c3 == RD64_C_EVF ? 2u : 1u; d->arm_cls = c3; ev |= RD64_EV_RESUME_OK;
            }
        } else {
            if (d->run && !d->resume_ok) ev |= RD64_EV_RUN_BROKEN;
            d->run = 0; d->resume_ok = 0;
        }
        /* what the screen says: VISEUR (blocked), CADENCE (steady, no class), ECRAN */
        if (in->ok5 && in->ok10 && in->m10 >= RD64_COLLAPSE_MHZ && !rd64_class(in->m10) && in->i37 == 0 &&
            (in->m5 > in->m10 ? in->m5 - in->m10 : in->m10 - in->m5) < RD64_CAD_TOL) {
            if (!d->cad) { d->cad = 1; d->t_cad0 = t; }
        } else d->cad = 0;
        k = d->blocked ? RD64_K_VISEUR : (d->cad && t - d->t_cad0 >= RD64_CAD_MS) ? RD64_K_CADENCE : RD64_K_ECRAN;
        if (k != d->kind) { d->kind = k; ev |= RD64_EV_KIND; }
    }
    return ev;
}
