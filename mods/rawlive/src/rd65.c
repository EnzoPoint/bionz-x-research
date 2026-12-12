/* rd65.c -- RawLive V65 pause / resume / step 2 / slow cycle decision (offline, never run on a camera). See rd65.h.
 * Needs rd64.c for rd64_class. */
#include "rd65.h"

void rd65_init(struct rd65 *d) {
    uint32_t i;
    d->req = d->why = 0; d->hi_n = d->lo_n = d->ratio_n = d->ratio3_n = 0;
    for (i = 0; i < RD64_BUSY_W; i++) { d->bh[i] = 0; d->ah[i] = 0; }
    d->bi = d->bn = 0; d->last_scr = d->last_s1 = 0; d->scr_n = 0; d->last_eye = 0; d->eye_n = 0;
    d->s1 = d->t_s1 = d->r24 = d->t_r24 = 0;
    d->run = d->run_cls = d->t_run0 = d->resume_ok = 0; d->resume_step = 1u;
    d->kind = RD64_K_NONE; d->cad = d->t_cad0 = 0;
    d->fail_n = d->fail_cls = d->blocked = d->was_paused = 0; d->arm_cls = RD64_C_24P;
    d->pauses = d->fails = d->s1_n = 0;
    d->slow = d->slow_why = d->t_slow_clean = d->lb_last = 0;
    d->slow_n = d->dip_n = d->busy_kept = 0; d->run_need = RD64_RUN_MS; d->dlb = d->darm = 0;
#ifdef RL_V66
    d->ub_cls = 0; d->t_ub0 = 0;
#endif
#ifdef RL_V67
    d->unblocks = 0; d->eye_clip = 0;
#endif
#ifdef RL_V69
    for (i = 0; i < RD64_BUSY_W; i++) d->wh[i] = 0;
    d->dw1 = d->canary_n = d->evf_resumes = d->gate_wait = 0;
#endif
#ifdef RL_V71S
    d->s1w = d->s1_quick = d->s1_rehalf = 0;
#endif
}

static int ratio_ok65(uint32_t h36, uint32_t m) { return h36 * 100000u >= m * RD64_RATIO_OK && h36 * 100000u <= m * RD64_RATIO_OKHI; }

uint32_t rd65_step(struct rd65 *d, const struct rd65_in *qin) {
    const struct rd64_in *in = &qin->b;
    uint32_t ev = 0, t = in->t, screen = in->scr_ms != d->last_scr, s1new = in->s1_ms != d->last_s1, eye = in->eye_ms != d->last_eye;
    d->last_scr = in->scr_ms; d->last_s1 = in->s1_ms; d->last_eye = in->eye_ms;
    if (eye) { d->eye_n++; ev |= RD64_EV_EYE; }
    if (!in->recording) {                          /* no clip: everything per clip back to zero */
        d->req = 0; d->why = 0; d->hi_n = d->lo_n = d->ratio_n = d->ratio3_n = 0; d->bn = 0; d->bi = 0;
        d->run = 0; d->resume_ok = 0; d->resume_step = 1u; d->kind = RD64_K_NONE; d->cad = 0;
        d->fail_n = 0; d->fail_cls = 0; d->blocked = 0; d->was_paused = 0; d->s1 = 0; d->r24 = 0; d->arm_cls = RD64_C_24P;
        d->slow = 0; d->slow_why = 0; d->run_need = RD64_RUN_MS;
#ifdef RL_V67
        d->ub_cls = 0; d->t_ub0 = 0; d->unblocks = 0; d->eye_clip = 0;
#endif
#ifdef RL_V71S
        d->s1w = 0;
#endif
        return 0;
    }
    if (screen) { d->scr_n++; ev |= RD64_EV_SCREEN; }   /* logged only, never a pause (V64) */
#ifdef RL_V67
    if (eye) d->eye_clip = 1;
#endif
    if (!in->paused) {
        uint32_t why = 0, graced = t - in->t_arm >= RD64_GRACE_MS, rgraced = t - in->t_arm >= RD64_RGRACE_MS, oldest, old5, hi, olda;
        uint32_t evf2 = in->step == 2u && d->arm_cls == RD64_C_EVF && !d->s1;   /* step 2 after a viewfinder resume */
#ifdef RL_V69
        uint32_t evf69 = evf2 && rd69_evf();       /* v6.9: capture in the viewfinder (menu Continu) */
        if (evf69) evf2 = 0;                       /* strict rules (V64): no slow cycle, no dip kept */
#endif
        uint32_t eye_here = in->eye_ms && in->eye_on, busy_hit, lo_hit;
        if (d->was_paused) { d->run = 0; d->resume_ok = 0; d->kind = RD64_K_NONE; d->cad = 0; d->hi_n = d->lo_n = d->ratio_n = d->ratio3_n = 0; d->bn = 0; d->bi = 0;
                             d->slow = 0; d->slow_why = 0; d->lb_last = in->lost_busy; d->t_slow_clean = t; }
        d->was_paused = 0;
#ifdef RL_V67
        d->ub_cls = 0;                             /* v6.7 (audit V66 #1): the steady class is measured inside this pause only */
#endif
        if (s1new && RD64_S1_ADAPT && !d->req) {   /* S1: step 2 at once (pipeline off), as V64 */
            if (!d->s1) { d->s1_n++; ev |= RD64_EV_S1; }
            d->s1 = 1; d->t_s1 = t; d->r24 = 0;
        }
#ifdef RL_V71S
        if (d->s1) {
            uint32_t lo = in->ok3 && in->ok5 && in->m3 >= RD64_R24_LO && in->m3 < RD71_S1_MAX_MHZ && in->m5 >= RD64_R24_LO &&
                          in->m5 < RD71_S1_MAX_MHZ && in->i37 == 0 && in->h36 * 100000u >= in->m5 * RD711_S1_RATIO;
            if (!lo) d->r24 = 0;
            else if (!d->r24) { d->r24 = 1; d->t_r24 = t; }
            if (d->r24 && t - d->t_r24 >= RD71_S1_RUN_MS) { d->s1 = 0; d->r24 = 0; d->s1w = 1; d->s1_quick++; ev |= RD64_EV_S1_END; }
        } else if (d->s1w) {
            if (in->ok3 && in->m3 >= RD71_S1_MAX_MHZ) { d->s1 = 1; d->t_s1 = t; d->r24 = 0; d->s1_rehalf++; ev |= RD64_EV_S1; }
            else if (t - in->s1_ms >= RD71_S1_WATCH_MS) d->s1w = 0;
        }
#else
        if (d->s1) {
            uint32_t c24 = in->ok3 && in->ok5 && rd64_class(in->m3) == RD64_C_24P && rd64_class(in->m5) == RD64_C_24P &&
                           in->i37 == 0 && ratio_ok65(in->h36, in->m5);
            if (!c24) d->r24 = 0;
            else if (!d->r24) { d->r24 = 1; d->t_r24 = t; }
            if (d->r24 && t - d->t_s1 >= RD64_S1_MIN_MS && t - d->t_r24 >= RD64_RUN_MS) { d->s1 = 0; d->r24 = 0; ev |= RD64_EV_S1_END; }
        }
#endif
        /* lost_busy and views started over the last second */
        d->bh[d->bi] = in->lost_busy; d->ah[d->bi] = qin->armed;
#ifdef RL_V69
        d->wh[d->bi] = qin->w1b;
#endif
        d->bi = d->bi + 1u >= RD64_BUSY_W ? 0u : d->bi + 1u;
        if (d->bn < RD64_BUSY_W) d->bn++;
        oldest = d->bn >= RD64_BUSY_W ? d->bh[d->bi] : d->bh[0];
        olda = d->bn >= RD64_BUSY_W ? d->ah[d->bi] : d->ah[0];
        old5 = d->bn > RD64_BUSY2_W ? d->bh[(d->bi + RD64_BUSY_W - RD64_BUSY2_W - 1u) % RD64_BUSY_W] : oldest;
        d->dlb = in->lost_busy - oldest; d->darm = qin->armed - olda;
#ifdef RL_V69
        /* W1 overruns over the last 0.5 s (same index as old5) ; from the arming only (ring reset at each resume) */
        d->dw1 = qin->w1b - (d->bn > RD64_BUSY2_W ? d->wh[(d->bi + RD64_BUSY_W - RD64_BUSY2_W - 1u) % RD64_BUSY_W] : d->wh[0]);
#endif
        hi = (in->step == 2u || d->s1) ? RD64_HI2_MHZ : RD64_HI_MHZ;
        d->hi_n = (graced && in->ok5 && in->m5 >= hi) ? d->hi_n + 1u : 0u;
        d->lo_n = (graced && in->step == 2u && in->ok5 && in->m5 < RD64_LO_MHZ) ? d->lo_n + 1u : 0u;
        d->ratio_n = (rgraced && in->ok5 && in->m5 >= RD64_RATIO_MIN_MHZ && in->h36 * 100000u < in->m5 * RD64_RATIO_MIN) ? d->ratio_n + 1u : 0u;
        if (in->i37 >= RD64_IRQ37_MIN || (graced && in->ok5 && in->m5 < RD64_COLLAPSE_MHZ)) why |= RD64_WHY_HARD;
        if (d->hi_n >= RD64_HI_N) why |= RD64_WHY_HI;
        lo_hit = d->lo_n >= RD64_HI_N && !(why & RD64_WHY_HARD);
        d->ratio3_n = (rgraced && in->ok3 && in->m3 >= RD64_RATIO_MIN_MHZ && in->h36_3 * 100000u < in->m3 * RD64_RATIO3_MIN) ? d->ratio3_n + 1u : 0u;
        if (d->ratio_n >= RD64_RATIO_N || d->ratio3_n >= RD64_RATIO3_N) why |= RD64_WHY_RATIO;
        busy_hit = d->bn >= 2u && (d->dlb >= RD64_BUSY_N || in->lost_busy - old5 >= RD64_BUSY2_N);
        if (evf2) {
            /* v6.5: W0 late at the take = the stub's own slow cycle (take at N+2) ; a dip with the eye there is Sony's */
            uint32_t sw = 0;
            if (busy_hit) { sw |= RD65_SLOW_BUSY; d->busy_kept++; }
            if (lo_hit && eye_here) { sw |= RD65_SLOW_DIP; if (!(d->slow_why & RD65_SLOW_DIP)) { d->dip_n++; ev |= RD65_EV_DIP; } }
            else if (lo_hit) why |= RD64_WHY_LO;
            if (sw) {
                if (!d->slow) { d->slow = 1; d->slow_n++; ev |= RD65_EV_SLOW_ON; }
                d->slow_why |= sw; d->t_slow_clean = t;
            }
            if (d->slow && d->bn >= RD64_BUSY_W && d->dlb >= RD65_SLOW_LB_MIN && d->dlb > d->darm + RD65_SLOW_EXTRA)
                why |= RD64_WHY_BUSY;              /* W0 late beyond the slow cycle: more than one extra id4 per view */
            if (in->lost_busy != d->lb_last || !in->ok5 || rd64_class(in->m5) != RD64_C_EVF) d->t_slow_clean = t;
            if (d->slow && !sw && t - d->t_slow_clean >= RD65_SLOW_CLEAN_MS) { d->slow = 0; d->slow_why = 0; ev |= RD65_EV_SLOW_OFF; }
        } else {
            if (lo_hit) why |= RD64_WHY_LO;
            if (busy_hit) why |= RD64_WHY_BUSY;
        }
        d->lb_last = in->lost_busy;
#ifdef RL_V69
        if (evf69 && d->dw1 >= RD69_W1B_N) { why |= RD69_WHY_CANARY; if (!d->req) d->canary_n++; }
#endif
        if (eye) why |= RD64_WHY_EYE;
        if (why && !d->req) {
            d->req = 1; d->why = why; d->pauses++; ev |= RD64_EV_PAUSE;
            d->s1 = 0; d->r24 = 0; d->slow = 0; d->slow_why = 0;
#ifdef RL_V71S
            d->s1w = 0;
#endif
#ifdef RL_V69
            /* v6.9: in the viewfinder every guard pause is a failure, however long the capture ran (no endless retries) */
            if (in->resumed && (why & (RD64_WHY_RATIO | RD64_WHY_BUSY | RD69_WHY_CANARY | (evf69 ? RD64_WHY_LO | RD64_WHY_HARD : 0u))) &&
                (t - in->t_arm < RD64_FAIL_MS || evf69)) {
#else
            if (in->resumed && (why & (RD64_WHY_RATIO | RD64_WHY_BUSY)) && t - in->t_arm < RD64_FAIL_MS) {
#endif
                d->fails++; ev |= RD64_EV_FAIL; d->fail_cls = d->arm_cls;
#ifdef RL_V67
                if (++d->fail_n >= RD64_FAIL_MAX && !d->blocked) { d->blocked = 1; d->ub_cls = 0; ev |= RD64_EV_BLOCK; }
#else
                if (++d->fail_n >= RD64_FAIL_MAX && !d->blocked) { d->blocked = 1; ev |= RD64_EV_BLOCK; }
#endif
            }
        }
        return ev;
    }
    /* paused: the worker has taken the request */
    d->req = 0;
    d->was_paused = 1;
    d->slow = 0; d->slow_why = 0;
    {
        uint32_t c3 = in->ok3 ? rd64_class(in->m3) : RD64_C_NONE, c5 = in->ok5 ? rd64_class(in->m5) : RD64_C_NONE;
        uint32_t clean = c3 && in->i37 == 0 && (!in->ok5 || ratio_ok65(in->h36, in->m5));
        uint32_t eye_age = in->eye_ms ? t - in->eye_ms : 0xffffffffu;
        uint32_t eye_ok = eye_age >= RD64_EYE_ANY_MS ||
                          (eye_age >= RD64_EYE_MS && c3 == (in->eye_on ? RD64_C_EVF : RD64_C_24P));
        uint32_t change = in->i37 >= RD64_IRQ37_MIN || (in->ok5 && in->m5 < RD64_COLLAPSE_MHZ) || (c3 && c3 != d->fail_cls);
        uint32_t k;
#ifdef RL_V66
        /* v6.6 (audit V64 #4): a dip caused by the disarm itself no longer unblocks ; only the eye leaving, or another class
         * held RD64_RUN_MS on the 0.3 s and 0.5 s windows ; fail_n is not cleared within the clip (one more try at most) */
        (void)change;
        if (clean && c5 == c3) { if (d->ub_cls != c3) { d->ub_cls = c3; d->t_ub0 = t; } }
        else d->ub_cls = 0;
        /* with no viewfinder class in V1, the failed class is 24P: it unblocks after RD66_UNBLOCK_SAME_MS of steady 24p */
#ifdef RL_V67
        /* v6.7 (audit V66 #1): the eye leaving always unblocks ; the cadence at most RD67_UNBLOCK_MAX times per clip */
        if (d->blocked && ((eye && !in->eye_on) ||
                           (d->unblocks < RD67_UNBLOCK_MAX && d->ub_cls &&
                            t - d->t_ub0 >= (d->ub_cls != d->fail_cls ? RD64_RUN_MS : RD66_UNBLOCK_SAME_MS)))) {
            if (!(eye && !in->eye_on)) d->unblocks++;
            d->blocked = 0; d->fail_n = RD64_FAIL_MAX - 1u; d->ub_cls = 0; ev |= RD64_EV_UNBLOCK;
        }
#else
        if (d->blocked && ((eye && !in->eye_on) ||
                           (d->ub_cls && t - d->t_ub0 >= (d->ub_cls != d->fail_cls ? RD64_RUN_MS : RD66_UNBLOCK_SAME_MS)))) {
            d->blocked = 0; d->fail_n = RD64_FAIL_MAX - 1u; ev |= RD64_EV_UNBLOCK;
        }
#endif
#else
        if (d->blocked && change) { d->blocked = 0; d->fail_n = 0; ev |= RD64_EV_UNBLOCK; }
#endif
        if (eye) { if (d->run && !d->resume_ok) ev |= RD64_EV_RUN_BROKEN; d->run = 0; d->resume_ok = 0; }
        if (clean && !d->blocked) {
            if (!d->run || d->run_cls != c3) { d->run = 1; d->run_cls = c3; d->t_run0 = t; d->resume_ok = 0; }
            /* v6.5: viewfinder class 1.3 s ; back to 24p from the viewfinder 1.0 s ; else 0.7 s as V64 */
            d->run_need = c3 == RD64_C_EVF ? RD65_EVF_RUN_MS : d->arm_cls == RD64_C_EVF ? RD65_BACK_RUN_MS : RD64_RUN_MS;
#ifdef RL_V67
            /* v6.7 (audit V66 #10): an eye event seen in this clip and the last one says "present": no resume on the cadence
             * alone ; FINDER/MONITOR on Monitor sends no eye event and is unaffected */
            if (d->eye_clip && in->eye_ms && in->eye_on) eye_ok = 0;
#endif
#ifdef RL_V69
            if (rd69_evf() && c3 == RD64_C_EVF) {
                /* v6.9: viewfinder capture: eye present and unchanged 1.5 s, 2 s of EVF class, registers probed equal */
                d->run_need = RD69_EVF_RUN_MS;
                eye_ok = in->eye_ms && in->eye_on && eye_age >= RD69_EYE_MS;
                if (eye_ok && t - d->t_run0 >= d->run_need && c5 == c3 && qin->evf_gate != 1u) { eye_ok = 0; d->gate_wait++; }
            }
#endif
            if (!d->resume_ok && t - d->t_run0 >= d->run_need && c5 == c3 && eye_ok) {
                d->resume_ok = 1; d->resume_step = c3 == RD64_C_EVF ? 2u : 1u; d->arm_cls = c3; ev |= RD64_EV_RESUME_OK;
#ifdef RL_V69
                if (c3 == RD64_C_EVF) d->evf_resumes++;
#endif
            }
        } else {
            if (d->run && !d->resume_ok) ev |= RD64_EV_RUN_BROKEN;
            d->run = 0; d->resume_ok = 0;
        }
        if (in->ok5 && in->ok10 && in->m10 >= RD64_COLLAPSE_MHZ && !rd64_class(in->m10) && in->i37 == 0 &&
            (in->m5 > in->m10 ? in->m5 - in->m10 : in->m10 - in->m5) < RD64_CAD_TOL) {
            if (!d->cad) { d->cad = 1; d->t_cad0 = t; }
        } else d->cad = 0;
        k = d->blocked ? RD64_K_VISEUR : (d->cad && t - d->t_cad0 >= RD64_CAD_MS) ? RD64_K_CADENCE : RD64_K_ECRAN;
#ifdef RL_V66
        if (in->eye_ms && in->eye_on) k = RD66_K_EYE;   /* v6.6: no capture in the viewfinder in V1, the screen says so */
#endif
        if (k != d->kind) { d->kind = k; ev |= RD64_EV_KIND; }
    }
    return ev;
}
